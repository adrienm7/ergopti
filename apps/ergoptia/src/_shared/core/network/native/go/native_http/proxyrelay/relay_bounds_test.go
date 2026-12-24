package proxyrelay

import (
	"bufio"
	"context"
	"io"
	"net"
	"net/http"
	"regexp"
	"strings"
	"testing"
	"time"
)

func relayTo(t *testing.T, upstream Upstream, timings Timings) (*Server, *recorder) {
	t.Helper()
	token, err := NewToken()
	if err != nil {
		t.Fatal(err)
	}
	events := &recorder{}
	return &Server{Upstream: upstream, Auth: &countingAuth{}, Token: token, Timings: timings, Log: events.log}, events
}

// served starts a relay whose Serve result is returned by a channel.
func served(t *testing.T, server *Server) <-chan error {
	t.Helper()
	if err := server.Listen(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(server.Close)
	ended := make(chan error, 1)
	go func() { ended <- server.Serve() }()
	return ended
}

// ask sends one raw request and returns the answer and its connection.
func ask(t *testing.T, server *Server, request string) (*http.Response, net.Conn, *bufio.Reader) {
	t.Helper()
	conn, err := net.Dial("tcp", server.listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { conn.Close() })
	conn.SetDeadline(time.Now().Add(20 * time.Second))
	io.WriteString(conn, request)
	reader := bufio.NewReader(conn)
	response, err := http.ReadResponse(reader, &http.Request{Method: http.MethodConnect})
	if err != nil {
		t.Fatalf("%.40q got no answer: %v", request, err)
	}
	return response, conn, reader
}

func connect(authorization string) string {
	return "CONNECT a:443 HTTP/1.1\r\nHost: a:443\r\nProxy-Authorization: " + authorization + "\r\n\r\n"
}

func TestTokensAreWholeAndNeverRepeat(t *testing.T) {
	seen := map[string]bool{}
	for range 50 {
		token, err := NewToken()
		if err != nil || seen[token] || !regexp.MustCompile(`^[0-9a-f]{64}$`).MatchString(token) {
			t.Fatalf("token %q, %v", token, err)
		}
		seen[token] = true
	}
}

func TestListenBindsOnlyAWholeConfigurationToTheLoopback(t *testing.T) {
	proxy := startScripted(t, accepted)
	for name, change := range map[string]func(*Server){
		"no log":       func(s *Server) { s.Log = nil },
		"no auth":      func(s *Server) { s.Auth = nil },
		"long token":   func(s *Server) { s.Token += "0" },
		"no deadline":  func(s *Server) { s.Timings.Dial = 0 },
		"no upstream":  func(s *Server) { s.Upstream = Upstream{} },
		"empty token":  func(s *Server) { s.Token = "" },
		"half a token": func(s *Server) { s.Token = s.Token[:TokenBytes] },
	} {
		server, _ := relayTo(t, proxy.upstream, patient)
		change(server)
		if err := server.Listen(); err == nil || ReasonOf(err) != RefusalInvalidArguments || server.listener != nil {
			t.Errorf("%s: %v", name, err)
		}
		server.Close()
	}
	server, _ := relayTo(t, proxy.upstream, patient)
	served(t, server)
	if want := "http://ergopti:" + server.Token + "@" + server.listener.Addr().String(); server.ProxyURL() != want || !strings.HasPrefix(server.listener.Addr().String(), "127.0.0.1:") {
		t.Errorf("proxy URL %q, want %q", server.ProxyURL(), want)
	}
}

func TestClientsProveTheRunToken(t *testing.T) {
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	for authorization, admitted := range map[string]bool{
		basic(server.Token): true,
		"":                  false, "Basic ": false, "Basic": false, "Basic ???": false, "Basic " + encode("x"): false,
		"Bearer" + strings.TrimPrefix(basic(server.Token), "Basic"):  false,
		"basic " + strings.TrimPrefix(basic(server.Token), "Basic "): false,
		basic(strings.Repeat("0", 64)):                               false, basic(server.Token + "0"): false,
		"Basic " + encode("other:"+server.Token): false,
	} {
		request := &http.Request{Header: http.Header{"Proxy-Authorization": {authorization}}}
		if server.authorized(request) != admitted {
			t.Errorf("%.12q: admitted=%v", authorization, !admitted)
		}
	}
}

func TestRelayAnswersEachRefusalOnce(t *testing.T) {
	for name, c := range map[string]struct {
		replies       []string
		request       func(token string) string
		status        int
		header, value string
		event         string
	}{
		"not HTTP": {nil, func(string) string { return "hello\r\n\r\n" }, 400, "", "", ""},
		"no token": {nil, func(string) string { return connect("Basic " + encode("x")) }, 407, "Proxy-Authenticate", `Basic realm="ergopti-relay"`, "relay_client_refused"},
		"another method": {nil, func(token string) string {
			return strings.Replace(connect(basic(token)), "CONNECT a:443", "GET http://a/", 1)
		}, 405, "", "", "relay_method_refused"},
		"proxy's own status": {[]string{forbidden}, func(token string) string { return connect(basic(token)) }, 403, "", "", "relay_tunnel_status 403"},
		"proxy's protocol":   {[]string{"SSH-2.0\r\n\r\n"}, func(token string) string { return connect(basic(token)) }, 502, "X-Ergopti-Relay-Refusal", RefusalUpstreamProtocol, "relay_tunnel_refused upstream_protocol"},
	} {
		t.Run(name, func(t *testing.T) {
			server, events := relayTo(t, startScripted(t, c.replies...).upstream, patient)
			served(t, server)
			response, _, reader := ask(t, server, c.request(server.Token))
			if response.StatusCode != c.status || response.Status != http.StatusText(c.status) && !strings.HasSuffix(response.Status, " "+http.StatusText(c.status)) || !response.Close || response.ContentLength != 0 {
				t.Errorf("answer %+v", response)
			}
			if c.header != "" && response.Header.Get(c.header) != c.value {
				t.Errorf("header %q", response.Header.Get(c.header))
			}
			if rest, err := io.ReadAll(reader); len(rest) != 0 || err != nil {
				t.Errorf("after the answer: %q, %v", rest, err)
			}
			if events.all() != c.event {
				t.Errorf("events %q, want %q", events.all(), c.event)
			}
		})
	}
}

func TestClientHeadsAreBounded(t *testing.T) {
	for extra, status := range map[int]int{0: 403, 1: 400} {
		server, _ := relayTo(t, startScripted(t, forbidden).upstream, patient)
		served(t, server)
		request := connect(basic(server.Token) + "\r\nX: ")
		request = strings.Replace(request, "X: ", "X: "+strings.Repeat("a", MaxHeaderBytes+extra-len(request)), 1)
		if response, _, _ := ask(t, server, request); response.StatusCode != status {
			t.Errorf("a head %d bytes past the bound: %d", extra, response.StatusCode)
		}
	}
}

func TestSilentClientLosesItsConnection(t *testing.T) {
	server, _ := relayTo(t, startScripted(t).upstream, Timings{Dial: time.Second, Handshake: 500 * time.Millisecond, Idle: time.Minute})
	served(t, server)
	conn, err := net.Dial("tcp", server.listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(20 * time.Second))
	if _, err := io.ReadAll(conn); err != nil {
		t.Fatalf("a silent client was kept: %v", err)
	}
}

func TestTunnelCarriesEverythingBothWaysPastTheHeadBudget(t *testing.T) {
	server, events := relayTo(t, startScripted(t, accepted+"early").upstream, Timings{Dial: 5 * time.Second, Handshake: 1500 * time.Millisecond, Idle: 20 * time.Second})
	served(t, server)
	content := strings.Repeat("0123456789abcdef", 16384)
	response, conn, reader := ask(t, server, connect(basic(server.Token))+"first")
	if response.StatusCode != 200 || response.Status != "200 Connection established" {
		t.Fatalf("answer %+v", response)
	}
	time.Sleep(1700 * time.Millisecond)
	go func() {
		io.WriteString(conn, content)
		conn.(*net.TCPConn).CloseWrite()
	}()
	received, err := io.ReadAll(reader)
	if err != nil || string(received) != "earlyfirst"+content {
		t.Fatalf("%d bytes back of %d, %v", len(received), len(content)+10, err)
	}
	if events.all() != "" {
		t.Errorf("a plain tunnel logged %q", events.all())
	}
}

func TestIdleTunnelEndsOnBothSides(t *testing.T) {
	proxy := startScripted(t, accepted)
	server, _ := relayTo(t, proxy.upstream, Timings{Dial: 5 * time.Second, Handshake: 5 * time.Second, Idle: 700 * time.Millisecond})
	served(t, server)
	_, _, reader := ask(t, server, connect(basic(server.Token)))
	started := time.Now()
	if _, err := io.ReadAll(reader); err != nil {
		t.Fatalf("an idle tunnel stayed: %v", err)
	}
	if elapsed := time.Since(started); elapsed < 500*time.Millisecond {
		t.Errorf("closed after %s", elapsed)
	}
	waitFor(t, proxy.ended, "the end of the upstream side")
}

// peerConn is a connection whose peer has a chosen address.
type peerConn struct {
	net.Conn
	peer net.Addr
}

func (c peerConn) RemoteAddr() net.Addr { return c.peer }

func TestForeignPeerIsClosedWithoutAnAnswer(t *testing.T) {
	server, events := relayTo(t, startScripted(t).upstream, patient)
	client, relayed := net.Pipe()
	go server.handle(peerConn{relayed, &net.TCPAddr{IP: net.ParseIP("10.0.0.5"), Port: 1}})
	client.SetDeadline(time.Now().Add(20 * time.Second))
	if answer, err := io.ReadAll(client); len(answer) != 0 || err != nil || events.all() != "relay_peer_refused" {
		t.Fatalf("%q, %v; events %q", answer, err, events.all())
	}
}

func TestClosingTheWriteSideOfAnyConnection(t *testing.T) {
	client, other := net.Pipe()
	closeWrite(other)
	client.SetDeadline(time.Now().Add(20 * time.Second))
	if _, err := io.ReadAll(client); err != nil {
		t.Errorf("a connection without a write side stayed open: %v", err)
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	near, err := (&net.Dialer{}).DialContext(context.Background(), "tcp", listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer near.Close()
	far, err := listener.Accept()
	if err != nil {
		t.Fatal(err)
	}
	closeWrite(near)
	far.SetDeadline(time.Now().Add(20 * time.Second))
	near.SetDeadline(time.Now().Add(20 * time.Second))
	if _, err := io.ReadAll(far); err != nil {
		t.Errorf("the write side stayed open: %v", err)
	}
	io.WriteString(far, "still read")
	far.Close()
	if rest, err := io.ReadAll(near); string(rest) != "still read" || err != nil {
		t.Errorf("the read side closed too: %q, %v", rest, err)
	}
}

func TestServeOutlivesATimeoutAndNamesAFailure(t *testing.T) {
	server, _ := relayTo(t, startScripted(t, accepted).upstream, patient)
	if err := server.Listen(); err != nil {
		t.Fatal(err)
	}
	listener := server.listener.(*net.TCPListener)
	listener.SetDeadline(time.Now().Add(-time.Second))
	ended := make(chan error, 1)
	go func() { ended <- server.Serve() }()
	time.Sleep(50 * time.Millisecond)
	listener.SetDeadline(time.Time{})
	if response, _, _ := ask(t, server, connect(basic(server.Token))); response.StatusCode != 200 {
		t.Errorf("after an accept timeout: %d", response.StatusCode)
	}
	listener.Close()
	if err := <-ended; err == nil || ReasonOf(err) != RefusalRelayListenFailed {
		t.Errorf("a lost listener ended Serve with %v", err)
	}
	closed, _ := relayTo(t, startScripted(t).upstream, patient)
	result := served(t, closed)
	closed.Close()
	if err := <-result; err != nil {
		t.Errorf("Close ended Serve with %v", err)
	}
}
