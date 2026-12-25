package proxyrelay

import (
	"bufio"
	"context"
	"net"
	"net/http"
	"testing"
)

// A proxy that closes after its first 407 and is gone when the relay calls
// again is an unreachable proxy, not a crash.
func TestProxyGoneBeforeTheSecondConnectionIsUnreachable(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	go func() {
		conn, err := listener.Accept()
		if err != nil {
			return
		}
		defer conn.Close()
		http.ReadRequest(bufio.NewReader(conn))
		listener.Close()
		reply(conn, http.StatusProxyAuthRequired, "Proxy-Authenticate: Negotiate", "Connection: close")
	}()
	upstream, err := ParseUpstream("http://" + listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	tunnel, err := OpenTunnel(context.Background(), upstream, "origin.example:443", fakeAuth{}, testTimings)
	if tunnel != nil || ReasonOf(err) != RefusalUpstreamUnreachable {
		t.Fatalf("tunnel %+v, %v", tunnel, err)
	}
}
