//go:build !windows

package proxyrelay

import (
	"bufio"
	"io"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// signalledChild writes "ready", then exits 9 on SIGTERM and 8 on SIGINT.
const signalledChild = `trap 'exit 9' TERM; trap 'exit 8' INT; echo ready >"$0"; while :; do sleep 0.05; done`

func shell(script string, arguments ...string) []string {
	return append([]string{"/bin/sh", "-c", script}, arguments...)
}

// written waits for a file and returns its content.
func written(t *testing.T, path string) string {
	t.Helper()
	for deadline := time.Now().Add(30 * time.Second); time.Now().Before(deadline); time.Sleep(10 * time.Millisecond) {
		if content, err := os.ReadFile(path); err == nil && strings.HasSuffix(string(content), "\n") {
			return strings.TrimSpace(string(content))
		}
	}
	t.Errorf("%s was never written", path)
	return ""
}

// started waits for the child, then for the relay's own event: only the event's
// lock orders what this goroutine reads of the server after Run wrote it.
func started(t *testing.T, ready string, events *recorder) {
	t.Helper()
	written(t, ready)
	for deadline := time.Now().Add(30 * time.Second); events.all() == ""; time.Sleep(time.Millisecond) {
		if time.Now().After(deadline) {
			t.Error("the relay never said it started")
			return
		}
	}
}

func TestVariableNamesAreIdentifiers(t *testing.T) {
	for name, valid := range map[string]bool{
		"A": true, "_a9": true, strings.Repeat("a", 64): true, strings.Repeat("a", 65): false,
		"9A": false, "": false, "A B": false, "A\n": false, "A-B": false,
	} {
		server, _ := relayTo(t, startScripted(t).upstream, patient)
		_, err := Run(server, []string{"OK", name}, shell("exit 0"))
		if (err == nil) != valid || err != nil && ReasonOf(err) != RefusalInvalidArguments {
			t.Errorf("%q: %v", name, err)
		}
	}
}

func TestRunPassesArgumentsStreamsAndExitCodes(t *testing.T) {
	for script, code := range map[string]int{"exit 0": 0, `[ "$0-$1" = "a b-c" ] && [ "$RELAY" != "" ] || exit 1; exit 5`: 5, "kill -9 $$": -1} {
		server, events := relayTo(t, startScripted(t).upstream, patient)
		got, err := Run(server, []string{"RELAY"}, shell(script, "a b", "c"))
		if got != code || err != nil || events.all() != "relay_started\nrelay_stopped" {
			t.Errorf("%s: %d, %v, %q", script, got, err, events.all())
		}
	}
	incomplete, events := relayTo(t, Upstream{}, patient)
	if _, err := Run(incomplete, []string{"RELAY"}, shell("exit 0")); ReasonOf(err) != RefusalInvalidArguments || events.all() != "" {
		t.Errorf("an incomplete relay ran its child: %v", err)
	}
	missing, events := relayTo(t, startScripted(t).upstream, patient)
	if _, err := Run(missing, []string{"RELAY"}, []string{"/nonexistent/child"}); ReasonOf(err) != RefusalChildStartFailed || events.all() != "" {
		t.Errorf("a child that never started: %v, %q", err, events.all())
	}
	if conn, err := net.Dial("tcp", missing.listener.Addr().String()); err == nil {
		conn.Close()
		t.Error("the listener outlived a child that never started")
	}
}

func TestRunForwardsTerminatingSignals(t *testing.T) {
	for received, code := range map[syscall.Signal]int{syscall.SIGTERM: 9, syscall.SIGINT: 8} {
		server, _ := relayTo(t, startScripted(t).upstream, patient)
		ready := filepath.Join(t.TempDir(), "ready")
		go func() {
			written(t, ready)
			syscall.Kill(os.Getpid(), received)
		}()
		if got, err := Run(server, []string{"RELAY"}, shell(signalledChild, ready)); got != code || err != nil {
			t.Errorf("%s: %d, %v", received, got, err)
		}
	}
}

func TestLostListenerStopsTheChildByName(t *testing.T) {
	server, events := relayTo(t, startScripted(t).upstream, patient)
	folder := t.TempDir()
	ready, stopped := filepath.Join(folder, "ready"), filepath.Join(folder, "stopped")
	go func() {
		started(t, ready, events)
		server.listener.Close()
	}()
	code, err := Run(server, []string{"RELAY"}, shell(strings.Replace(signalledChild, "exit 9", `echo TERM >"$1"; exit 9`, 1), ready, stopped))
	if code != 0 || err == nil || ReasonOf(err) != RefusalRelayListenFailed || events.all() != "relay_started\nrelay_stopped "+RefusalRelayListenFailed {
		t.Errorf("%d, %v, %q", code, err, events.all())
	}
	// Run answers only once its child is gone, so the mark is already there.
	if content, _ := os.ReadFile(stopped); string(content) != "TERM\n" {
		t.Errorf("the child was not asked to end first: %q", content)
	}
}

func TestClosedRelayLetsItsChildFinish(t *testing.T) {
	server, events := relayTo(t, startScripted(t).upstream, patient)
	folder := t.TempDir()
	ready, proceed := filepath.Join(folder, "ready"), filepath.Join(folder, "proceed")
	go func() {
		started(t, ready, events)
		server.Close()
		time.Sleep(200 * time.Millisecond)
		os.WriteFile(proceed, nil, 0o600)
	}()
	code, err := Run(server, []string{"RELAY"}, shell(`echo ready >"$0"; while [ ! -e "$1" ]; do sleep 0.05; done; exit 6`, ready, proceed))
	if code != 6 || err != nil || events.all() != "relay_started\nrelay_stopped" {
		t.Errorf("%d, %v, %q", code, err, events.all())
	}
}

// TestRunWithoutExitStatuses is the child of the next test: how a process
// treats SIGCHLD holds for its whole life.
func TestRunWithoutExitStatuses(t *testing.T) {
	if os.Getenv("ERGOPTI_TEST_IGNORE_CHILDREN") == "" {
		t.Skip("child process")
	}
	signal.Ignore(syscall.SIGCHLD)
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	if code, err := Run(server, []string{"RELAY"}, shell("exit 5")); code != 0 || err == nil || ReasonOf(err) != RefusalChildStartFailed {
		t.Errorf("%d, %v", code, err)
	}
}

func TestChildNobodyCanWaitForIsNotASuccess(t *testing.T) {
	child := exec.Command(os.Args[0], "-test.run=^TestRunWithoutExitStatuses$")
	child.Env = append(os.Environ(), "ERGOPTI_TEST_IGNORE_CHILDREN=1")
	if output, err := child.CombinedOutput(); err != nil {
		t.Errorf("%v\n%s", err, output)
	}
}

// TestRelayParent is the relay the next test kills.
func TestRelayParent(t *testing.T) {
	path := os.Getenv("ERGOPTI_TEST_CHILD_PID")
	if path == "" {
		t.Skip("child process")
	}
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	Run(server, []string{"RELAY"}, shell(`echo $$ >"$0"; exec sleep 60`, path))
}

func TestChildEndsWithAKilledRelay(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("this system has no parent-death signal")
	}
	path := filepath.Join(t.TempDir(), "pid")
	relay := exec.Command(os.Args[0], "-test.run=^TestRelayParent$")
	relay.Env = append(os.Environ(), "ERGOPTI_TEST_CHILD_PID="+path)
	if err := relay.Start(); err != nil {
		t.Fatal(err)
	}
	pid, err := strconv.Atoi(written(t, path))
	if err != nil {
		t.Fatal(err)
	}
	relay.Process.Kill()
	relay.Wait()
	for deadline := time.Now().Add(20 * time.Second); time.Now().Before(deadline); time.Sleep(20 * time.Millisecond) {
		state, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/stat")
		if err != nil || strings.Contains(string(state), ") Z ") {
			return
		}
	}
	syscall.Kill(pid, syscall.SIGKILL)
	t.Error("the child outlived its killed relay")
}

func TestListenEndsWithItsServer(t *testing.T) {
	for _, lost := range []bool{true, false} {
		server, events := relayTo(t, startScripted(t).upstream, patient)
		stdin, owner := io.Pipe()
		defer owner.Close()
		line, output := io.Pipe()
		ended := make(chan error, 1)
		go func() { ended <- Listen(server, stdin, output) }()
		if _, err := bufio.NewReader(line).ReadString('\n'); err != nil {
			t.Fatal(err)
		}
		want := "relay_started\nrelay_stopped"
		if lost {
			want += " " + RefusalRelayListenFailed
			server.listener.Close()
		} else {
			server.Close()
		}
		if err := <-ended; (err != nil) != lost || lost && ReasonOf(err) != RefusalRelayListenFailed || events.all() != want {
			t.Errorf("lost=%v: %v, %q", lost, err, events.all())
		}
	}
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	if err := Listen(server, strings.NewReader(""), nil); err == nil || ReasonOf(err) != RefusalInvalidArguments || server.listener != nil {
		t.Errorf("a relay without an owner to tell: %v", err)
	}
}
