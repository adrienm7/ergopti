//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/transport_edges_test.go
package nativehttp

import (
	"context"
	"crypto/x509"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"
)

// protocolStage is one failure stage that may refuse with "protocol".
func protocolStage(t *testing.T) string {
	t.Helper()
	content, err := os.ReadFile(filepath.Join("..", "..", "..", "data", "native_http_failure_stages.json"))
	if err != nil {
		t.Fatal(err)
	}
	var declared struct {
		Stages []struct {
			Code    string
			Reasons []string
		}
	}
	if err := json.Unmarshal(content, &declared); err != nil {
		t.Fatal(err)
	}
	for _, stage := range declared.Stages {
		if slices.Contains(stage.Reasons, "protocol") {
			return stage.Code
		}
	}
	t.Fatal("no stage refuses with protocol")
	return ""
}

func TestRefusedRedirectKeepsItsResponse(t *testing.T) {
	t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", "1")
	server := hopServer(t, 1)
	for _, c := range []struct {
		cause  error
		reason string
	}{
		{fail("offline"), "offline"}, {context.Canceled, "cancelled"}, {context.DeadlineExceeded, "deadline"},
		{x509.CertificateInvalidError{Reason: x509.Expired}, "certificate"}, {errors.New("refused"), "connect"},
	} {
		client := &http.Client{CheckRedirect: func(*http.Request, []*http.Request) error { return c.cause }}
		request, _ := http.NewRequest("GET", server.URL+"/0", nil)
		response, err := Do(client, request)
		if response == nil || response.StatusCode != http.StatusFound || reasonOf(err) != c.reason {
			t.Errorf("%v: %+v, %v", c.cause, response, err)
		}
	}
}

func TestOnlyTheCapabilityRefusesADowngrade(t *testing.T) {
	plain := hopServer(t, 0)
	secure := httptest.NewTLSServer(http.RedirectHandler(plain.URL+"/0", http.StatusFound))
	defer secure.Close()
	for selected, reason := range map[string]string{"1": "certificate", "0": ""} {
		t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", selected)
		request, _ := http.NewRequest("GET", secure.URL, nil)
		response, err := Do(secure.Client(), request)
		if reasonOf(err) != reason || (err == nil) != (reason == "") {
			t.Errorf("selected=%s: %v", selected, err)
		}
		if response != nil {
			response.Body.Close()
		}
	}
}

func TestPolicyFileIsClosed(t *testing.T) {
	path := filepath.Join(t.TempDir(), "policy")
	if err := os.WriteFile(path, bootstrapProxyBytes, 0o600); err != nil {
		t.Fatal(err)
	}
	before := openFiles(t)
	for range 5 {
		if _, err := readPolicy(path); err != nil {
			t.Fatal(err)
		}
	}
	if after := openFiles(t); after != before {
		t.Errorf("%d policy files stayed open", after-before)
	}
}

func TestLoopbackNeverUsesAnExplicitRelay(t *testing.T) {
	transport, reached := askedWorker(t)
	transport.Fallback = &http.Transport{}
	transport.Environment = func() map[string]string { return map[string]string{"http_proxy": "http://127.0.0.1:1"} }
	request, _ := http.NewRequest("GET", "http://localhost/", nil)
	if _, err := transport.RoundTrip(request); err != reached {
		t.Errorf("a loopback request left the machine: %v", err)
	}
}

func TestEmptyBypassSelectionMatchesNothing(t *testing.T) {
	policy, err := parsePolicy(bootstrapProxyBytes)
	if err != nil {
		t.Fatal(err)
	}
	for _, target := range []string{"https://a../", "https://mutated/", "https://a.example/"} {
		for _, bypass := range []string{"", "*.", "//", ","} {
			if policy.direct(parsedURL(t, target), map[string]string{"no_proxy": bypass}) {
				t.Errorf("%s was sent past %q", target, bypass)
			}
		}
	}
}

// relayConn tells when it is closed.
type relayConn struct {
	net.Conn
	closed chan struct{}
}

func (c *relayConn) Close() error {
	select {
	case <-c.closed:
	default:
		close(c.closed)
	}
	return c.Conn.Close()
}

func TestRelayHopKeepsTheCallersDialerWithoutADestinationRule(t *testing.T) {
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { io.WriteString(w, "relayed") }))
	defer relay.Close()
	for _, checked := range []bool{false, true} {
		transport, _ := askedWorker(t)
		dialled := 0
		transport.Fallback = &http.Transport{DialContext: func(ctx context.Context, network, address string) (net.Conn, error) {
			dialled++
			return (&net.Dialer{}).DialContext(ctx, network, address)
		}}
		transport.Environment = func() map[string]string { return map[string]string{"http_proxy": relay.URL} }
		if checked {
			transport.Destination = newDestinationPolicy("", true, nil).check
		}
		request, _ := http.NewRequest("GET", "http://a.example/", nil)
		response, err := transport.RoundTrip(request)
		if err != nil {
			t.Fatal(err)
		}
		response.Body.Close()
		if (dialled == 0) != checked {
			t.Errorf("checked=%v: the caller's dialer ran %d times", checked, dialled)
		}
	}
}

func TestRelayConnectionDialledTooLateIsClosed(t *testing.T) {
	relay := httptest.NewServer(http.NotFoundHandler())
	defer relay.Close()
	dialling, release, closed := make(chan struct{}), make(chan struct{}), make(chan struct{})
	transport, _ := askedWorker(t)
	transport.Fallback = &http.Transport{DialContext: func(_ context.Context, network, address string) (net.Conn, error) {
		close(dialling)
		<-release
		conn, err := net.Dial(network, address)
		return &relayConn{conn, closed}, err
	}}
	transport.Environment = func() map[string]string { return map[string]string{"http_proxy": relay.URL} }
	ctx, cancel := context.WithCancel(context.Background())
	request, _ := http.NewRequestWithContext(ctx, "GET", "http://a.example/", nil)
	go func() {
		<-dialling
		cancel()
	}()
	if response, err := transport.RoundTrip(request); response != nil || !errors.Is(err, context.Canceled) {
		t.Fatalf("a cancelled dial: %v", err)
	}
	close(release)
	select {
	case <-closed:
	case <-time.After(20 * time.Second):
		t.Error("the late relay connection stayed open")
	}
}

type brokenCloser struct{ io.Reader }

func (brokenCloser) Close() error { return io.ErrClosedPipe }

func TestRelayBodyReportsItsOwnClose(t *testing.T) {
	if err := (&fallbackBody{brokenCloser{}, &http.Transport{}}).Close(); err != io.ErrClosedPipe {
		t.Errorf("the body's failure became %v", err)
	}
}

func TestShortRemainingTimeStillReachesTheWorker(t *testing.T) {
	transport, worker := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	ctx := timedContext{context.Background(), func() time.Time { return time.Now().Add(900 * time.Millisecond) }}
	if _, _, err := exchange(transport, wireRequest(t, "GET").WithContext(ctx)); err != nil {
		t.Fatalf("less than a second left: %v", err)
	}
	if left := strings.Split(worker.read(t, "arguments"), "\n")[2]; !strings.HasPrefix(left, "0.8") {
		t.Errorf("time left %q", left)
	}
}

func TestWorkerWithoutAnEnvironmentNeverStarts(t *testing.T) {
	transport, worker := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	embedded(t, &bootstrapPolicyBytes, `"schema_version": 1`, `"schema_version": 2`)
	if response, err := transport.RoundTrip(wireRequest(t, "GET")); response != nil || reasonOf(err) != "protocol" {
		t.Errorf("%v", err)
	}
	if _, err := os.Stat(filepath.Join(worker.folder, "input")); err == nil {
		t.Error("the worker started")
	}
}

// withFreeFiles leaves only so many descriptors to open during one action.
func withFreeFiles(t *testing.T, free int, action func()) {
	t.Helper()
	// The limit is one past the last descriptor the action may still take.
	limit := uint64(0)
	var probes []*os.File
	for range free + 1 {
		probe, err := os.Open(os.DevNull)
		if err != nil {
			t.Fatal(err)
		}
		limit = max(limit, uint64(probe.Fd()))
		probes = append(probes, probe)
	}
	for _, probe := range probes {
		probe.Close()
	}
	var original syscall.Rlimit
	if err := syscall.Getrlimit(syscall.RLIMIT_NOFILE, &original); err != nil {
		t.Fatal(err)
	}
	limited := original
	limited.Cur = limit
	if err := syscall.Setrlimit(syscall.RLIMIT_NOFILE, &limited); err != nil {
		t.Fatal(err)
	}
	defer syscall.Setrlimit(syscall.RLIMIT_NOFILE, &original)
	action()
}

func TestWorkerWithoutDescriptorsIsUnavailable(t *testing.T) {
	for _, free := range []int{0, 1, 2, 3, 4} {
		transport, worker := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
		var response *http.Response
		var err error
		withFreeFiles(t, free, func() { response, err = transport.RoundTrip(wireRequest(t, "GET")) })
		if response != nil || reasonOf(err) != "unavailable" || nativeHelpers.Load() != 0 {
			t.Errorf("%d free descriptors: %v", free, err)
		}
		if _, err := os.Stat(filepath.Join(worker.folder, "input")); err == nil {
			t.Errorf("%d free descriptors: the worker started", free)
		}
	}
}

func TestBodylessAnswersAreJudgedBeforeTheyAreReturned(t *testing.T) {
	for name, c := range map[string]struct{ wire, reason string }{
		"data that reads like a verdict": {head(200, "") + wireFrame('D', wireSuccess), "protocol"},
		"refused":                        {head(200, "") + wireFrame('C', `{"version":1,"success":false,"reason":"offline"}`), "offline"},
	} {
		transport, _ := newWorker(t, 0, c.wire)
		if response, err := transport.RoundTrip(wireRequest(t, "HEAD")); response != nil || reasonOf(err) != c.reason {
			t.Errorf("%s: %+v, %v", name, response, err)
		}
	}
	transport, worker := newWorker(t, 0, head(200, ""))
	worker.write(t, "hold", "")
	transport.IdleTimeout = time.Second
	if response, err := transport.RoundTrip(wireRequest(t, "HEAD")); response != nil || reasonOf(err) != "deadline" {
		t.Errorf("silent: %+v, %v", response, err)
	}
	for length, body := range map[string]string{"1": "a", "10": "0123456789"} {
		transport, _ := newWorker(t, 0, head(200, `["Content-Length","`+length+`"]`)+wireFrame('D', body)+wireFrame('C', wireSuccess))
		if response, got, err := exchange(transport, wireRequest(t, "GET")); err != nil || got != body || response.ContentLength != int64(len(body)) {
			t.Errorf("%s bytes: %q, %v", length, got, err)
		}
	}
}

func TestOnlyMacOSHasAWorker(t *testing.T) {
	if runtime.GOOS == "darwin" {
		t.Skip("macOS ships a worker")
	}
	if path, err := resolveWorker(); path != "" || reasonOf(err) != "unavailable" {
		t.Errorf("worker %q, %v", path, err)
	}
	t.Setenv("ERGOPTI_OLLAMA_NETWORK_BOOTSTRAP", "")
	if snapshot, err := loadNetworkBootstrap(); snapshot != nil || err != nil || loadNativeSession("") != nil {
		t.Errorf("snapshot %+v, %v", snapshot, err)
	}
}

func TestRangeOffsetsAreDecimal(t *testing.T) {
	response := &http.Response{StatusCode: http.StatusPartialContent, Header: http.Header{"Content-Range": {"bytes 10-19/20"}}, Body: http.NoBody}
	if err := AlignRange(response, 10, func() {}); err != nil {
		t.Error(err)
	}
}
