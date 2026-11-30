// SPDX-License-Identifier: AGPL-3.0-or-later
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func TestRecordsEmptySaveAndReload(t *testing.T) {
	path := filepath.Join(t.TempDir(), "records.json")
	store, err := openRecords(path)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(routes(newLobby(), store))
	defer server.Close()
	get := func() ([]record, string) {
		t.Helper()
		response, err := server.Client().Get(server.URL + "/api/v1/records")
		if err != nil {
			t.Fatal(err)
		}
		defer response.Body.Close()
		raw, err := io.ReadAll(response.Body)
		if err != nil {
			t.Fatal(err)
		}
		var result struct {
			Records []record
		}
		if err := json.Unmarshal(raw, &result); err != nil || response.StatusCode != http.StatusOK {
			t.Fatalf("invalid records response: %s %s (%v)", response.Status, raw, err)
		}
		return result.Records, strings.TrimSpace(string(raw))
	}
	post := func(name string, score int, status int, accepted bool) {
		t.Helper()
		body, _ := json.Marshal(record{Name: name, Score: score})
		response, err := server.Client().Post(server.URL+"/api/v1/records", "application/json", strings.NewReader(string(body)))
		if err != nil {
			t.Fatal(err)
		}
		defer response.Body.Close()
		var reply struct{ Accepted bool }
		if err := json.NewDecoder(response.Body).Decode(&reply); err != nil ||
			response.StatusCode != status || reply.Accepted != accepted {
			t.Fatalf("submit %q: %s %+v (%v)", name, response.Status, reply, err)
		}
	}
	if records, raw := get(); len(records) != 0 || raw != `{"records":[]}` {
		t.Fatalf("empty record store response: %s", raw)
	}
	post("  «Лиса»  ", 156, 200, true)
	post("«лиса»", 100, 200, false)
	post("«лиса»", 200, 200, true)
	post("", 999, 400, false)
	for i := 0; i < 10; i++ {
		post(fmt.Sprintf("player-%d", i), i, 200, true)
	}
	post("late", 0, 200, false)
	records, _ := get()
	reopened, err := openRecords(path)
	if err != nil || len(records) != 10 || records[0].Score != 200 || reopened.entries[0] != records[0] ||
		reopened.entries[9] != records[9] {
		t.Fatalf("stored rankings %v, reopen error %v", records, err)
	}
}

func TestDuelInviteShieldSwordAndFinish(t *testing.T) {
	store, err := openRecords(filepath.Join(t.TempDir(), "records.json"))
	if err != nil {
		t.Fatal(err)
	}
	game := newLobby()
	server := httptest.NewServer(routes(game, store))
	defer server.Close()
	defer game.close()

	first := connectPlayer(t, server.URL, "Лиса")
	second := connectPlayer(t, server.URL, "Волк")
	firstID := playerList(t, second, "Лиса")
	secondID := playerList(t, first, "Волк")

	sendCommand(t, first, command{Type: "invite", Peer: secondID})
	if invite := expectEvent(t, second, "invite"); invite.Peer == nil || invite.Peer.ID != firstID {
		t.Fatalf("unexpected invitation: %+v", invite)
	}
	sendCommand(t, second, command{Type: "decline", Peer: firstID})
	expectEvent(t, first, "declined")
	sendCommand(t, first, command{Type: "invite", Peer: secondID})
	expectEvent(t, second, "invite")
	sendCommand(t, second, command{Type: "accept", Peer: firstID})
	expectEvent(t, first, "matched")
	expectEvent(t, second, "matched")
	sendCommand(t, first, command{Type: "ready"})
	sendCommand(t, second, command{Type: "ready"})
	current := expectEvent(t, first, "duel")
	other := expectEvent(t, second, "duel")
	if current.Health != 100 || current.Text != other.Text || !current.Ready || !other.Ready {
		t.Fatalf("bad initial state: %+v %+v", current, other)
	}
	sendCommand(t, first, command{Type: "attack", Question: current.Question, Answer: "999999"})
	wrong := expectEvent(t, first, "duel")
	if wrong.Feedback != "wrong" || wrong.Question != current.Question {
		t.Fatalf("wrong answer changed the task: %+v", wrong)
	}
	attack := func() {
		sendCommand(t, first, command{Type: "attack", Question: current.Question, Answer: solve(t, current.Text)})
	}
	attack()
	current = expectEvent(t, first, "duel")
	other = expectEvent(t, second, "duel")
	if other.Health != 85 || current.Feedback != "correct" || current.Question != 2 {
		t.Fatalf("attack state: %+v %+v", current, other)
	}
	sendCommand(t, second, command{Type: "heal", Question: other.Question, Answer: solve(t, other.Text)})
	other = expectEvent(t, second, "duel")
	if other.Health != 100 || other.Question != 2 || other.Text != current.Text {
		t.Fatalf("shield state: %+v", other)
	}
	for hitIndex := 1; hitIndex <= 7; hitIndex++ {
		hp := max(0, 100-15*hitIndex)
		attack()
		hit := expectEvent(t, second, "duel")
		if hit.Health != hp {
			t.Fatalf("health: got %d, want %d", hit.Health, hp)
		}
		if hp > 0 {
			current = expectEvent(t, first, "duel")
		}
	}
	if win, lose := expectEvent(t, first, "result"), expectEvent(t, second, "result"); win.Result != "win" || lose.Result != "lose" {
		t.Fatalf("unexpected outcome: %+v %+v", win, lose)
	}
}

func connectPlayer(t *testing.T, base, name string) *websocket.Conn {
	t.Helper()
	socket, _, err := websocket.DefaultDialer.Dial(strings.Replace(base, "http", "ws", 1)+"/api/v1/duel", nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { socket.Close() })
	sendCommand(t, socket, command{Type: "join", Name: name})
	expectEvent(t, socket, "joined")
	return socket
}

func playerList(t *testing.T, socket *websocket.Conn, name string) string {
	t.Helper()
	for i := 0; i < 3; i++ {
		for _, player := range expectEvent(t, socket, "players").Players {
			if player.Name == name {
				return player.ID
			}
		}
	}
	t.Fatalf("could not find %q", name)
	return ""
}

func sendCommand(t *testing.T, socket *websocket.Conn, message command) {
	t.Helper()
	if err := socket.WriteJSON(message); err != nil {
		t.Fatal(err)
	}
}

func expectEvent(t *testing.T, socket *websocket.Conn, kind string) event {
	t.Helper()
	socket.SetReadDeadline(time.Now().Add(2 * time.Second))
	for {
		var message event
		if err := socket.ReadJSON(&message); err != nil {
			t.Fatalf("waiting for %s: %v", kind, err)
		}
		if message.Type == kind {
			return message
		}
	}
}

var expression = regexp.MustCompile(`^(-?\d+)([-+*])(-?\d+)$`)

func solve(t *testing.T, text string) string {
	t.Helper()
	match := expression.FindStringSubmatch(text)
	if len(match) != 4 {
		t.Fatalf("invalid expression %q", text)
	}
	left, _ := strconv.Atoi(match[1])
	right, _ := strconv.Atoi(match[3])
	switch match[2] {
	case "+":
		return strconv.Itoa(left + right)
	case "*":
		return strconv.Itoa(left * right)
	default:
		return strconv.Itoa(left - right)
	}
}
