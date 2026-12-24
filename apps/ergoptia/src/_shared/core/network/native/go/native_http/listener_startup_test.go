//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/listener_startup_test.go
package nativehttp

import (
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

const listenerComplaint = "Native listener event unavailable"

// freshStartup forgets the process-wide event for one test.
func freshStartup(t *testing.T, event *listenerEvent) {
	t.Helper()
	reset := func(event *listenerEvent) {
		listenerStartup.Lock()
		listenerStartup.attempted, listenerStartup.event = false, event
		listenerStartup.Unlock()
	}
	reset(event)
	t.Cleanup(func() { reset(nil) })
}

func refusedListener(err error) bool { return err != nil && err.Error() == listenerComplaint }

func TestListenerEventIsPreparedOnlyFromItsWholeDeclaration(t *testing.T) {
	const socket = "/private/tmp/ergopti-listener-1/notice"
	filler := func(length int) string {
		return "/private/tmp/ergopti-listener-" + strings.Repeat("x", length-len("/private/tmp/ergopti-listener-/notice")) + "/notice"
	}
	valid := map[string]string{
		"ERGOPTI_OLLAMA_LISTENER_EVENT": listenerTestNonce, "ERGOPTI_OLLAMA_LISTENER_SOCKET": socket,
		"ERGOPTI_OLLAMA_NATIVE_HTTP": "1", "ERGOPTI_OLLAMA_NATIVE_SESSION": "/any/daemon-" + listenerTestNonce + ".json",
	}
	const absent = "(absent)"
	for name, c := range map[string]struct {
		variable, value string
		accepted        bool
	}{
		"whole":             {"ERGOPTI_OLLAMA_NATIVE_HTTP", "1", true},
		"longest path":      {"ERGOPTI_OLLAMA_LISTENER_SOCKET", filler(103), true},
		"path too long":     {"ERGOPTI_OLLAMA_LISTENER_SOCKET", filler(104), false},
		"no nonce":          {"ERGOPTI_OLLAMA_LISTENER_EVENT", absent, false},
		"no socket":         {"ERGOPTI_OLLAMA_LISTENER_SOCKET", absent, false},
		"short nonce":       {"ERGOPTI_OLLAMA_LISTENER_EVENT", listenerTestNonce[:30], false},
		"capability off":    {"ERGOPTI_OLLAMA_NATIVE_HTTP", "0", false},
		"another session":   {"ERGOPTI_OLLAMA_NATIVE_SESSION", "/any/daemon-" + strings.Repeat("a", 32) + ".json", false},
		"another folder":    {"ERGOPTI_OLLAMA_LISTENER_SOCKET", "/tmp/ergopti-listener-1/notice", false},
		"deeper folder":     {"ERGOPTI_OLLAMA_LISTENER_SOCKET", "/private/tmp/deep/ergopti-listener-1/notice", false},
		"another prefix":    {"ERGOPTI_OLLAMA_LISTENER_SOCKET", "/private/tmp/listener-1/notice", false},
		"another file name": {"ERGOPTI_OLLAMA_LISTENER_SOCKET", "/private/tmp/ergopti-listener-1/other", false},
	} {
		t.Run(name, func(t *testing.T) {
			freshStartup(t, nil)
			for variable, value := range valid {
				t.Setenv(variable, value)
			}
			if c.value == absent {
				os.Unsetenv(c.variable)
			} else {
				os.Setenv(c.variable, c.value)
			}
			err := PrepareListenerEvent()
			if (err == nil) != c.accepted || err != nil && !refusedListener(err) || (listenerStartup.event != nil) != c.accepted {
				t.Fatalf("%v, event %+v", err, listenerStartup.event)
			}
			if !c.accepted {
				return
			}
			event := listenerStartup.event
			if event.nonce != listenerTestNonce || event.path != os.Getenv("ERGOPTI_OLLAMA_LISTENER_SOCKET") {
				t.Errorf("event %+v", event)
			}
			if err := PrepareListenerEvent(); !refusedListener(err) || listenerStartup.event != event {
				t.Errorf("a second preparation answered %v", err)
			}
		})
	}
}

func TestListenerEventIsOptional(t *testing.T) {
	freshStartup(t, nil)
	for _, variable := range []string{"ERGOPTI_OLLAMA_LISTENER_EVENT", "ERGOPTI_OLLAMA_LISTENER_SOCKET"} {
		t.Setenv(variable, "")
		os.Unsetenv(variable)
	}
	listener := loopbackListener(t)
	if PrepareListenerEvent() != nil || PublishListenerBound(listener) != nil || CloseListenerEvent() != nil || listenerStartup.attempted {
		t.Error("a daemon without an event was refused")
	}
}

func loopbackListener(t *testing.T) net.Listener {
	t.Helper()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	return listener
}

type addressedListener struct {
	net.Listener
	address net.Addr
}

func (l addressedListener) Addr() net.Addr { return l.address }

func TestListenerEventNamesOnlyTheBoundLoopbackPort(t *testing.T) {
	loopback := net.ParseIP("127.0.0.1")
	for name, c := range map[string]struct {
		address net.Addr
		port    string
	}{
		"unix socket":    {&net.UnixAddr{Name: "x", Net: "unix"}, "0"},
		"every address":  {&net.TCPAddr{IP: net.IPv4zero, Port: 5000}, "5000"},
		"no address":     {&net.TCPAddr{Port: 5000}, "5000"},
		"no port":        {&net.TCPAddr{IP: loopback, Port: 0}, "0"},
		"another port":   {&net.TCPAddr{IP: loopback, Port: 5000}, "5001"},
		"outside listen": {&net.TCPAddr{IP: net.ParseIP("10.0.0.1"), Port: 5000}, "5000"},
	} {
		event, _, _ := listenerSocketFixture(t, "")
		if err := event.publish(addressedListener{address: c.address}, &Session{Port: c.port}, os.Getpid()); !refusedListener(err) || event.connection != nil {
			t.Errorf("%s: %v", name, err)
		}
		if err := event.publish(addressedListener{address: &net.TCPAddr{IP: loopback, Port: 1}}, &Session{Port: "1"}, os.Getpid()); !refusedListener(err) || event.connection != nil {
			t.Errorf("%s: a refused event was published again: %v", name, err)
		}
	}
	event, _, received := listenerSocketFixture(t, "")
	if err := event.publish(addressedListener{address: &net.TCPAddr{IP: loopback, Port: 1}}, &Session{Port: "1"}, os.Getpid()); err != nil || <-received != listenerTestFrame {
		t.Errorf("the lowest port was refused: %v", err)
	}
}

func TestListenerEventRefusesAMissingSocketAndTheInitProcess(t *testing.T) {
	listener := loopbackListener(t)
	event := &listenerEvent{path: filepath.Join(t.TempDir(), "missing"), nonce: listenerTestNonce}
	if err := event.publish(listener, listenerSocketSession(listener), os.Getpid()); !refusedListener(err) {
		t.Errorf("a missing socket: %v", err)
	}
	for _, guardian := range []int{0, 1, -1} {
		event, listener, received := listenerSocketFixture(t, "")
		if err := event.publish(listener, listenerSocketSession(listener), guardian); !refusedListener(err) {
			t.Errorf("guardian %d: %v", guardian, err)
		}
		if wire := <-received; wire != "" {
			t.Errorf("guardian %d received %q", guardian, wire)
		}
	}
	closed, listener, _ := listenerSocketFixture(t, "")
	closed.closeAttempted = true
	if err := closed.publish(listener, listenerSocketSession(listener), os.Getpid()); !refusedListener(err) || closed.attempted {
		t.Errorf("a closed event was published: %v", err)
	}
}

func dialFixture(t *testing.T) (*listenerEvent, *net.UnixConn) {
	t.Helper()
	event, _, _ := listenerSocketFixture(t, "")
	connection, err := net.DialUnix("unix", nil, &net.UnixAddr{Name: event.path, Net: "unix"})
	if err != nil {
		t.Fatal(err)
	}
	return event, connection
}

func TestListenerGuardianIsTheConnectedPeer(t *testing.T) {
	_, connection := dialFixture(t)
	if err := listenerGuardian(connection, os.Getpid()); err != nil {
		t.Errorf("the real peer was refused: %v", err)
	}
	if err := listenerGuardian(connection, os.Getpid()+1); !refusedListener(err) {
		t.Errorf("another process passed as the peer: %v", err)
	}
	connection.Close()
	if err := listenerGuardian(connection, os.Getpid()); !refusedListener(err) {
		t.Errorf("a closed connection has a peer: %v", err)
	}
}

func TestListenerEventClosesOnceAndRemembersTheFailure(t *testing.T) {
	event, connection := dialFixture(t)
	event.connection = connection
	freshStartup(t, event)
	if err := CloseListenerEvent(); err != nil {
		t.Fatal(err)
	}
	if _, err := connection.Write([]byte("x")); err == nil {
		t.Error("the connection is still open")
	}
	if err := CloseListenerEvent(); err != nil {
		t.Errorf("a second close failed: %v", err)
	}
	broken, connection := dialFixture(t)
	connection.Close()
	broken.connection = connection
	first := broken.close()
	if first == nil || broken.close() != first {
		t.Errorf("a failed close was forgotten: %v", first)
	}
	if (&listenerEvent{}).close() != nil {
		t.Error("an event without a connection cannot fail to close")
	}
}

// TestPublishingDaemon is the child of the next test: its parent is the guardian.
func TestPublishingDaemon(t *testing.T) {
	path := os.Getenv("ERGOPTI_TEST_LISTENER_PATH")
	if path == "" {
		t.Skip("child process")
	}
	listener := loopbackListener(t)
	freshStartup(t, &listenerEvent{path: path, nonce: listenerTestNonce})
	swapAdmission(t, &admissionState{session: listenerSocketSession(listener)})
	if err := PublishListenerBound(listener); err != nil {
		t.Fatal(err)
	}
}

func TestDaemonPublishesToItsParentOnlyWithASession(t *testing.T) {
	event, listener, received := listenerSocketFixture(t, "")
	freshStartup(t, event)
	for _, state := range []*admissionState{nil, {}} {
		swapAdmission(t, state)
		if err := PublishListenerBound(listener); !refusedListener(err) || event.attempted {
			t.Fatalf("a daemon without a session published: %v", err)
		}
	}
	child := exec.Command(os.Args[0], "-test.run=^TestPublishingDaemon$")
	child.Env = append(os.Environ(), "ERGOPTI_TEST_LISTENER_PATH="+event.path)
	if output, err := child.CombinedOutput(); err != nil {
		t.Fatalf("the child daemon was refused: %v\n%s", err, output)
	}
	if wire := <-received; wire != listenerTestFrame {
		t.Fatalf("the guardian received %q", wire)
	}
}
