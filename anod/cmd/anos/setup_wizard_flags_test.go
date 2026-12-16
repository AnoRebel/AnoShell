package main

import (
	"slices"
	"testing"
)

// The wizard says yes or no to every question install.sh would otherwise ask.
func TestWizardFlagsAnswerEveryQuestion(t *testing.T) {
	w := newWizard("install", "stable", "")
	for i, o := range w.opts {
		w.opts[i].on = o.value == "service"
	}
	f := w.flags()
	for _, want := range []string{"--no-deps", "--no-recommended", "--service", "--no-compositor"} {
		if !slices.Contains(f, want) {
			t.Errorf("flags %v lack %s", f, want)
		}
	}
}
