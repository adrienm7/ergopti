// apps/ergoptia/src/_shared/core/network/native/go/native_http/listener_peer_linux_test.go
package nativehttp

import (
	"net"
	"os"
	"syscall"
	"testing"
)

func TestGuardianConnectionMustNotLeakToChildren(t *testing.T) {
	_, connection := dialFixture(t)
	defer connection.Close()
	raw, err := connection.SyscallConn()
	if err != nil {
		t.Fatal(err)
	}
	raw.Control(func(fd uintptr) {
		// F_SETFD without FD_CLOEXEC lets every child inherit the connection.
		if _, _, failure := syscall.Syscall(syscall.SYS_FCNTL, fd, syscall.F_SETFD, 0); failure != 0 {
			t.Error(failure)
		}
	})
	if err := listenerGuardian(connection, os.Getpid()); !refusedListener(err) {
		t.Errorf("an inheritable connection was admitted: %v", err)
	}
	if err := listenerGuardian(&net.UnixConn{}, os.Getpid()); !refusedListener(err) {
		t.Errorf("a connection that was never opened has a peer: %v", err)
	}
}

func TestEventWithoutASessionIsRefused(t *testing.T) {
	event := &listenerEvent{path: "/nonexistent/notice", nonce: listenerTestNonce}
	if err := event.publish(loopbackListener(t), nil, os.Getpid()); !refusedListener(err) || event.connection != nil {
		t.Errorf("no session: %v", err)
	}
}
