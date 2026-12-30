package proxyrelay

import (
	"bufio"
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"
	"testing"
	"time"
)

func TestMalformedTokenIsRefusedWhateverItStartsWith(t *testing.T) {
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	if !server.authorized(&http.Request{Header: http.Header{"Proxy-Authorization": {basic(server.Token)}}}) {
		t.Fatal("the run token was refused")
	}
	if server.authorized(&http.Request{Header: http.Header{"Proxy-Authorization": {basic(server.Token) + "?"}}}) {
		t.Error("a token with a malformed end was admitted")
	}
}

func TestSecondListenNamesItsCause(t *testing.T) {
	server, _ := relayTo(t, startScripted(t).upstream, patient)
	served(t, server)
	if err := server.Listen(); ReasonOf(err) != RefusalInvalidArguments || errors.Unwrap(err) == nil || errors.Unwrap(err).Error() != "relay already listening" {
		t.Errorf("%v: %v", err, errors.Unwrap(err))
	}
}

// Client and proxy each have the whole handshake time: a slow client head
// takes nothing from the answer that follows it.
func TestSlowClientStillLearnsTheTimeout(t *testing.T) {
	proxy := startFakeProxy(t, "silent")
	server, _ := relayTo(t, proxy.upstream(t), Timings{Dial: 5 * time.Second, Handshake: 1500 * time.Millisecond, Idle: time.Minute})
	served(t, server)
	conn, err := net.Dial("tcp", server.listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(20 * time.Second))
	time.Sleep(700 * time.Millisecond)
	io.WriteString(conn, connect(basic(server.Token)))
	response, err := http.ReadResponse(bufio.NewReader(conn), &http.Request{Method: http.MethodConnect})
	if err != nil || response.StatusCode != http.StatusGatewayTimeout {
		t.Fatalf("%+v, %v", response, err)
	}
}

// rawProxy hands its first connection, past the request head, to a script.
func rawProxy(t *testing.T, script func(conn *net.TCPConn, reader *bufio.Reader)) Upstream {
	t.Helper()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { listener.Close() })
	go func() {
		conn, err := listener.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		reader := bufio.NewReader(conn)
		if _, err := http.ReadRequest(reader); err == nil {
			script(conn.(*net.TCPConn), reader)
		}
	}()
	upstream, err := ParseUpstream("http://" + listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	return upstream
}

func TestLostClientEndsAnEndlessDownload(t *testing.T) {
	ended := make(chan error, 1)
	upstream := rawProxy(t, func(conn *net.TCPConn, _ *bufio.Reader) {
		io.WriteString(conn, accepted)
		conn.SetWriteDeadline(time.Now().Add(20 * time.Second))
		for {
			if _, err := conn.Write(make([]byte, 65536)); err != nil {
				ended <- err
				return
			}
		}
	})
	server, _ := relayTo(t, upstream, Timings{Dial: 5 * time.Second, Handshake: 5 * time.Second, Idle: time.Minute})
	served(t, server)
	_, conn, _ := ask(t, server, connect(basic(server.Token)))
	conn.Close()
	if err := <-ended; isTimeout(err) {
		t.Error("the relay kept reading for a client that left")
	}
}

func TestEndOfTheUpstreamReachesTheClient(t *testing.T) {
	hold := make(chan struct{})
	defer close(hold)
	upstream := rawProxy(t, func(conn *net.TCPConn, _ *bufio.Reader) {
		io.WriteString(conn, accepted+"last")
		conn.CloseWrite()
		<-hold
	})
	server, _ := relayTo(t, upstream, Timings{Dial: 5 * time.Second, Handshake: 5 * time.Second, Idle: time.Minute})
	served(t, server)
	_, _, reader := ask(t, server, connect(basic(server.Token)))
	if rest, err := io.ReadAll(reader); string(rest) != "last" || err != nil {
		t.Errorf("%q, %v", rest, err)
	}
}

func TestPageBodiesAreReadAfterTheirHead(t *testing.T) {
	const page = "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Negotiate\r\nContent-Length: 65536\r\n\r\n"
	upstream := rawProxy(t, func(conn *net.TCPConn, reader *bufio.Reader) {
		io.WriteString(conn, page)
		time.Sleep(300 * time.Millisecond)
		io.WriteString(conn, strings.Repeat("b", MaxBodyBytes))
		if _, err := http.ReadRequest(reader); err == nil {
			io.WriteString(conn, accepted)
		}
		io.Copy(io.Discard, reader)
	})
	tunnel, err := OpenTunnel(context.Background(), upstream, "a:443", &countingAuth{}, patient)
	if err != nil {
		t.Fatalf("the largest page was refused: %v", err)
	}
	tunnel.Conn.Close()
	auth := &countingAuth{}
	cut := rawProxy(t, func(conn *net.TCPConn, _ *bufio.Reader) { io.WriteString(conn, page+"b") })
	if tunnel, err := OpenTunnel(context.Background(), cut, "a:443", auth, patient); tunnel != nil || err == nil || ReasonOf(err) != RefusalUpstreamProtocol || len(auth.received) != 0 {
		t.Errorf("a page cut short: %+v, %v after %d legs", tunnel, err, len(auth.received))
	}
}

// deafConn answers a request it never accepted.
type deafConn struct {
	net.Conn
	answer *strings.Reader
}

func (deafConn) Write([]byte) (int, error)    { return 0, io.ErrClosedPipe }
func (c deafConn) Read(p []byte) (int, error) { return c.answer.Read(p) }

func TestAnswerToAnUnsentRequestIsRefused(t *testing.T) {
	conn := deafConn{answer: strings.NewReader(accepted)}
	limiter := &boundedReader{source: conn}
	current := &connection{conn: conn, limiter: limiter, reader: bufio.NewReader(limiter)}
	if response, err := current.exchange("a:443", "", nil); response != nil || !errors.Is(err, io.ErrClosedPipe) || ReasonOf(err) != RefusalUpstreamProtocol {
		t.Errorf("%+v, %v", response, err)
	}
}

// failingAuth cannot make its first token.
type failingAuth struct{ countingAuth }

func (a *failingAuth) NewContext(Scheme, string) (SecurityContext, error) { return a, nil }
func (*failingAuth) Step([]byte) ([]byte, error) {
	return nil, refuse(RefusalSignInRejected, nil)
}

func TestTunnelReportsEachFailure(t *testing.T) {
	for name, c := range map[string]struct {
		replies []string
		auth    Authenticator
		reason  string
	}{
		"unreadable challenge": {[]string{challenged("Negotiate ???", "")}, &countingAuth{}, RefusalUpstreamProtocol},
		"unreadable second":    {[]string{signedOnce, challenged("Negotiate ???", "")}, &countingAuth{}, RefusalUpstreamProtocol},
		"failed step":          {[]string{signedOnce}, &failingAuth{}, RefusalSignInRejected},
	} {
		if tunnel, err := OpenTunnel(context.Background(), startScripted(t, c.replies...).upstream, "a:443", c.auth, patient); tunnel != nil || err == nil || ReasonOf(err) != c.reason {
			t.Errorf("%s: %+v, %v", name, tunnel, err)
		}
	}
	if validAuthority("[a:b]:443") {
		t.Error("a name with a colon is a host")
	}
}

func TestFirstConnectionIsClosedBeforeTheSecond(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	first := make(chan error, 1)
	go func() {
		one, err := listener.Accept()
		if err != nil {
			return
		}
		defer one.Close()
		reader := bufio.NewReader(one)
		http.ReadRequest(reader)
		io.WriteString(one, challenged("Negotiate", "Connection: close\r\n"))
		two, err := listener.Accept()
		if err != nil {
			return
		}
		defer two.Close()
		// The proxy announced the end and waits for the relay to hang up.
		one.SetReadDeadline(time.Now().Add(10 * time.Second))
		_, err = io.ReadAll(reader)
		first <- err
		http.ReadRequest(bufio.NewReader(two))
		io.WriteString(two, accepted)
	}()
	upstream, _ := ParseUpstream("http://" + listener.Addr().String())
	tunnel, err := OpenTunnel(context.Background(), upstream, "a:443", &countingAuth{}, patient)
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.Conn.Close()
	if err := <-first; err != nil {
		t.Errorf("the first connection stayed open: %v", err)
	}
}
