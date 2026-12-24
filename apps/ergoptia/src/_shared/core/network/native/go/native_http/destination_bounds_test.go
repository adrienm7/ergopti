//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/destination_bounds_test.go
package nativehttp

import (
	"context"
	"errors"
	"net"
	"net/http"
	"net/url"
	"strings"
	"testing"
	"time"
)

func parsedURL(t *testing.T, text string) *url.URL {
	t.Helper()
	parsed, err := url.Parse(text)
	if err != nil {
		t.Fatal(err)
	}
	return parsed
}

// answerLookups replaces the resolver and returns the names it was asked for.
func answerLookups(t *testing.T, answer func(string) ([]net.IP, error)) *[]string {
	t.Helper()
	original, asked := lookupAddresses, &[]string{}
	t.Cleanup(func() { lookupAddresses = original })
	lookupAddresses = func(_ context.Context, host string) ([]net.IP, error) {
		*asked = append(*asked, host)
		return answer(host)
	}
	return asked
}

func TestPublicAddressEdges(t *testing.T) {
	for value, public := range map[string]bool{
		"239.1.1.1": false, "224.0.1.1": false, "255.255.255.255": false,
		"99.255.255.255": true, "100.127.255.255": false, "100.128.0.0": true,
		"192.0.1.1": true, "192.0.3.1": true, "192.88.98.1": true, "192.88.100.1": true,
		"198.17.255.255": true, "198.20.0.0": true, "198.51.99.1": true, "203.0.114.1": true, "223.255.255.255": true,
		"1fff::1": false, "4000::1": false, "ff0e::1": false, "2001:1ff::1": false, "2001:200::1": true,
		"2001:db9::1": true, "2003::1": true, "3ffd::1": true, "3fff:1000::1": true,
	} {
		if publicAddress(net.ParseIP(value)) != public {
			t.Errorf("%s: public=%v, want %v", value, !public, public)
		}
	}
	defer func() {
		if recover() == nil {
			t.Error("a malformed network list was accepted")
		}
	}()
	mustParseNetwork("10.0.0.0")
}

func TestDestinationExemptsOnlyTheNamedRegistry(t *testing.T) {
	asked := answerLookups(t, func(string) ([]net.IP, error) { return []net.IP{net.ParseIP("10.0.0.5")}, nil })
	refused := func(base, target string) bool {
		t.Helper()
		err := newDestinationPolicy(base, false, nil).check(context.Background(), parsedURL(t, target))
		if err != nil && (!errors.Is(err, errDestinationNotPublic) || reasonOf(err) != "connect" ||
			errors.Unwrap(err).Error() != "destination is not a public address") {
			t.Errorf("%s from %q refused as %v", target, base, err)
		}
		return err != nil
	}
	for _, c := range []struct {
		base, target string
		refused      bool
	}{
		{"https://registry.example/v2", "https://REGISTRY.example/blob", false},
		{"https://registry.example/v2", "https://cdn.example/blob", true},
		{"", "https://registry.example/blob", true},
		{"https://[::1", "https://registry.example/blob", true},
		// A target without a host is not the empty registry.
		{"", "https:///blob", true},
	} {
		if refused(c.base, c.target) != c.refused {
			t.Errorf("%s from %q: refused=%v", c.target, c.base, !c.refused)
		}
	}
	if got := strings.Join(*asked, ","); got != "cdn.example,registry.example,registry.example," {
		t.Errorf("resolved %q", got)
	}
}

func TestDestinationNamesTheLoopbackWithoutTheResolver(t *testing.T) {
	asked := answerLookups(t, func(string) ([]net.IP, error) { return nil, errors.New("no DNS") })
	policy, err := parsePolicy(bootstrapProxyBytes)
	if err != nil {
		t.Fatal(err)
	}
	for _, host := range []string{"localhost", "LOCALHOST.", "a.localhost"} {
		if err := newDestinationPolicy("", false, policy).check(context.Background(), parsedURL(t, "https://"+host+"/")); !errors.Is(err, errDestinationNotPublic) {
			t.Errorf("%s: %v", host, err)
		}
	}
	if len(*asked) != 0 {
		t.Errorf("the resolver was asked for %v", *asked)
	}
}

func TestDestinationCheckStopsWithItsRequest(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	answerLookups(t, func(string) ([]net.IP, error) { cancel(); return nil, errors.New("no DNS") })
	if err := (destinationPolicy{}).check(ctx, parsedURL(t, "https://slow.example/")); !errors.Is(err, context.Canceled) {
		t.Fatalf("a cancelled lookup answered %v", err)
	}
}

func TestDefaultLookupAnswersBothFamilies(t *testing.T) {
	for _, literal := range []string{"192.0.2.7", "2001:db8::7"} {
		addresses, err := lookupAddresses(context.Background(), literal)
		if err != nil || len(addresses) != 1 || !addresses[0].Equal(net.ParseIP(literal)) {
			t.Errorf("%s resolved to %v, %v", literal, addresses, err)
		}
	}
}

func TestRedirectRefusalsNameTheRule(t *testing.T) {
	answerLookups(t, func(string) ([]net.IP, error) { return nil, errors.New("no DNS") })
	ctx := context.Background()
	const prefix = "redirect target not allowed\n"
	for _, c := range []struct{ target, base, complaint string }{
		{"", "https://registry.example", prefix + "missing Location"},
		{"ftp://cdn.example/", "https://registry.example", prefix + "unsupported scheme"},
		{"http://cdn.example/", "https://registry.example", prefix + "https registry redirecting to http"},
		{"https://10.0.0.1/", "https://registry.example", prefix + "Native HTTP request failed: connect"},
		{"http://cdn.example/", "http://registry.example", ""},
		{"http://cdn.example/", "https://[::1", ""},
		{"https://cdn.example/", "https://registry.example", ""},
	} {
		var location *url.URL
		if c.target != "" {
			location = parsedURL(t, c.target)
		}
		got := ""
		if err := ValidateRedirectTarget(ctx, location, c.base, false); err != nil {
			got = err.Error()
		}
		if got != c.complaint {
			t.Errorf("%q from %q: %q, want %q", c.target, c.base, got, c.complaint)
		}
	}
	if err := ValidateRedirectTarget(ctx, nil, "", true); !errors.Is(err, errRedirectNotAllowed) {
		t.Errorf("--insecure accepted a missing Location: %v", err)
	}
}

func TestRedirectPolicyBoundsAndRules(t *testing.T) {
	request, _ := http.NewRequest("GET", "https://10.0.0.1/", nil)
	if err := RedirectPolicy("https://registry.example", false)(request, nil); !errors.Is(err, errRedirectNotAllowed) {
		t.Errorf("a private hop was followed: %v", err)
	}
	insecure := RedirectPolicy("https://registry.example", true)
	if err := insecure(request, make([]*http.Request, 9)); err != nil {
		t.Errorf("the tenth hop was refused: %v", err)
	}
	if err := insecure(request, make([]*http.Request, 10)); err == nil || err.Error() != "stopped after 10 redirects" {
		t.Errorf("the eleventh hop: %v", err)
	}
}

// Transcribed from Ollama 0.40.6 transfer newTransferTransport, not from this port.
func TestRelayHopKeepsTheUpstreamTransferSettings(t *testing.T) {
	transport, dialer := transferTransport(), relayDialer()
	if transport.MaxIdleConns != 100 || transport.MaxIdleConnsPerHost != 100 || transport.IdleConnTimeout != 90*time.Second ||
		!transport.ForceAttemptHTTP2 || transport.DialContext == nil || transport.Proxy != nil {
		t.Errorf("transfer transport %+v", transport)
	}
	if dialer.Timeout != 30*time.Second || dialer.KeepAlive != 180*time.Second {
		t.Errorf("relay dialer %+v", dialer)
	}
}

func TestCheckedWrapDecidesTheDestinationAndTheRelayHop(t *testing.T) {
	selectNative(t, bootstrapProxyBytes, "60")
	plain := &http.Transport{}
	kept, ok := WrapChecked(plain, "https://registry.example", false).(*Transport)
	if !ok || kept.Fallback != http.RoundTripper(plain) || kept.Destination == nil {
		t.Fatalf("a plain transport became %+v", kept)
	}
	if err := kept.Destination(context.Background(), parsedURL(t, "https://10.0.0.1/")); !errors.Is(err, errDestinationNotPublic) {
		t.Errorf("a private destination was admitted: %v", err)
	}
	if err := kept.Destination(context.Background(), parsedURL(t, "https://localhost/")); !errors.Is(err, errDestinationNotPublic) {
		t.Errorf("the policy's loopback names are unknown: %v", err)
	}
	reached := false
	replaced, ok := WrapChecked(opaqueRoundTripper{&reached}, "", true).(*Transport)
	if fallback, isPlain := replaced.Fallback.(*http.Transport); !ok || !isPlain || fallback.MaxIdleConns != 100 {
		t.Fatalf("an opaque transport stayed the relay hop: %+v", replaced.Fallback)
	}
	if err := replaced.Destination(context.Background(), parsedURL(t, "https://10.0.0.1/")); err != nil {
		t.Errorf("--insecure still checks addresses: %v", err)
	}
	t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP_IDLE_TIMEOUT", "0")
	if _, refused := WrapChecked(plain, "", false).(unavailableTransport); !refused {
		t.Error("an invalid capability fell back to the original transport")
	}
}
