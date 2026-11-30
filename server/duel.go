// SPDX-License-Identifier: AGPL-3.0-or-later
package main

import (
	"crypto/rand"
	"encoding/hex"
	"fmt"
	random "math/rand/v2"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

const (
	maxPeers   = 256
	maxHealth  = 100
	duelEffect = 15
	pongWait   = 45 * time.Second
)

type command struct {
	Type     string `json:"type"`
	Name     string `json:"name"`
	Peer     string `json:"peer"`
	Question int    `json:"question"`
	Answer   string `json:"answer"`
}

type playerInfo struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

type event struct {
	Type     string       `json:"type"`
	Peer     *playerInfo  `json:"peer,omitempty"`
	Players  []playerInfo `json:"players"`
	Text     string       `json:"text,omitempty"`
	Question int          `json:"question,omitempty"`
	Health   int          `json:"health"`
	Ready    bool         `json:"ready"`
	Feedback string       `json:"feedback,omitempty"`
	Result   string       `json:"result,omitempty"`
	Error    string       `json:"error,omitempty"`
}

type peer struct {
	playerInfo
	inbox     chan event
	done      chan struct{}
	closeOnce sync.Once
	duel      *duel
	finished  bool
}

func (p *peer) send(message event) {
	select {
	case p.inbox <- message:
	case <-p.done:
	default:
		p.stop()
	}
}

func (p *peer) stop() { p.closeOnce.Do(func() { close(p.done) }) }

type question struct {
	text   string
	answer int
}

type side struct {
	peer     *peer
	rng      *random.Rand
	question question
	sequence int
	health   int
	ready    bool
}

type duel struct {
	sides [2]side
}

func newDuel(first, second *peer) *duel {
	seed := random.Uint64()
	return &duel{sides: [2]side{
		{peer: first, rng: random.New(random.NewPCG(seed, 0)), health: maxHealth},
		{peer: second, rng: random.New(random.NewPCG(seed, 0)), health: maxHealth},
	}}
}

func (s *side) next() {
	operator := s.rng.IntN(3)
	minimum, width := -999, 1999
	if operator == 2 {
		minimum, width = 1, 99
	}
	left, right := minimum+s.rng.IntN(width), minimum+s.rng.IntN(width)
	symbol, answer := "-", left-right
	switch operator {
	case 1:
		symbol, answer = "+", left+right
	case 2:
		symbol, answer = "*", left*right
	}
	s.sequence++
	s.question = question{fmt.Sprintf("%d%s%d", left, symbol, right), answer}
}

func (s *side) update(feedback string) {
	s.peer.send(event{
		Type: "duel", Health: s.health, Ready: s.sequence > 0, Question: s.sequence,
		Text: s.question.text, Feedback: feedback,
	})
}

type lobby struct {
	mu          sync.Mutex
	peers       map[string]*peer
	invites     map[*peer]*peer
	connections chan struct{}
	closed      bool
}

func newLobby() *lobby {
	return &lobby{peers: make(map[string]*peer), invites: make(map[*peer]*peer),
		connections: make(chan struct{}, maxPeers)}
}

func (l *lobby) serve(w http.ResponseWriter, r *http.Request) {
	select {
	case l.connections <- struct{}{}:
		defer func() { <-l.connections }()
	default:
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "lobby_full"})
		return
	}

	upgrader := websocket.Upgrader{HandshakeTimeout: 5 * time.Second}
	socket, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	defer socket.Close()
	p := &peer{inbox: make(chan event, 32), done: make(chan struct{})}
	defer l.remove(p)
	go writeEvents(socket, p)

	socket.SetReadLimit(2048)
	socket.SetReadDeadline(time.Now().Add(10 * time.Second))
	socket.SetPongHandler(func(string) error { return socket.SetReadDeadline(time.Now().Add(pongWait)) })
	for {
		var input command
		if err := socket.ReadJSON(&input); err != nil {
			return
		}
		if l.apply(p, input) {
			socket.SetReadDeadline(time.Now().Add(pongWait))
		}
	}
}

func writeEvents(socket *websocket.Conn, p *peer) {
	defer socket.Close()
	ticker := time.NewTicker(15 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-p.done:
			return
		case message := <-p.inbox:
			socket.SetWriteDeadline(time.Now().Add(5 * time.Second))
			if err := socket.WriteJSON(message); err != nil {
				return
			}
		case <-ticker.C:
			if err := socket.WriteControl(websocket.PingMessage, nil, time.Now().Add(5*time.Second)); err != nil {
				return
			}
		}
	}
}

func (l *lobby) apply(p *peer, input command) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.closed {
		p.stop()
		return false
	}
	if p.ID == "" {
		if input.Type != "join" {
			return false
		}
		name, valid := validName(input.Name)
		if !valid {
			p.send(event{Type: "error", Error: "invalid_name"})
			return false
		}
		var id [16]byte
		if _, err := rand.Read(id[:]); err != nil {
			p.stop()
			return false
		}
		p.playerInfo = playerInfo{hex.EncodeToString(id[:]), name}
		l.peers[p.ID] = p
		p.send(event{Type: "joined"})
		l.broadcast()
		return true
	}
	if p.finished {
		return true
	}
	if p.duel != nil {
		l.play(p, input)
		return true
	}
	switch input.Type {
	case "invite":
		target := l.peers[input.Peer]
		if target == nil || target == p || target.duel != nil || target.finished || l.invites[target] != nil {
			p.send(event{Type: "error", Error: "unavailable"})
			break
		}
		l.invites[target] = p
		target.send(event{Type: "invite", Peer: &p.playerInfo})
	case "accept", "decline":
		sender := l.invites[p]
		if sender == nil || sender.ID != input.Peer || sender.duel != nil || sender.finished {
			p.send(event{Type: "error", Error: "unavailable"})
			break
		}
		delete(l.invites, p)
		if input.Type == "decline" {
			sender.send(event{Type: "declined", Peer: &p.playerInfo})
			break
		}
		l.clearInvites(p)
		l.clearInvites(sender)
		match := newDuel(sender, p)
		p.duel, sender.duel = match, match
		p.send(event{Type: "matched", Peer: &sender.playerInfo, Health: maxHealth})
		sender.send(event{Type: "matched", Peer: &p.playerInfo, Health: maxHealth})
		l.broadcast()
	}
	return true
}

func (l *lobby) play(p *peer, input command) {
	first, second := &p.duel.sides[0], &p.duel.sides[1]
	if first.peer != p {
		first, second = second, first
	}
	if input.Type == "ready" && !first.ready {
		first.ready = true
		if second.ready {
			first.next()
			second.next()
			first.update("")
			second.update("")
		}
		return
	}
	if first.sequence == 0 || input.Question != first.sequence ||
		(input.Type != "attack" && input.Type != "heal") {
		return
	}
	answer, err := strconv.Atoi(input.Answer)
	if err != nil {
		first.update("wrong")
		return
	}
	if answer != first.question.answer {
		first.update("wrong")
		return
	}
	if input.Type == "heal" {
		first.health = min(maxHealth, first.health+duelEffect)
	} else {
		second.health = max(0, second.health-duelEffect)
		second.update("")
		if second.health == 0 {
			l.finish(first.peer, second.peer)
			return
		}
	}
	first.next()
	first.update("correct")
}

func (l *lobby) finish(winner, loser *peer) {
	winner.duel, loser.duel = nil, nil
	winner.finished, loser.finished = true, true
	winner.send(event{Type: "result", Result: "win"})
	loser.send(event{Type: "result", Result: "lose"})
}

func (l *lobby) clearInvites(p *peer) {
	for target, sender := range l.invites {
		if sender == p || target == p {
			delete(l.invites, target)
			if target != p {
				target.send(event{Type: "invite_closed", Peer: &p.playerInfo})
			}
		}
	}
}

func (l *lobby) remove(p *peer) {
	p.stop()
	l.mu.Lock()
	defer l.mu.Unlock()
	if p.ID == "" {
		return
	}
	delete(l.peers, p.ID)
	l.clearInvites(p)
	if p.duel != nil {
		for _, entry := range p.duel.sides {
			if entry.peer != p {
				l.finish(entry.peer, p)
				break
			}
		}
	}
	l.broadcast()
}

func (l *lobby) broadcast() {
	available := make([]playerInfo, 0, len(l.peers))
	for _, p := range l.peers {
		if p.duel == nil && !p.finished {
			available = append(available, p.playerInfo)
		}
	}
	slices.SortFunc(available, func(a, b playerInfo) int {
		if byName := strings.Compare(a.Name, b.Name); byName != 0 {
			return byName
		}
		return strings.Compare(a.ID, b.ID)
	})
	for _, p := range l.peers {
		if p.duel == nil && !p.finished {
			others := make([]playerInfo, 0, len(available))
			for _, candidate := range available {
				if candidate.ID != p.ID {
					others = append(others, candidate)
				}
			}
			p.send(event{Type: "players", Players: others})
		}
	}
}

func (l *lobby) close() {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.closed = true
	for _, p := range l.peers {
		p.stop()
	}
}
