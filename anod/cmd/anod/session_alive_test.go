package main

import "testing"

func TestSessionAlive(t *testing.T) {
	cur := "w:1"
	now := func() string { return cur }
	if sessionAlive("gone", func() string { return "gone" })() {
		t.Error("a session gone at start counts as alive")
	}
	if !sessionAlive("", now)() {
		t.Error("outside Wayland must stay alive")
	}
	a := sessionAlive("w:1", now)
	if !a() {
		t.Error("same session not alive")
	}
	cur = "gone"
	if a() {
		t.Error("ended session still alive")
	}
}
