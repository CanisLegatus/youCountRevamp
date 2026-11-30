// SPDX-License-Identifier: AGPL-3.0-or-later
package main

import (
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"unicode"
	"unicode/utf8"
)

const recordLimit = 10

type record struct {
	Name  string `json:"name"`
	Score int    `json:"score"`
}

type recordStore struct {
	mu      sync.Mutex
	path    string
	entries []record
}

func openRecords(path string) (*recordStore, error) {
	store := &recordStore{path: path, entries: []record{}}
	raw, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return store, nil
	}
	if err != nil {
		return nil, err
	}
	var entries []record
	if err := json.Unmarshal(raw, &entries); err != nil {
		return nil, err
	}
	for _, entry := range entries {
		if _, ok := validName(entry.Name); ok && validScore(entry.Score) {
			store.entries, _ = rank(store.entries, entry)
		}
	}
	return store, nil
}

func (s *recordStore) list(w http.ResponseWriter, _ *http.Request) {
	s.mu.Lock()
	entries := slices.Clone(s.entries)
	s.mu.Unlock()
	writeJSON(w, http.StatusOK, map[string]any{"records": entries})
}

func (s *recordStore) submit(w http.ResponseWriter, r *http.Request) {
	var candidate record
	r.Body = http.MaxBytesReader(w, r.Body, 1024)
	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&candidate); err != nil || decoder.Decode(new(any)) != io.EOF {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_record"})
		return
	}
	name, ok := validName(candidate.Name)
	if !ok || !validScore(candidate.Score) {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid_record"})
		return
	}
	candidate.Name = name

	saved, err := s.save(candidate)
	if err != nil {
		log.Printf("save records: %v", err)
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "storage_failed"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"accepted": saved})
}

func (s *recordStore) save(candidate record) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	entries, accepted := rank(s.entries, candidate)
	if !accepted {
		return false, nil
	}
	if err := writeRecords(s.path, entries); err != nil {
		return false, err
	}
	s.entries = entries
	return true, nil
}

func rank(entries []record, candidate record) ([]record, bool) {
	next := slices.Clone(entries)
	for i, entry := range next {
		if strings.EqualFold(entry.Name, candidate.Name) {
			if entry.Score >= candidate.Score {
				return entries, false
			}
			next = slices.Delete(next, i, i+1)
			break
		}
	}
	if len(next) == recordLimit && candidate.Score <= next[recordLimit-1].Score {
		return entries, false
	}
	next = append(next, candidate)
	slices.SortStableFunc(next, func(left, right record) int { return right.Score - left.Score })
	return next[:min(len(next), recordLimit)], true
}

func writeRecords(path string, entries []record) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o750); err != nil {
		return err
	}
	file, err := os.CreateTemp(dir, ".records-*")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	err = json.NewEncoder(file).Encode(entries)
	if err == nil {
		err = file.Sync()
	}
	closeErr := file.Close()
	if err = errors.Join(err, closeErr); err != nil {
		return err
	}
	return os.Rename(file.Name(), path)
}

func validName(value string) (string, bool) {
	name := strings.TrimSpace(value)
	length := utf8.RuneCountInString(name)
	if length < 1 || length > 24 || !utf8.ValidString(name) {
		return "", false
	}
	for _, char := range name {
		if !unicode.IsPrint(char) {
			return "", false
		}
	}
	return name, true
}

func validScore(value int) bool {
	return value >= 0 && value <= 1_000_000
}
