package runtimefairplay

import (
	"bytes"
	"os"
	"testing"
	"time"
)

func TestCachedMachineIDSurvivesAnotherNetwork(t *testing.T) {
	root := t.TempDir()
	first, second, now := []byte{2, 0, 0, 0, 0, 1}, []byte{2, 0, 0, 0, 0, 2}, []byte{2, 0, 0, 0, 0, 3}
	if got := cachedMachineID(root, 123, now); !bytes.Equal(got, now) {
		t.Fatalf("without a state: %x", got)
	}
	for age, machine := range [][]byte{second, first} {
		path, err := saveCachedState(root, 123, machine, []byte("state"))
		if err != nil {
			t.Fatal(err)
		}
		when := time.Now().Add(-time.Duration(age) * time.Hour)
		if err := os.Chtimes(path, when, when); err != nil {
			t.Fatal(err)
		}
	}
	if got := cachedMachineID(root, 123, now); !bytes.Equal(got, second) {
		t.Fatalf("not the newest state: %x", got)
	}
	if got := cachedMachineID(root, 123, first); !bytes.Equal(got, first) {
		t.Fatalf("the present address has a state of its own: %x", got)
	}
	if got := cachedMachineID(root, 456, now); !bytes.Equal(got, now) {
		t.Fatalf("a state of another account: %x", got)
	}
	state, err := loadCachedState(root, 123, cachedMachineID(root, 123, now))
	if err != nil {
		t.Fatal(err)
	}
	state.Clear()
}
