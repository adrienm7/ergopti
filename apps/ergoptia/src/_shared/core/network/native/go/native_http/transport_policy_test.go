//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/transport_policy_test.go
package nativehttp

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"
)

// selectNative turns the packaged capability on with one policy file.
func selectNative(t *testing.T, policy []byte, idle string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "policy.json")
	if err := os.WriteFile(path, policy, 0o600); err != nil {
		t.Fatal(err)
	}
	t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", "1")
	t.Setenv("ERGOPTI_OLLAMA_NETWORK_BOOTSTRAP", "")
	t.Setenv("ERGOPTI_OLLAMA_NETWORK_POLICY", path)
	t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP_IDLE_TIMEOUT", idle)
	return path
}

func TestFailureStagesAreTheSharedClosedSet(t *testing.T) {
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
	if err := json.Unmarshal(content, &declared); err != nil || len(declared.Stages) == 0 {
		t.Fatalf("%d stages, %v", len(declared.Stages), err)
	}
	reasons := []string{"", "complete", "deadline", "cancelled", "offline", "certificate", "proxy", "connect", "unavailable", "protocol", "content_encoding"}
	for _, stage := range declared.Stages {
		for _, reason := range reasons {
			want := slices.Contains(stage.Reasons, reason)
			if validNativeFailureStage(stage.Code, reason) != want {
				t.Errorf("%s/%s: valid=%v, want %v", stage.Code, reason, !want, want)
			}
		}
	}
	for _, reason := range reasons {
		if validNativeFailureStage("", reason) || validNativeFailureStage("native_weather", reason) {
			t.Errorf("an unknown stage is valid for %q", reason)
		}
	}
}

type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(request *http.Request) (*http.Response, error) { return f(request) }

func TestForeignAuthorityReceivesNoCredential(t *testing.T) {
	var sent http.Header
	foreign := false
	fence := &authorityFence{foreign: &foreign, upstream: roundTrip(func(request *http.Request) (*http.Response, error) {
		sent = request.Header
		return &http.Response{StatusCode: 204}, nil
	})}
	request, _ := http.NewRequest("GET", "https://origin.example/", nil)
	secrets := []string{"Authorization", "Proxy-Authorization", "Cookie", "Cookie2"}
	for _, name := range append([]string{"Accept"}, secrets...) {
		request.Header.Set(name, "secret")
	}
	for _, foreign = range []bool{false, true} {
		response, err := fence.RoundTrip(request)
		if err != nil || response.StatusCode != 204 || sent.Get("Accept") != "secret" {
			t.Fatalf("foreign=%v: %v %v", foreign, sent, err)
		}
		for _, name := range secrets {
			if (sent.Get(name) == "") != foreign {
				t.Errorf("foreign=%v sent %s=%q", foreign, name, sent.Get(name))
			}
			if request.Header.Get(name) != "secret" {
				t.Errorf("the caller's own request lost %s", name)
			}
		}
	}
}

func TestClientErrorsBecomeClosedReasons(t *testing.T) {
	private := "https://origin.example/?token=private"
	for _, c := range []struct {
		cause  error
		reason string
	}{
		{fail("offline"), "offline"},
		{&Error{Reason: "unavailable", NativeFailureStage: "native_policy_load"}, "unavailable"},
		{fmt.Errorf("sent: %w", context.Canceled), "cancelled"},
		{fmt.Errorf("sent: %w", context.DeadlineExceeded), "deadline"},
		{&tls.CertificateVerificationError{Err: errors.New("untrusted")}, "certificate"},
		{x509.UnknownAuthorityError{}, "certificate"},
		{x509.HostnameError{Certificate: &x509.Certificate{}, Host: "origin.example"}, "certificate"},
		{x509.CertificateInvalidError{Reason: x509.Expired}, "certificate"},
		{errors.New("connection refused"), "connect"},
	} {
		client := &http.Client{Transport: roundTrip(func(*http.Request) (*http.Response, error) { return nil, c.cause })}
		request, _ := http.NewRequest("GET", private, nil)
		t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", "1")
		response, err := Do(client, request)
		var native *Error
		if response != nil || !errors.As(err, &native) || native.Reason != c.reason || !errors.Is(err, c.cause) || strings.Contains(err.Error(), "origin.example") {
			t.Errorf("%v: %v, want the reason %q", c.cause, err, c.reason)
		}
		t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", "0")
		var wrapped *url.Error
		if _, err := Do(client, request); !errors.As(err, &wrapped) || wrapped.URL != private {
			t.Errorf("without the capability the client's own error changed: %v", err)
		}
	}
}

// hopServer answers a chain of redirects, then the body "arrived".
func hopServer(t *testing.T, hops int) *httptest.Server {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var hop int
		fmt.Sscanf(r.URL.Path, "/%d", &hop)
		if hop < hops {
			http.Redirect(w, r, fmt.Sprintf("/%d", hop+1), http.StatusFound)
			return
		}
		io.WriteString(w, "arrived")
	}))
	t.Cleanup(server.Close)
	return server
}

func TestClientWithoutItsOwnRulesFollowsNineHops(t *testing.T) {
	for _, selected := range []string{"1", "0"} {
		t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", selected)
		for hops, arrives := range map[int]bool{9: true, 10: false} {
			// No transport and no redirect rule: both defaults are the client's.
			request, _ := http.NewRequest("GET", hopServer(t, hops).URL+"/0", nil)
			response, err := Do(&http.Client{}, request)
			if (err == nil) != arrives {
				t.Fatalf("%d hops: %v", hops, err)
			}
			if response != nil {
				body, _ := io.ReadAll(response.Body)
				response.Body.Close()
				if arrives && string(body) != "arrived" {
					t.Errorf("%d hops: body %q", hops, body)
				}
			}
			if !arrives && selected == "1" && reasonOf(err) != "protocol" {
				t.Errorf("an endless redirect was reported as %v", err)
			}
		}
	}
}

func TestPolicyFileRefusals(t *testing.T) {
	directory := t.TempDir()
	if _, err := readPolicy(filepath.Join(directory, "missing")); reasonOf(err) != "unavailable" {
		t.Errorf("a missing policy: %v", err)
	}
	if _, err := readPolicy(directory); reasonOf(err) != "protocol" {
		t.Errorf("an unreadable policy: %v", err)
	}
	for size, accepted := range map[int]bool{65536: true, 65537: false} {
		path := filepath.Join(directory, "policy")
		os.WriteFile(path, append(append([]byte{}, bootstrapProxyBytes...), strings.Repeat(" ", size-len(bootstrapProxyBytes))...), 0o600)
		if policy, err := readPolicy(path); (policy != nil) != accepted || !accepted && reasonOf(err) != "protocol" {
			t.Errorf("a policy of %d bytes: %v", size, err)
		}
	}
}

func TestPolicyRefusesEachIncompleteRule(t *testing.T) {
	const valid = `{"schema_version":1,"environment_precedence":{"http":["h"],"https":["s"]},"environment_bypass_precedence":["n"],` +
		`"loopback":{"dns_hosts":["localhost"],"dns_suffixes":[".localhost"],"ipv4_cidrs":["127.0.0.0/8"],"ipv6_addresses":["::1"]}}`
	for _, c := range []struct {
		from, to string
		accepted bool
	}{
		{"", "", true},
		{`[".localhost"]`, `[]`, true},
		{`["h"]`, `["h","s"]`, true},
		{`:1`, `:2`, false},
		{`{"schema`, `["schema`, false},
		{`["h"]`, `[]`, false}, {`["s"]`, `[]`, false}, {`["n"]`, `[]`, false},
		{`["localhost"]`, `[]`, false}, {`["127.0.0.0/8"]`, `[]`, false}, {`["::1"]`, `[]`, false},
		{`["h"]`, `[""]`, false}, {`["s"]`, `["s","s"]`, false}, {`["n"]`, `["n","n"]`, false}, {`["h"]`, `["h","h"]`, false},
		{`["h"]`, `["a=b"]`, false}, {`["h"]`, `["a b"]`, false}, {`["h"]`, `["a\tb"]`, false},
		{`["h"]`, `["a\nb"]`, false}, {`["h"]`, `["a\rb"]`, false}, {`["h"]`, `["a\u0000b"]`, false},
		{`["127.0.0.0/8"]`, `["127.0.0.1"]`, false}, {`["127.0.0.0/8"]`, `["fc00::/7"]`, false},
		{`["::1"]`, `["loop"]`, false}, {`["::1"]`, `["127.0.0.1"]`, false},
	} {
		policy, err := parsePolicy([]byte(strings.Replace(valid, c.from, c.to, 1)))
		if (policy != nil) != c.accepted || (err == nil) != c.accepted || err != nil && reasonOf(err) != "protocol" {
			t.Errorf("%s -> %s: accepted=%v, %v", c.from, c.to, policy != nil, err)
		}
	}
	policy, _ := parsePolicy([]byte(valid))
	if !reflect.DeepEqual(policy.Orders, map[string][]string{"http": {"h"}, "https": {"s"}}) || !reflect.DeepEqual(policy.BypassOrder, []string{"n"}) ||
		!reflect.DeepEqual(policy.Loopback.Hosts, []string{"localhost"}) || !reflect.DeepEqual(policy.Loopback.Suffixes, []string{".localhost"}) ||
		!reflect.DeepEqual(policy.Loopback.Networks, []string{"127.0.0.0/8"}) || !reflect.DeepEqual(policy.Loopback.IPv6, []string{"::1"}) {
		t.Errorf("policy %+v", policy)
	}
}

func TestHostAndPortAreNormalized(t *testing.T) {
	for target, want := range map[string][2]string{
		"https://Origin.Example./": {"origin.example", "443"}, "http://origin.example/": {"origin.example", "80"},
		"https://origin.example:8443/": {"origin.example", "8443"}, "ftp://origin.example/": {"origin.example", "80"},
		"https://[::1]/": {"::1", "443"},
	} {
		if host, port := hostPort(parsedURL(t, target)); host != want[0] || port != want[1] {
			t.Errorf("%s: %s %s", target, host, port)
		}
	}
}

func TestBypassSelections(t *testing.T) {
	policy, err := parsePolicy(bootstrapProxyBytes)
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		target, bypass string
		direct         bool
	}{
		{"https://localhost/", "", true}, {"https://LOCALHOST./", "", true}, {"https://.localhost/", "", false}, {"https://notlocalhost/", "", false},
		{"https://127.0.0.1/", "", true}, {"https://128.0.0.1/", "", false}, {"https://[::1]/", "", true}, {"https://[::2]/", "", false},
		{"https://a.example/", "*", true}, {"https://a.example/", " b.example , A.Example ", true},
		{"https://a.example/", "10.0.0.0/8,a.example", true}, {"https://10.9.9.9/", "10.0.0.0/8", true}, {"https://11.0.0.1/", "10.0.0.0/8", false},
		{"https://a.example/", "10.0.0.1,a.example", true}, {"https://10.0.0.1/", "10.0.0.1", true}, {"https://10.0.0.2/", "10.0.0.1", false},
		{"https://a.example/", "http://a%zz/,a.example", true}, {"https://a.example/", "user@a.example,b.example", false},
		{"https://a.example/", "//,a.example", true}, {"https://a.example/", ",,", false},
		{"https://a.example/", "a.example:80,b.example", false}, {"https://a.example/", "a.example:80,a.example:443", true},
		{"https://a.example/", "*.", false}, {"https://a.example/", ".,a.example", true},
		{"https://x.a.example/", "a.example", true}, {"https://xa.example/", "a.example", false}, {"https://x.a.example/", ".a.example.", true},
	} {
		if got := policy.direct(parsedURL(t, c.target), map[string]string{"no_proxy": c.bypass}); got != c.direct {
			t.Errorf("%s past %q: direct=%v", c.target, c.bypass, got)
		}
	}
	for _, c := range []struct {
		environment map[string]string
		direct      bool
	}{
		{map[string]string{"NO_PROXY": "a.example"}, true},
		{map[string]string{"no_proxy": "", "NO_PROXY": "a.example"}, true},
		{map[string]string{"no_proxy": "b.example", "NO_PROXY": "a.example"}, false},
	} {
		if got := policy.direct(parsedURL(t, "https://a.example/"), c.environment); got != c.direct {
			t.Errorf("%v: direct=%v", c.environment, got)
		}
	}
}

func TestEnvironmentSnapshotKeepsWholeValues(t *testing.T) {
	t.Setenv("ERGOPTI_TEST_VALUE", "a=b=c")
	t.Setenv("ERGOPTI_TEST_EMPTY", "")
	snapshot := environmentSnapshot()
	if value, known := snapshot["ERGOPTI_TEST_EMPTY"]; snapshot["ERGOPTI_TEST_VALUE"] != "a=b=c" || !known || value != "" || len(snapshot) != len(os.Environ()) {
		t.Fatalf("snapshot of %d variables, %q", len(snapshot), snapshot["ERGOPTI_TEST_VALUE"])
	}
}

func TestWrapSelectsTheNativeTransportOnlyWhole(t *testing.T) {
	original := &http.Transport{}
	t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", "true")
	if Wrap(original) != http.RoundTripper(original) || Wrap(nil) != http.DefaultTransport {
		t.Error("an unselected capability replaced the caller's transport")
	}
	selectNative(t, bootstrapProxyBytes, "1.5")
	transport, ok := Wrap(original).(*Transport)
	if !ok || transport.Fallback != http.RoundTripper(original) || transport.IdleTimeout != 1500*time.Millisecond || transport.Destination != nil ||
		transport.Policy == nil || transport.Policy.Version != 1 || transport.Environment()["ERGOPTI_OLLAMA_NATIVE_HTTP_IDLE_TIMEOUT"] != "1.5" {
		t.Fatalf("selected transport %+v", transport)
	}
	if transport, ok := Wrap(nil).(*Transport); !ok || transport.Fallback != http.DefaultTransport {
		t.Error("a client without a transport lost its default")
	}
	if _, err := transport.ResolveWorker(); reasonOf(err) != "unavailable" {
		t.Errorf("a worker resolved without a launcher: %v", err)
	}
	for idle, accepted := range map[string]bool{
		"0.001": true, "9223372036": true, "9223372037": false, "0": false, "-1": false, "NaN": false, "Inf": false, "-Inf": false, "1e400": false, "soon": false, "": false,
	} {
		t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP_IDLE_TIMEOUT", idle)
		wrapped := Wrap(original)
		_, selected := wrapped.(*Transport)
		if _, refused := wrapped.(unavailableTransport); selected != accepted || refused == accepted {
			t.Errorf("idle timeout %q gave %T", idle, wrapped)
		}
	}
	path := selectNative(t, []byte(`{}`), "1")
	for _, prepare := range []func(){func() {}, func() { os.Remove(path) }} {
		prepare()
		response, err := Wrap(original).RoundTrip(wireRequest(t, "GET"))
		if response != nil || reasonOf(err) != "unavailable" {
			t.Errorf("an invalid policy still served: %v", err)
		}
	}
	selectNative(t, bootstrapProxyBytes, "1")
	t.Setenv("ERGOPTI_OLLAMA_NETWORK_BOOTSTRAP", "/missing/network.json")
	if _, err := Wrap(original).RoundTrip(wireRequest(t, "GET")); reasonOf(err) != "unavailable" {
		t.Errorf("a refused bootstrap still served: %v", err)
	}
}

// askedWorker is a transport whose worker lookup only tells it was reached.
func askedWorker(t *testing.T) (*Transport, error) {
	t.Helper()
	policy, err := parsePolicy(bootstrapProxyBytes)
	if err != nil {
		t.Fatal(err)
	}
	reached := errors.New("the worker was asked for")
	return &Transport{Policy: policy, IdleTimeout: 1, ResolveWorker: func() (string, error) { return "", reached },
		Environment: func() map[string]string { return nil }}, reached
}

func TestRequestsTheWorkerCannotCarryAreRefusedBeforeIt(t *testing.T) {
	for name, change := range map[string]func(*Transport){
		"no policy":      func(transport *Transport) { transport.Policy = nil },
		"no environment": func(transport *Transport) { transport.Environment = nil },
		"no worker":      func(transport *Transport) { transport.ResolveWorker = nil },
		"no idle clock":  func(transport *Transport) { transport.IdleTimeout = 0 },
		"negative clock": func(transport *Transport) { transport.IdleTimeout = -1 },
	} {
		transport, _ := askedWorker(t)
		change(transport)
		if response, err := transport.RoundTrip(wireRequest(t, "GET")); response != nil || reasonOf(err) != "protocol" {
			t.Errorf("%s: %v", name, err)
		}
	}
	transport, reached := askedWorker(t)
	for _, request := range []*http.Request{nil, {Method: "GET"}} {
		if _, err := transport.RoundTrip(request); reasonOf(err) != "protocol" {
			t.Errorf("a request without a URL: %v", err)
		}
	}
	for _, c := range []struct{ method, target, body, reason string }{
		{"GET", "https://a.example/", "", ""}, {"HEAD", "http://a.example/", "", ""},
		{"GET", "ftp://a.example/", "", "protocol"}, {"GET", "https://user@a.example/", "", "protocol"},
		{"GET", "https://a.example/#part", "", "protocol"}, {"GET", "https:///path", "", "protocol"},
		{"POST", "https://a.example/", "", "unavailable"}, {"GET", "https://a.example/", "content", "unavailable"},
	} {
		request, _ := http.NewRequest(c.method, "https://placeholder.example/", nil)
		request.URL = parsedURL(t, c.target)
		if c.body != "" {
			request.Body = io.NopCloser(strings.NewReader(c.body))
		}
		_, err := transport.RoundTrip(request)
		if c.reason == "" && err != reached || reasonOf(err) != c.reason {
			t.Errorf("%s %s %q: %v, want %q", c.method, c.target, c.body, err, c.reason)
		}
	}
	empty := wireRequest(t, "GET")
	empty.Body = http.NoBody
	if _, err := transport.RoundTrip(empty); err != reached {
		t.Errorf("an empty body was refused: %v", err)
	}
}

func TestPassedDeadlineNeverStartsAWorker(t *testing.T) {
	transport, worker := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	ctx, cancel := context.WithDeadline(context.Background(), time.Now().Add(-time.Second))
	defer cancel()
	request, _ := http.NewRequestWithContext(ctx, "GET", "https://origin.example/", nil)
	if _, err := transport.RoundTrip(request); err != context.DeadlineExceeded {
		t.Errorf("a passed deadline answered %v", err)
	}
	if _, err := os.Stat(filepath.Join(worker.folder, "input")); err == nil {
		t.Error("a request without time left reached the worker")
	}
}

func TestExplicitRelayIsTheFirstNamedOne(t *testing.T) {
	seen := make(chan string, 1)
	closed := make(chan struct{}, 4)
	relay := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seen <- r.URL.String()
		io.WriteString(w, "relayed")
	}))
	relay.Config.ConnState = func(_ net.Conn, state http.ConnState) {
		if state == http.StateClosed {
			closed <- struct{}{}
		}
	}
	relay.Start()
	defer relay.Close()
	transport, reached := askedWorker(t)
	transport.Fallback = &http.Transport{}
	environment := map[string]string{"http_proxy": "", "all_proxy": relay.URL, "ALL_PROXY": "http://127.0.0.1:1"}
	transport.Environment = func() map[string]string { return environment }
	request, _ := http.NewRequest("POST", "http://a.example/", strings.NewReader("any body"))
	response, err := transport.RoundTrip(request)
	if err != nil {
		t.Fatal(err)
	}
	body, err := io.ReadAll(response.Body)
	if err != nil || string(body) != "relayed" || <-seen != "http://a.example/" {
		t.Fatalf("%q %v", body, err)
	}
	if err := response.Body.Close(); err != nil {
		t.Fatal(err)
	}
	select {
	case <-closed:
	case <-time.After(30 * time.Second):
		t.Error("the relay connection outlived its response")
	}
	for value, reason := range map[string]string{"http://%zz": "proxy", "relay.example": "proxy", "http://": "proxy", "http://127.0.0.1:1": ""} {
		environment["all_proxy"] = value
		request, _ := http.NewRequest("GET", "http://a.example/", nil)
		if response, err := transport.RoundTrip(request); response != nil || err == nil || err == reached || reasonOf(err) != reason {
			t.Errorf("relay %q: %v", value, err)
		}
	}
	environment["SSL_CERT_FILE"], environment["all_proxy"] = "/missing/anchor.pem", relay.URL
	if _, err := transport.RoundTrip(wireRequest(t, "GET")); reasonOf(err) != "certificate" {
		t.Errorf("a missing anchor was ignored: %v", err)
	}
	carried := errors.New("carried by the caller's own transport")
	transport.Fallback = roundTrip(func(*http.Request) (*http.Response, error) { return nil, carried })
	if _, err := transport.RoundTrip(wireRequest(t, "GET")); err != carried {
		t.Errorf("an opaque transport lost its request: %v", err)
	}
}

func TestHeaderNamesAreTokens(t *testing.T) {
	if validHeaderName("") {
		t.Error("an empty name is a token")
	}
	const token = "!#$%&'*+-.^_`|~0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
	for code := rune(0); code < 256; code++ {
		if want := strings.ContainsRune(token, code); validHeaderName("X"+string(code)) != want {
			t.Errorf("%q: valid=%v", code, !want)
		}
	}
}

func TestObjectsCarryExactlyTheirFields(t *testing.T) {
	for payload, accepted := range map[string]bool{
		`{"a":1,"b":"x"}`: true, ` {"b":"x","a":1} `: true,
		`{"a":1}`: false, `{"a":1,"b":"x","c":1}`: false, `{"a":1,"c":"x"}`: false, `{"a":1,"a":1}`: false,
		`{"a":null,"b":"x"}`: false, `{"a":"1","b":"x"}`: false, `{"a":1,"b":"x"`: false, `{"a":1,"b":}`: false, `{"a":1 "b":"x"}`: false,
		`{"a":1,"b":"x"}{}`: false, `{"a":1,"b":"x"}]`: false, `[]`: false, `[1,2]`: false, `1`: false, ``: false,
	} {
		var target struct {
			A int
			B string
		}
		err := decodeObject([]byte(payload), &target, "a", "b")
		if (err == nil) != accepted || err != nil && reasonOf(err) != "protocol" || accepted && (target.A != 1 || target.B != "x") {
			t.Errorf("%s: %+v %v", payload, target, err)
		}
	}
}
