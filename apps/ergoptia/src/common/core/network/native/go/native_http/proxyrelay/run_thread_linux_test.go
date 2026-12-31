package proxyrelay

import (
	"runtime"
	"syscall"
	"testing"
)

// The kernel ends the child with the thread that started it, so nothing else
// may run on that thread while the child lives.
func TestTheThreadOfTheChildRunsNothingElse(t *testing.T) {
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	shared := false
	server.Log = func(event, _ string) {
		if event != "relay_started" {
			return
		}
		own, others := syscall.Gettid(), make(chan int)
		for range 200 {
			go func() { others <- syscall.Gettid() }()
			runtime.Gosched()
			shared = <-others == own || shared
		}
	}
	if _, err := Run(server, []string{"RELAY"}, shell("exit 0")); err != nil {
		t.Fatal(err)
	}
	if shared {
		t.Error("another task ran on the thread that started the child")
	}
}
