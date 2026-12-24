package proxyrelay

import (
	"bufio"
	"io"
	"net"
	"net/http"
	"testing"
	"time"
)

// The client learns why its tunnel failed even when the proxy used up the
// whole handshake time.
func TestSilentProxyIsNamedToTheClient(t *testing.T) {
	proxy := startFakeProxy(t, "silent")
	token, _ := NewToken()
	events := &recorder{}
	server := &Server{Upstream: proxy.upstream(t), Auth: fakeAuth{}, Token: token, Log: events.log,
		Timings: Timings{Dial: time.Second, Handshake: time.Second, Idle: time.Second}}
	if err := server.Listen(); err != nil {
		t.Fatal(err)
	}
	defer server.Close()
	go server.Serve()
	conn, err := net.Dial("tcp", server.listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	io.WriteString(conn, "CONNECT origin.example:443 HTTP/1.1\r\nHost: origin.example:443\r\nProxy-Authorization: "+basic(token)+"\r\n\r\n")
	response, err := http.ReadResponse(bufio.NewReader(conn), &http.Request{Method: http.MethodConnect})
	if err != nil {
		t.Fatalf("the client was left without an answer: %v", err)
	}
	if response.StatusCode != http.StatusGatewayTimeout || response.Header.Get("X-Ergopti-Relay-Refusal") != RefusalUpstreamTimeout {
		t.Fatalf("answer %d %v", response.StatusCode, response.Header)
	}
}
