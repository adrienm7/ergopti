package proxyrelay

import (
	"bufio"
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"io"
	"math"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// Logger receives fixed event names and closed reasons only.
type Logger func(event string, reason string)

// Server is the loopback relay. Every field is required.
type Server struct {
	Upstream Upstream
	Auth     Authenticator
	Token    string
	Timings  Timings
	Log      Logger

	listener net.Listener
	mu       sync.Mutex
	closed   bool
}

// NewToken draws the per-run client token. The system's random source never
// reports a failure: it ends the program rather than give a weak token.
func NewToken() string {
	raw := make([]byte, TokenBytes)
	rand.Read(raw)
	return hex.EncodeToString(raw)
}

// Listen binds 127.0.0.1 on a random port; the relay never binds another
// address.
func (s *Server) Listen() error {
	if s.Auth == nil || s.Log == nil || len(s.Token) != TokenBytes*2 || !s.Timings.Valid() || s.Upstream.address == "" {
		return refuse(RefusalInvalidArguments, nil)
	}
	if s.listener != nil {
		return refuse(RefusalInvalidArguments, errors.New("relay already listening"))
	}
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return refuse(RefusalRelayListenFailed, err)
	}
	s.listener = listener
	return nil
}

// ProxyURL is the value the child reads as its proxy. It carries the token;
// callers export it to the child environment only and never log it.
func (s *Server) ProxyURL() string {
	port := s.listener.Addr().(*net.TCPAddr).Port
	return "http://" + RelayUser + ":" + s.Token + "@127.0.0.1:" + strconv.Itoa(port)
}

// Serve accepts clients until Close.
func (s *Server) Serve() error {
	for {
		conn, err := s.listener.Accept()
		if err != nil {
			s.mu.Lock()
			closed := s.closed
			s.mu.Unlock()
			if closed {
				return nil
			}
			var netErr net.Error
			if errors.As(err, &netErr) && netErr.Timeout() {
				continue
			}
			return refuse(RefusalRelayListenFailed, err)
		}
		go s.handle(conn)
	}
}

// Close stops accepting; open tunnels end on their own close or idle deadline.
func (s *Server) Close() {
	s.mu.Lock()
	s.closed = true
	s.mu.Unlock()
	if s.listener != nil {
		s.listener.Close()
	}
}

// loopbackPeer admits only a loopback client address.
func loopbackPeer(address net.Addr) bool {
	tcp, ok := address.(*net.TCPAddr)
	return ok && tcp.IP.IsLoopback()
}

func writeStatus(conn net.Conn, status int, extra string) {
	io.WriteString(conn, "HTTP/1.1 "+strconv.Itoa(status)+" "+http.StatusText(status)+"\r\n"+extra+
		"Content-Length: 0\r\nConnection: close\r\n\r\n")
}

// authorized checks the client's Basic credentials against the run token in
// constant time.
func (s *Server) authorized(request *http.Request) bool {
	encoded, basic := strings.CutPrefix(request.Header.Get("Proxy-Authorization"), "Basic ")
	decoded, err := base64.StdEncoding.DecodeString(encoded)
	if !basic || err != nil {
		return false
	}
	expected := []byte(RelayUser + ":" + s.Token)
	return subtle.ConstantTimeCompare(decoded, expected) == 1
}

// handle serves one client. Each refusal is logged before it is answered, so
// whoever reads the answer finds its event already there.
func (s *Server) handle(conn net.Conn) {
	defer conn.Close()
	if !loopbackPeer(conn.RemoteAddr()) {
		s.Log("relay_peer_refused", "")
		return
	}
	conn.SetDeadline(time.Now().Add(s.Timings.Handshake))
	limiter := &boundedReader{source: conn, remaining: MaxHeaderBytes}
	reader := bufio.NewReaderSize(limiter, 4096)
	request, err := http.ReadRequest(reader)
	if err != nil {
		writeStatus(conn, http.StatusBadRequest, "")
		return
	}
	if !s.authorized(request) {
		s.Log("relay_client_refused", "")
		writeStatus(conn, http.StatusProxyAuthRequired, "Proxy-Authenticate: Basic realm=\"ergopti-relay\"\r\n")
		return
	}
	if request.Method != http.MethodConnect {
		s.Log("relay_method_refused", "")
		writeStatus(conn, http.StatusMethodNotAllowed, "")
		return
	}
	tunnel, err := OpenTunnel(context.Background(), s.Upstream, request.Host, s.Auth, s.Timings)
	// The upstream may have used up the first deadline; the answer needs its own.
	conn.SetDeadline(time.Now().Add(s.Timings.Handshake))
	if err != nil {
		reason := ReasonOf(err)
		status := http.StatusBadGateway
		if reason == RefusalUpstreamTimeout {
			status = http.StatusGatewayTimeout
		}
		// The reason is a closed enum value: it names the refusal to the
		// client and carries no secret.
		s.Log("relay_tunnel_refused", reason)
		writeStatus(conn, status, "X-Ergopti-Relay-Refusal: "+reason+"\r\n")
		return
	}
	if tunnel.Conn == nil {
		s.Log("relay_tunnel_status", strconv.Itoa(tunnel.Status))
		writeStatus(conn, tunnel.Status, "")
		return
	}
	defer tunnel.Conn.Close()
	// A client that already left ends both copies below, which set their own deadlines.
	io.WriteString(conn, "HTTP/1.1 200 Connection established\r\n\r\n")
	limiter.remaining = math.MaxInt
	splice(conn, reader, tunnel.Conn, tunnel.Reader, s.Timings.Idle)
}

// idleClock is one tunnel's idle deadline: a byte in either direction renews it.
type idleClock struct {
	started time.Time
	idle    time.Duration
	// last is the time of the newest byte, counted from started.
	last atomic.Int64
}

func (c *idleClock) touch() { c.last.Store(int64(time.Since(c.started))) }

func (c *idleClock) deadline() time.Time {
	return c.started.Add(time.Duration(c.last.Load()) + c.idle)
}

// copyIdle copies one direction until it ends or the whole tunnel is idle: a
// direction with nothing to say stays open while the other one moves bytes.
func copyIdle(destination net.Conn, source io.Reader, sourceConn net.Conn, clock *idleClock) {
	buffer := make([]byte, 32*1024)
	for {
		deadline := clock.deadline()
		sourceConn.SetReadDeadline(deadline)
		n, err := source.Read(buffer)
		if n > 0 {
			clock.touch()
			destination.SetWriteDeadline(clock.deadline())
			if _, writeErr := destination.Write(buffer[:n]); writeErr != nil {
				return
			}
		}
		if err != nil && !(isTimeout(err) && clock.deadline().After(deadline)) {
			return
		}
	}
}

func splice(client net.Conn, clientReader io.Reader, upstream net.Conn, upstreamReader io.Reader, idle time.Duration) {
	clock := &idleClock{started: time.Now(), idle: idle}
	done := make(chan struct{}, 2)
	go func() {
		copyIdle(upstream, clientReader, client, clock)
		closeWrite(upstream)
		done <- struct{}{}
	}()
	go func() {
		copyIdle(client, upstreamReader, upstream, clock)
		closeWrite(client)
		done <- struct{}{}
	}()
	<-done
	<-done
}

func closeWrite(conn net.Conn) {
	if tcp, ok := conn.(*net.TCPConn); ok {
		tcp.CloseWrite()
		return
	}
	conn.Close()
}
