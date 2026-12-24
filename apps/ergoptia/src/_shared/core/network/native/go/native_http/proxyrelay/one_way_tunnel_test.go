package proxyrelay

import (
	"bufio"
	"io"
	"net"
	"net/http"
	"testing"
	"time"
)

// The idle deadline counts a tunnel with no byte in either direction
// (constants.toml proxy_relay_idle_timeout_ms), so a client that only
// downloads, for longer than that deadline, keeps its tunnel whole.
func TestLongDownloadKeepsTheSilentDirectionOpen(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	const chunks = 20
	heard := make(chan string, 1)
	go func() {
		conn, err := listener.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		reader := bufio.NewReader(conn)
		http.ReadRequest(reader)
		io.WriteString(conn, "HTTP/1.1 200 OK\r\n\r\n")
		for range chunks {
			time.Sleep(200 * time.Millisecond)
			io.WriteString(conn, "x")
		}
		said, _ := io.ReadAll(reader)
		heard <- string(said)
	}()
	upstream, err := ParseUpstream("http://" + listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	token, _ := NewToken()
	server := &Server{Upstream: upstream, Auth: fakeAuth{}, Token: token, Log: (&recorder{}).log,
		Timings: Timings{Dial: 5 * time.Second, Handshake: 5 * time.Second, Idle: 2 * time.Second}}
	if err := server.Listen(); err != nil {
		t.Fatal(err)
	}
	defer server.Close()
	go server.Serve()
	_, conn, reader := connectThrough(t, server, basic(token), http.MethodConnect)
	conn.SetDeadline(time.Now().Add(30 * time.Second))
	if _, err := io.ReadFull(reader, make([]byte, chunks)); err != nil {
		t.Fatalf("the download was cut: %v", err)
	}
	io.WriteString(conn, "thanks")
	conn.(*net.TCPConn).CloseWrite()
	if said := <-heard; said != "thanks" {
		t.Fatalf("the silent direction was closed during the download: the proxy heard %q", said)
	}
}
