// apps/ergoptia/src/_shared/core/network/native/go/native_http/isolated_linux_test.go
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

func TestWorkerThatClosesItsInputUnreadIsRefused(t *testing.T) {
	// Past the user's share of pipe memory, the kernel makes new pipes small:
	// the request then waits for a reader instead of fitting in the pipe.
	small := false
	for range 200 {
		reader, writer, err := os.Pipe()
		if err != nil {
			t.Fatal(err)
		}
		defer reader.Close()
		defer writer.Close()
		if pipeSize(reader, getPipeSize, 0) <= 16384 {
			small = true
			break
		}
		pipeSize(reader, setPipeSize, 1<<20)
	}
	if !small {
		t.Skip("this account has no limit on its pipe memory")
	}
	transport, worker := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	worker.write(t, "worker", strings.Replace(workerScript, "cat >input\n", "exec 0<&-\n", 1))
	request := wireRequest(t, "GET")
	request.Header = http.Header{"X-Pad": {strings.Repeat("a", 60000)}}
	if response, err := transport.RoundTrip(request); response != nil || reasonOf(err) != "protocol" || nativeHelpers.Load() != 0 {
		t.Errorf("an answer to a request nobody read: %+v, %v", response, err)
	}
}
