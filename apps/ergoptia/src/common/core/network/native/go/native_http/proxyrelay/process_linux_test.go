package proxyrelay

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"syscall"
	"testing"
	"time"
)

func TestRefusedRunsReportNoExitCode(t *testing.T) {
	upstream := startScripted(t).upstream
	for name, c := range map[string]struct {
		upstream  Upstream
		variables []string
		command   []string
	}{
		"no variable":      {upstream, nil, shell("exit 0")},
		"no command":       {upstream, []string{"RELAY"}, nil},
		"invalid variable": {upstream, []string{"9"}, shell("exit 0")},
		"incomplete relay": {Upstream{}, []string{"RELAY"}, shell("exit 0")},
		"missing program":  {upstream, []string{"RELAY"}, []string{"/nonexistent/child"}},
	} {
		server, _ := relayTo(t, c.upstream, patient)
		if code, err := Run(server, c.variables, c.command); code != 0 || err == nil {
			t.Errorf("%s: %d, %v", name, code, err)
		}
	}
}

func TestRelayWithoutADescriptorCannotListen(t *testing.T) {
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	probe, err := os.Open(os.DevNull)
	if err != nil {
		t.Fatal(err)
	}
	next := uint64(probe.Fd())
	probe.Close()
	var original syscall.Rlimit
	if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &original); err != nil {
		t.Fatal(err)
	}
	if err := syscall.Setrlimit(syscall.RLIMIT_NOFILE, &syscall.Rlimit{Cur: next, Max: original.Max}); err != nil {
		t.Fatal(err)
	}
	err = server.Listen()
	syscall.Setrlimit(syscall.RLIMIT_NOFILE, &original)
	if err == nil || ReasonOf(err) != RefusalRelayListenFailed || server.listener != nil {
		t.Errorf("%v", err)
	}
}

// Linux ends the child when the thread that started it ends, so that thread
// must be nobody else's while the child runs.
func TestEndingThreadsLeaveTheChildAlone(t *testing.T) {
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	folder := t.TempDir()
	ready, proceed := filepath.Join(folder, "ready"), filepath.Join(folder, "proceed")
	go func() {
		written(t, ready)
		for range 20 {
			release := make(chan struct{})
			for range 50 {
				go func() {
					// A goroutine that ends locked takes its thread with it.
					runtime.LockOSThread()
					<-release
				}()
			}
			time.Sleep(10 * time.Millisecond)
			close(release)
		}
		time.Sleep(200 * time.Millisecond)
		os.WriteFile(proceed, nil, 0o600)
	}()
	code, err := Run(server, []string{"RELAY"}, shell(`echo ready >"$0"; while [ ! -e "$1" ]; do sleep 0.05; done; exit 6`, ready, proceed))
	if code != 6 || err != nil {
		t.Errorf("the child ended early: %d, %v", code, err)
	}
}

func TestRunGivesItsThreadBack(t *testing.T) {
	upstream := startScripted(t).upstream
	thread := make(chan string)
	go func() {
		server, _ := relayTo(t, upstream, patient)
		Run(server, []string{"RELAY"}, shell("exit 0"))
		thread <- fmt.Sprintf("/proc/self/task/%d", syscall.Gettid())
	}()
	path := <-thread
	time.Sleep(300 * time.Millisecond)
	if _, err := os.Stat(path); err != nil {
		t.Errorf("the caller's thread ended with it: %v", err)
	}
}

// TestSignalAfterARun is the child of the next test.
func TestSignalAfterARun(t *testing.T) {
	if os.Getenv("ERGOPTI_TEST_SIGNAL_AFTER") == "" {
		t.Skip("child process")
	}
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	Run(server, []string{"RELAY"}, shell("exit 0"))
	syscall.Kill(os.Getpid(), syscall.SIGTERM)
	time.Sleep(10 * time.Second)
}

func TestFinishedRunTakesNoMoreSignals(t *testing.T) {
	child := exec.Command(os.Args[0], "-test.run=^TestSignalAfterARun$")
	child.Env = append(os.Environ(), "ERGOPTI_TEST_SIGNAL_AFTER=1")
	child.Run()
	if status := child.ProcessState.Sys().(syscall.WaitStatus); !status.Signaled() || status.Signal() != syscall.SIGTERM {
		t.Errorf("a relay whose child is gone ignored SIGTERM: %v", child.ProcessState)
	}
}
