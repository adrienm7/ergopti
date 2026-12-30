// isolated_linux_test.go
package nativehttp

import (
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
)

func TestSelectedBootstrapIsUnavailableOffMacOS(t *testing.T) {
	t.Setenv("ERGOPTI_OLLAMA_NETWORK_BOOTSTRAP", "/any/network.json")
	if snapshot, err := loadNetworkBootstrap(); snapshot != nil || reasonOf(err) != "unavailable" {
		t.Errorf("%+v, %v", snapshot, err)
	}
}

// The guardian must have read the frame: one that hangs up unread was not told.
func TestEventNobodyReadIsNeverPublished(t *testing.T) {
	path := filepath.Join(t.TempDir(), "notice")
	server, err := net.Listen("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	defer server.Close()
	go func() {
		for {
			connection, err := server.Accept()
			if err != nil {
				return
			}
			connection.Close()
		}
	}()
	listener := loopbackListener(t)
	session := listenerSocketSession(listener)
	for attempt := range 500 {
		event := &listenerEvent{path: path, nonce: listenerTestNonce}
		if err := event.publish(listener, session, os.Getpid()); !refusedListener(err) {
			t.Fatalf("attempt %d was published to nobody: %v", attempt, err)
		}
	}
}

// TestGuardianAsFirstProcess is the child of the next test: process 1 of its
// own namespace, so that it is its own first process and its own peer.
func TestGuardianAsFirstProcess(t *testing.T) {
	if os.Getenv("ERGOPTI_TEST_FIRST_PROCESS") == "" {
		t.Skip("child process")
	}
	event, listener, received := listenerSocketFixture(t, "")
	if os.Getpid() != 1 {
		t.Fatalf("process %d", os.Getpid())
	}
	if err := event.publish(listener, listenerSocketSession(listener), 1); !refusedListener(err) {
		t.Errorf("the first process passed as the owner: %v", err)
	}
	if wire := <-received; wire != "" {
		t.Errorf("it received %q", wire)
	}
}

func TestFirstProcessIsNoGuardian(t *testing.T) {
	child := exec.Command(os.Args[0], "-test.v", "-test.run=^TestGuardianAsFirstProcess$")
	child.Env = append(os.Environ(), "ERGOPTI_TEST_FIRST_PROCESS=1")
	child.SysProcAttr = &syscall.SysProcAttr{Cloneflags: syscall.CLONE_NEWUSER | syscall.CLONE_NEWPID,
		UidMappings: []syscall.SysProcIDMap{{ContainerID: os.Getuid(), HostID: os.Getuid(), Size: 1}}}
	output, err := child.CombinedOutput()
	if err != nil && child.Process == nil {
		t.Skipf("this host allows no process namespace: %v", err)
	}
	if err != nil || !strings.Contains(string(output), "--- PASS: TestGuardianAsFirstProcess") {
		t.Errorf("%v\n%s", err, output)
	}
}

const (
	setPipeSize = 1031
	getPipeSize = 1032
)

func pipeSize(file *os.File, operation, size uintptr) uintptr {
	answer, _, failure := syscall.Syscall(syscall.SYS_FCNTL, file.Fd(), operation, size)
	if failure != 0 {
		return 0
	}
	return answer
}

// smallPipes uses up the user's share of pipe memory: past it, the kernel makes
// new pipes small. What other processes hold leaves a remainder that normal
// pipes fill first.
func smallPipes(t *testing.T) bool {
	for range 400 {
		reader, writer, err := os.Pipe()
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { reader.Close(); writer.Close() })
		if pipeSize(reader, getPipeSize, 0) <= 16384 {
			return true
		}
		pipeSize(reader, setPipeSize, 1<<20)
	}
	return false
}

func TestWorkerThatClosesItsInputUnreadIsRefused(t *testing.T) {
	transport, worker := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	worker.write(t, "worker", strings.Replace(workerScript, "cat >input\n", "exec 0<&-\n", 1))
	for range 20 {
		if !smallPipes(t) {
			t.Skip("this account has no limit on its pipe memory")
		}
		// The request waits for a reader instead of fitting in the pipe.
		request := wireRequest(t, "GET")
		request.Header = http.Header{"X-Pad": {strings.Repeat("a", 60000)}}
		response, err := transport.RoundTrip(request)
		if response != nil {
			// Another process gave memory back meanwhile: the request did fit.
			response.Body.Close()
			continue
		}
		if reasonOf(err) != "protocol" || nativeHelpers.Load() != 0 {
			t.Errorf("a request nobody read: %v, %d helpers left", err, nativeHelpers.Load())
		}
		return
	}
	t.Error("a request nobody read was answered every time")
}
