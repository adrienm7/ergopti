package proxyrelay

import (
	"bufio"
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

var patient = Timings{Dial: 20 * time.Second, Handshake: 20 * time.Second, Idle: 20 * time.Second}

// scriptedProxy answers the nth request of its connections with the nth reply,
// records each request head as sent, then echoes. After the last reply it says
// when the relay hung up.
type scriptedProxy struct {
	upstream Upstream
	heads    chan string
	ended    chan struct{}
	accepted atomic.Int32
}

func startScripted(t *testing.T, replies ...string) *scriptedProxy {
	t.Helper()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	proxy := &scriptedProxy{heads: make(chan string, 16), ended: make(chan struct{}, 16)}
	if proxy.upstream, err = ParseUpstream("http://" + listener.Addr().String()); err != nil {
		t.Fatal(err)
	}
	go func() {
		next := 0
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			proxy.accepted.Add(1)
			reader := bufio.NewReader(conn)
			for next < len(replies) {
				head := ""
				for !strings.HasSuffix(head, "\r\n\r\n") {
					line, err := reader.ReadString('\n')
					if err != nil {
						break
					}
					head += line
				}
				if head == "" {
					break
				}
				proxy.heads <- head
				io.WriteString(conn, replies[next])
				next++
			}
			io.Copy(conn, reader)
			conn.Close()
			proxy.ended <- struct{}{}
		}
	}()
	return proxy
}

func waitFor(t *testing.T, signal <-chan struct{}, what string) {
	t.Helper()
	select {
	case <-signal:
	case <-time.After(20 * time.Second):
		t.Fatalf("%s never happened", what)
	}
}

const (
	accepted   = "HTTP/1.1 200 OK\r\n\r\n"
	forbidden  = "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n"
	signedOnce = "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Negotiate\r\nContent-Length: 0\r\n\r\n"
)

func challenged(challenge, extra string) string {
	return "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: " + challenge + "\r\n" + extra + "Content-Length: 0\r\n\r\n"
}

// countingAuth records its exchanges and answers "leg<n>" each time.
type countingAuth struct {
	refused  error
	silent   bool
	received []string
	closed   int
}

func (*countingAuth) Supports(Scheme) bool { return true }

func (a *countingAuth) NewContext(Scheme, string) (SecurityContext, error) {
	if a.refused != nil {
		return nil, a.refused
	}
	return a, nil
}

func (a *countingAuth) Step(challenge []byte) ([]byte, error) {
	a.received = append(a.received, string(challenge))
	if a.silent {
		return []byte{}, nil
	}
	return []byte(fmt.Sprintf("leg%d", len(a.received))), nil
}

func (a *countingAuth) Close() { a.closed++ }

func TestUpstreamIsOnePlainProxyAddress(t *testing.T) {
	for raw, want := range map[string]Upstream{
		"http://proxy.example:1":      {"proxy.example:1", "proxy.example"},
		"http://proxy.example:65535/": {"proxy.example:65535", "proxy.example"},
		"http://[::1]:8080":           {"[::1]:8080", "::1"},
	} {
		if got, err := ParseUpstream(raw); err != nil || got != want {
			t.Errorf("%s: %+v, %v", raw, got, err)
		}
	}
	for _, raw := range []string{"http://%zz", "http://proxy.example:65536", "http://proxy.example:-1", "http://:8080", "http:proxy.example:8080",
		"http://proxy.example:8080/#part", "http://proxy.example:8080//", "ftp://proxy.example:8080", "http://user@proxy.example:8080"} {
		if got, err := ParseUpstream(raw); got != (Upstream{}) || ReasonOf(err) != RefusalUpstreamInvalid {
			t.Errorf("%s: %+v, %v", raw, got, err)
		}
	}
}

func TestAuthorityIsOneHostAndPort(t *testing.T) {
	const alphabet = "-._0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
	for code := rune(1); code < 256; code++ {
		if code == ':' || code == '[' || code == ']' {
			continue
		}
		if want := strings.ContainsRune(alphabet, code); validAuthority("a"+string(code)+":443") != want {
			t.Errorf("%q: valid=%v", code, !want)
		}
	}
	for authority, valid := range map[string]bool{
		"a:1": true, "a:65535": true, "[::1]:443": true, "10.0.0.1:443": true, strings.Repeat("a", 296) + ":443": true,
		"a:0": false, "a:-1": false, "a:65536": false, "a:https": false, "a": false, ":443": false, "": false, "[fe80::1%eth0]:443": false,
		strings.Repeat("a", 297) + ":443": false,
	} {
		if validAuthority(authority) != valid {
			t.Errorf("%.20s: valid=%v", authority, !valid)
		}
	}
}

func TestTunnelNeedsAnAuthorityAndBothDeadlines(t *testing.T) {
	proxy := startScripted(t, accepted)
	for name, c := range map[string]struct {
		authority string
		timings   Timings
	}{
		"no authority":       {"", Timings{Dial: 1, Handshake: 1}},
		"no dial time":       {"a:443", Timings{Handshake: 1}},
		"no handshake time":  {"a:443", Timings{Dial: 1}},
		"negative dial":      {"a:443", Timings{Dial: -1, Handshake: 1}},
		"negative handshake": {"a:443", Timings{Dial: 1, Handshake: -1}},
	} {
		if tunnel, err := OpenTunnel(context.Background(), proxy.upstream, c.authority, fakeAuth{}, c.timings); tunnel != nil || ReasonOf(err) != RefusalInvalidArguments {
			t.Errorf("%s: %+v, %v", name, tunnel, err)
		}
	}
	for name, timings := range map[string]Timings{"shortest dial": {Dial: 1, Handshake: time.Minute}, "shortest handshake": {Dial: time.Minute, Handshake: 1}} {
		if tunnel, err := OpenTunnel(context.Background(), proxy.upstream, "a:443", fakeAuth{}, timings); tunnel != nil || ReasonOf(err) != RefusalUpstreamTimeout {
			t.Errorf("%s: %+v, %v", name, tunnel, err)
		}
	}
	cancelled, cancel := context.WithCancel(context.Background())
	cancel()
	if tunnel, err := OpenTunnel(cancelled, proxy.upstream, "a:443", fakeAuth{}, patient); tunnel != nil || !errors.Is(err, context.Canceled) || ReasonOf(err) != RefusalUpstreamUnreachable {
		t.Errorf("cancelled: %+v, %v", tunnel, err)
	}
}

func TestTunnelSendsExactRequestsForEachLeg(t *testing.T) {
	const open = "CONNECT a:443 HTTP/1.1\r\nHost: a:443\r\n"
	const end = "Proxy-Connection: Keep-Alive\r\n\r\n"
	for _, scheme := range []Scheme{SchemeNegotiate, SchemeNTLM} {
		proxy := startScripted(t, challenged(scheme.Header(), ""), challenged(scheme.Header()+" "+encode("one"), ""),
			challenged(scheme.Header()+" "+encode("two"), ""), "HTTP/1.1 299 Fine\r\n\r\nearly")
		auth := &countingAuth{}
		tunnel, err := OpenTunnel(context.Background(), proxy.upstream, "a:443", auth, patient)
		if err != nil || tunnel.Conn == nil || tunnel.Status != 299 || tunnel.Scheme != scheme {
			t.Fatalf("%s: %+v, %v", scheme, tunnel, err)
		}
		defer tunnel.Conn.Close()
		if head := <-proxy.heads; head != open+end {
			t.Errorf("first request %q", head)
		}
		for leg := 1; leg <= 3; leg++ {
			want := open + "Proxy-Authorization: " + scheme.Header() + " " + encode(fmt.Sprintf("leg%d", leg)) + "\r\n" + end
			if head := <-proxy.heads; head != want {
				t.Errorf("leg %d: %q", leg, head)
			}
		}
		if got := strings.Join(auth.received, ","); got != ",one,two" || auth.closed != 1 || proxy.accepted.Load() != 1 {
			t.Errorf("challenges %q, closed %d times, %d connections", got, auth.closed, proxy.accepted.Load())
		}
		early := make([]byte, 5)
		if _, err := io.ReadFull(tunnel.Reader, early); err != nil || string(early) != "early" {
			t.Errorf("bytes after the head: %q %v", early, err)
		}
	}
}

func TestTunnelRefusalsHangUp(t *testing.T) {
	refused := refuse(RefusalSignInUnavailable, nil)
	again := challenged("Negotiate "+encode("again"), "")
	for name, c := range map[string]struct {
		replies []string
		auth    *countingAuth
		reason  string
		legs    int
	}{
		"fourth challenge":         {[]string{signedOnce, again, again, again, accepted}, &countingAuth{}, RefusalSignInRejected, 3},
		"bare challenge":           {[]string{signedOnce, signedOnce, accepted}, &countingAuth{}, RefusalSignInRejected, 1},
		"closing challenge":        {[]string{signedOnce, challenged("Negotiate "+encode("again"), "Connection: close\r\n"), accepted}, &countingAuth{}, RefusalSignInRejected, 1},
		"unreadable challenge":     {[]string{challenged("Negotiate ???", ""), accepted}, &countingAuth{}, RefusalUpstreamProtocol, 0},
		"unreadable second":        {[]string{signedOnce, challenged("Negotiate ???", ""), accepted}, &countingAuth{}, RefusalUpstreamProtocol, 1},
		"no context":               {[]string{signedOnce, accepted}, &countingAuth{refused: refused}, RefusalSignInUnavailable, 0},
		"empty token":              {[]string{signedOnce, accepted}, &countingAuth{silent: true}, RefusalSignInUnavailable, 1},
		"not HTTP":                 {[]string{"SSH-2.0\r\n\r\n"}, &countingAuth{}, RefusalUpstreamProtocol, 0},
		"not HTTP after a sign-in": {[]string{signedOnce, "SSH-2.0\r\n\r\n"}, &countingAuth{}, RefusalUpstreamProtocol, 1},
	} {
		t.Run(name, func(t *testing.T) {
			proxy := startScripted(t, c.replies...)
			tunnel, err := OpenTunnel(context.Background(), proxy.upstream, "a:443", c.auth, patient)
			if tunnel != nil || ReasonOf(err) != c.reason || len(c.auth.received) != c.legs {
				t.Fatalf("%+v, %v after %d legs", tunnel, err, len(c.auth.received))
			}
			if want := min(c.legs, 1); c.auth.closed != want {
				t.Errorf("the context closed %d times, want %d", c.auth.closed, want)
			}
			waitFor(t, proxy.ended, "the end of the refused connection")
		})
	}
}

func TestFinalStatusesPassWithoutATunnel(t *testing.T) {
	for _, c := range []struct {
		status  int
		tunnels bool
	}{{200, true}, {299, true}, {300, false}, {403, false}, {502, false}} {
		for _, signed := range []bool{false, true} {
			answer := fmt.Sprintf("HTTP/1.1 %d Status\r\n\r\n", c.status)
			replies, scheme := []string{answer}, Scheme("")
			if signed {
				replies, scheme = []string{signedOnce, answer}, SchemeNegotiate
			}
			proxy := startScripted(t, replies...)
			tunnel, err := OpenTunnel(context.Background(), proxy.upstream, "a:443", &countingAuth{}, patient)
			if err != nil || tunnel.Status != c.status || tunnel.Scheme != scheme || (tunnel.Conn != nil) != c.tunnels || (tunnel.Reader != nil) != c.tunnels {
				t.Fatalf("%d signed=%v: %+v, %v", c.status, signed, tunnel, err)
			}
			if c.tunnels {
				tunnel.Conn.Close()
			}
			waitFor(t, proxy.ended, "the end of the connection")
		}
	}
}

func TestOpenTunnelForgetsItsHandshakeDeadline(t *testing.T) {
	for _, replies := range [][]string{{accepted}, {signedOnce, accepted}, {challenged("Negotiate", "Connection: close\r\n"), accepted}} {
		proxy := startScripted(t, replies...)
		if len(replies) == 2 && strings.Contains(replies[0], "close") {
			proxy = closingProxy(t)
		}
		tunnel, err := OpenTunnel(context.Background(), proxy.upstream, "a:443", &countingAuth{}, Timings{Dial: time.Second, Handshake: time.Second})
		if err != nil {
			t.Fatal(err)
		}
		time.Sleep(1200 * time.Millisecond)
		io.WriteString(tunnel.Conn, "late")
		echo := make([]byte, 4)
		if _, err := io.ReadFull(tunnel.Reader, echo); err != nil || string(echo) != "late" {
			t.Errorf("after the handshake time: %q %v", echo, err)
		}
		tunnel.Conn.Close()
	}
}

// closingProxy closes its first connection after a 407 and accepts the second;
// when it is asked to stay silent there, it never answers.
func closingProxy(t *testing.T, silent ...bool) *scriptedProxy {
	t.Helper()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	proxy := &scriptedProxy{}
	proxy.upstream, _ = ParseUpstream("http://" + listener.Addr().String())
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				return
			}
			go func(first bool) {
				defer conn.Close()
				reader := bufio.NewReader(conn)
				if _, err := http.ReadRequest(reader); err != nil {
					return
				}
				if first {
					io.WriteString(conn, challenged("Negotiate", "Connection: close\r\n"))
					return
				}
				if len(silent) == 0 {
					io.WriteString(conn, accepted)
				}
				io.Copy(conn, reader)
			}(proxy.accepted.Add(1) == 1)
		}
	}()
	return proxy
}

func TestSecondConnectionKeepsTheHandshakeDeadline(t *testing.T) {
	proxy := closingProxy(t, true)
	started := time.Now()
	tunnel, err := OpenTunnel(context.Background(), proxy.upstream, "a:443", &countingAuth{}, Timings{Dial: time.Second, Handshake: time.Second})
	if tunnel != nil || ReasonOf(err) != RefusalUpstreamTimeout || time.Since(started) > 15*time.Second {
		t.Fatalf("%+v, %v after %s", tunnel, err, time.Since(started))
	}
}

func TestUpstreamAnswersAreBounded(t *testing.T) {
	head := func(size int) string {
		const start = "HTTP/1.1 403 Forbidden\r\nX: "
		return start + strings.Repeat("a", size-len(start)-4) + "\r\n\r\n"
	}
	page := func(size int) string {
		return fmt.Sprintf("HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Negotiate\r\nContent-Length: %d\r\n\r\n%s", size, strings.Repeat("b", size))
	}
	for name, c := range map[string]struct {
		replies []string
		reason  string
	}{
		"largest head":        {[]string{head(MaxHeaderBytes)}, ""},
		"head too large":      {[]string{head(MaxHeaderBytes + 1)}, RefusalUpstreamProtocol},
		"largest page":        {[]string{page(MaxBodyBytes), accepted}, ""},
		"page too large":      {[]string{page(MaxBodyBytes + 1), accepted}, RefusalUpstreamProtocol},
		"largest page, twice": {[]string{page(MaxBodyBytes), head(MaxHeaderBytes)}, ""},
	} {
		proxy := startScripted(t, c.replies...)
		tunnel, err := OpenTunnel(context.Background(), proxy.upstream, "a:443", &countingAuth{}, patient)
		if (tunnel != nil) != (c.reason == "") || err != nil && ReasonOf(err) != c.reason {
			t.Errorf("%s: %+v, %v", name, tunnel, err)
		}
		if tunnel != nil && tunnel.Conn != nil {
			tunnel.Conn.Close()
		}
	}
	proxy := startScripted(t, strings.Replace(page(100), "b", "", 50))
	short := Timings{Dial: 20 * time.Second, Handshake: 700 * time.Millisecond}
	if _, err := OpenTunnel(context.Background(), proxy.upstream, "a:443", &countingAuth{}, short); ReasonOf(err) != RefusalUpstreamTimeout {
		t.Errorf("a page that never ends: %v", err)
	}
}

func TestBoundedReaderStopsAtItsBudget(t *testing.T) {
	reader := &boundedReader{source: strings.NewReader("abcdef"), remaining: 4}
	buffer := make([]byte, 3)
	for _, want := range []string{"abc", "d"} {
		if n, err := reader.Read(buffer); err != nil || string(buffer[:n]) != want {
			t.Fatalf("read %q, %v; want %q", buffer[:n], err, want)
		}
	}
	for _, remaining := range []int{0, -1} {
		reader.remaining = remaining
		if n, err := reader.Read(buffer); n != 0 || ReasonOf(err) != RefusalUpstreamProtocol || err == nil {
			t.Fatalf("past the budget: %d, %v", n, err)
		}
	}
}

func TestFailuresKeepTheirReasonAndCause(t *testing.T) {
	cause := errors.New("private detail")
	refusal := refuse(RefusalSignInRejected, cause)
	if refusal.Error() != "proxy relay refused: sign_in_rejected" || !errors.Is(refusal, cause) {
		t.Errorf("refusal %q", refusal)
	}
	for err, reason := range map[error]string{
		cause: RefusalUpstreamProtocol, refusal: RefusalSignInRejected,
		context.DeadlineExceeded: RefusalUpstreamTimeout, context.Canceled: RefusalUpstreamProtocol,
	} {
		if classified := classifyIO(fmt.Errorf("while reading: %w", err)); ReasonOf(classified) != reason || !errors.Is(classified, err) {
			t.Errorf("%v became %v", err, classified)
		}
	}
	if ReasonOf(cause) != RefusalUpstreamProtocol {
		t.Errorf("a foreign error was named %s", ReasonOf(cause))
	}
	for timings, valid := range map[Timings]bool{
		{1, 1, 1}: true, {0, 1, 1}: false, {1, 0, 1}: false, {1, 1, 0}: false, {-1, 1, 1}: false, {1, -1, 1}: false, {1, 1, -1}: false,
	} {
		if timings.Valid() != valid {
			t.Errorf("%+v: valid=%v", timings, !valid)
		}
	}
}

func TestProbeHangsUpAndNamesTheSignIn(t *testing.T) {
	for name, c := range map[string]struct {
		replies []string
		want    ProbeResult
	}{
		"open":                    {[]string{accepted}, ProbeResult{Status: ProbeNotNeeded}},
		"signed in":               {[]string{signedOnce, accepted}, ProbeResult{Status: ProbeRequired, Scheme: "negotiate"}},
		"signed in, then refused": {[]string{signedOnce, forbidden}, ProbeResult{Status: ProbeRequired, Scheme: "negotiate"}},
	} {
		proxy := startScripted(t, c.replies...)
		if got := Probe(context.Background(), proxy.upstream, "a:443", &countingAuth{}, Timings{Dial: patient.Dial, Handshake: patient.Handshake}); got != c.want {
			t.Errorf("%s: %+v", name, got)
		}
		waitFor(t, proxy.ended, name+": the end of the probe's connection")
	}
}

func TestChallengesAreReadFromEveryLine(t *testing.T) {
	largest := base64.StdEncoding.EncodeToString(bytes.Repeat([]byte("c"), MaxChallengeBytes))
	for name, c := range map[string]struct {
		lines []string
		found []challenge
		other bool
	}{
		"none":            {nil, nil, false},
		"empty parts":     {[]string{" , ,Negotiate, "}, []challenge{{scheme: SchemeNegotiate}}, false},
		"any case":        {[]string{"nEgOtIaTe", "ntlm"}, []challenge{{scheme: SchemeNegotiate}, {scheme: SchemeNTLM}}, false},
		"two lines":       {[]string{"NTLM " + encode("b"), "Negotiate " + encode("a")}, []challenge{{SchemeNTLM, []byte("b")}, {SchemeNegotiate, []byte("a")}}, false},
		"only parameters": {[]string{`realm="corp", nonce=x`}, nil, false},
		"another scheme":  {[]string{"Basic"}, nil, true},
		"largest":         {[]string{"NTLM " + largest}, []challenge{{SchemeNTLM, bytes.Repeat([]byte("c"), MaxChallengeBytes)}}, false},
	} {
		found, other, err := parseChallenges(http.Header{"Proxy-Authenticate": c.lines})
		if err != nil || other != c.other || fmt.Sprint(found) != fmt.Sprint(c.found) {
			t.Errorf("%s: %d found, other=%v, %v", name, len(found), other, err)
		}
	}
	for _, line := range []string{"Basic, NTLM ???", "Basic, NTLM " + base64.StdEncoding.EncodeToString(make([]byte, MaxChallengeBytes+1))} {
		if found, other, err := parseChallenges(http.Header{"Proxy-Authenticate": {line}}); found != nil || !other || ReasonOf(err) != RefusalUpstreamProtocol {
			t.Errorf("%.20s: %d found, other=%v, %v", line, len(found), other, err)
		}
	}
}

func TestSchemePreference(t *testing.T) {
	negotiate, ntlm := challenge{scheme: SchemeNegotiate, token: []byte("n")}, challenge{scheme: SchemeNTLM, token: []byte("t")}
	for _, c := range []struct {
		found  []challenge
		auth   Authenticator
		scheme Scheme
		reason string
	}{
		{[]challenge{ntlm, negotiate}, fakeAuth{ntlm: true}, SchemeNegotiate, ""},
		{[]challenge{ntlm}, fakeAuth{ntlm: true}, SchemeNTLM, ""},
		{[]challenge{ntlm}, fakeAuth{}, "", RefusalNTLMRequiresWindows},
		{nil, fakeAuth{ntlm: true}, "", RefusalUpstreamSchemeUnsupported},
	} {
		if scheme, err := pick(c.found, c.auth); scheme != c.scheme || (err == nil) != (c.reason == "") || err != nil && ReasonOf(err) != c.reason {
			t.Errorf("%v: %q, %v", c.found, scheme, err)
		}
	}
	if string(tokenFor([]challenge{ntlm, negotiate}, SchemeNegotiate)) != "n" || tokenFor([]challenge{ntlm}, SchemeNegotiate) != nil {
		t.Error("a token was read from another scheme")
	}
	if SchemeNTLM.Header() != "NTLM" || SchemeNegotiate.Header() != "Negotiate" {
		t.Error("a scheme lost its header name")
	}
}
