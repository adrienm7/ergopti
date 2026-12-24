//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/worker_wire_test.go
package nativehttp

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"
)

// scriptedWorker is a real child that records what it receives, then plays the
// given parts of its answer, one second-fraction apart when asked to pause.
type scriptedWorker struct{ folder string }

const workerScript = `#!/bin/sh
cd "$(dirname "$0")" || exit 99
cat >input
printf '%s\n' "$@" >arguments
env >environment
for part in part-*; do
	[ -e pause ] && sleep "$(cat pause)"
	cat "$part"
done
[ -e hold ] && exec sleep 30
exit "$(cat status)"
`

const (
	wireSuccess = `{"version":1,"success":true,"reason":"complete"}`
	wireHeaders = `{"version":1,"status":200,"headers":[]}`
)

func wireFrame(tag byte, payload string) string {
	size := binary.BigEndian.AppendUint32(nil, uint32(len(payload)+1))
	return string(size) + string(tag) + payload
}

func newWorker(t *testing.T, status int, parts ...string) (*Transport, *scriptedWorker) {
	t.Helper()
	worker := &scriptedWorker{folder: t.TempDir()}
	worker.write(t, "worker", workerScript)
	worker.write(t, "status", strconv.Itoa(status))
	for index, part := range parts {
		worker.write(t, "part-"+strconv.Itoa(index), part)
	}
	path := filepath.Join(worker.folder, "worker")
	if err := os.Chmod(path, 0o700); err != nil {
		t.Fatal(err)
	}
	policy, err := parsePolicy(bootstrapProxyBytes)
	if err != nil {
		t.Fatal(err)
	}
	return &Transport{
		Fallback: http.DefaultTransport, Policy: policy, IdleTimeout: 20 * time.Second,
		ResolveWorker: func() (string, error) { return path, nil },
		Environment:   func() map[string]string { return map[string]string{} },
	}, worker
}

func (w *scriptedWorker) write(t *testing.T, name, content string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(w.folder, name), []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}
}

func (w *scriptedWorker) read(t *testing.T, name string) string {
	t.Helper()
	content, err := os.ReadFile(filepath.Join(w.folder, name))
	if err != nil {
		t.Fatal(err)
	}
	return string(content)
}

func wireRequest(t *testing.T, method string) *http.Request {
	t.Helper()
	request, err := http.NewRequest(method, "https://origin.example/blob?q=1", nil)
	if err != nil {
		t.Fatal(err)
	}
	return request
}

// exchange reads one whole answer: its response, its body and the first error.
func exchange(transport *Transport, request *http.Request) (*http.Response, string, error) {
	response, err := transport.RoundTrip(request)
	if err != nil {
		return response, "", err
	}
	defer response.Body.Close()
	body, err := io.ReadAll(response.Body)
	return response, string(body), err
}

func head(status int, headers string) string {
	return wireFrame('H', `{"version":1,"status":`+strconv.Itoa(status)+`,"headers":[`+headers+`]}`)
}

func TestWireAnswersAreAdmittedOnlyWhole(t *testing.T) {
	done, data := wireFrame('C', wireSuccess), wireFrame('D', "hello")
	five := `["Content-Length","5"]`
	ending := func(terminal string) string { return head(200, "") + data + wireFrame('C', terminal) }
	for _, c := range []struct {
		name, method, wire string
		exit               int
		reason, body       string
	}{
		{"unknown length", "GET", head(200, "") + data + data + done, 0, "", "hellohello"},
		{"exact length", "GET", head(200, five) + data + done, 0, "", "hello"},
		{"length in two frames", "GET", head(200, five) + wireFrame('D', "he") + wireFrame('D', "llo") + done, 0, "", "hello"},
		{"lowest status", "GET", head(100, "") + done, 0, "", ""},
		{"highest status", "GET", head(599, "") + done, 0, "", ""},
		{"status too low", "GET", head(99, "") + done, 0, "protocol", ""},
		{"status too high", "GET", head(600, "") + done, 0, "protocol", ""},
		{"another version", "GET", wireFrame('H', strings.Replace(wireHeaders, "1", "2", 1)) + done, 0, "protocol", ""},
		{"no headers", "GET", wireFrame('H', `{"version":1,"status":200}`) + done, 0, "protocol", ""},
		{"null headers", "GET", wireFrame('H', `{"version":1,"status":200,"headers":null}`) + done, 0, "protocol", ""},
		{"numeric header", "GET", head(200, `["a",5]`) + done, 0, "protocol", ""},
		{"header without a value", "GET", head(200, `["a"]`) + done, 0, "protocol", ""},
		{"header with two values", "GET", head(200, `["a","b","c"]`) + done, 0, "protocol", ""},
		{"header line break", "GET", head(200, `["a","b\r"]`) + done, 0, "protocol", ""},
		{"header new line", "GET", head(200, `["a","b\n"]`) + done, 0, "protocol", ""},
		{"header zero byte", "GET", head(200, `["a","b\u0000"]`) + done, 0, "protocol", ""},
		{"empty header name", "GET", head(200, `["","b"]`) + done, 0, "protocol", ""},
		{"named length", "GET", head(200, `["Content-Length","five"]`) + data + done, 0, "protocol", ""},
		{"negative length", "GET", head(200, `["Content-Length","-1"]`) + data + done, 0, "protocol", ""},
		{"repeated length", "GET", head(200, five+","+five) + data + done, 0, "protocol", ""},
		{"longer than its length", "GET", head(200, `["Content-Length","4"]`) + data + done, 0, "protocol", ""},
		{"shorter than its length", "GET", head(200, `["Content-Length","6"]`) + data + done, 0, "protocol", ""},
		{"data after the length", "GET", head(200, five) + data + data, 0, "protocol", ""},
		{"plain encoding", "GET", head(200, `["Content-Encoding","Identity"]`) + data + done, 0, "", "hello"},
		{"compressed body", "GET", head(200, `["Content-Encoding","gzip"]`) + data + done, 0, "content_encoding", ""},
		{"empty length", "GET", head(200, `["Content-Length","0"]`) + done, 0, "", ""},
		{"data in an empty body", "GET", head(200, `["Content-Length","0"]`) + data + done, 0, "protocol", ""},
		{"empty length refused at the end", "GET", head(200, `["Content-Length","0"]`) + wireFrame('C', `{"version":1,"success":false,"reason":"offline"}`), 0, "offline", ""},
		{"empty length cut short", "GET", head(200, `["Content-Length","0"]`), 0, "protocol", ""},
		{"HEAD keeps the length", "HEAD", head(200, five) + done, 0, "", ""},
		{"HEAD with data", "HEAD", head(200, five) + data + done, 0, "protocol", ""},
		{"not modified", "GET", head(304, five) + done, 0, "", ""},
		{"not modified with data", "GET", head(304, five) + data + done, 0, "protocol", ""},
		{"nothing", "GET", "", 0, "protocol", ""},
		{"empty frame", "GET", "\x00\x00\x00\x00" + head(200, "") + done, 0, "protocol", ""},
		{"largest frame", "GET", head(200, "") + wireFrame('D', strings.Repeat("a", 65535)) + done, 0, "", strings.Repeat("a", 65535)},
		{"frame too large", "GET", head(200, "") + wireFrame('D', strings.Repeat("a", 65536)) + done, 0, "protocol", ""},
		{"frame cut short", "GET", head(200, "") + data[:len(data)-1], 0, "protocol", ""},
		{"empty data frame", "GET", head(200, "") + wireFrame('D', "") + done, 0, "protocol", ""},
		{"unknown first frame", "GET", wireFrame('X', wireHeaders) + done, 0, "protocol", ""},
		{"unknown later frame", "GET", head(200, "") + wireFrame('X', "hello") + done, 0, "protocol", ""},
		{"success before any header", "GET", done, 0, "protocol", ""},
		{"refusal before any header", "GET", wireFrame('C', `{"version":1,"success":false,"reason":"proxy"}`), 74, "proxy", ""},
		{"refusal after data", "GET", ending(`{"version":1,"success":false,"reason":"connect"}`), 74, "connect", ""},
		{"terminal version", "GET", ending(strings.Replace(wireSuccess, "1", "2", 1)), 0, "protocol", ""},
		{"unknown reason", "GET", ending(`{"version":1,"success":false,"reason":"weather"}`), 0, "protocol", ""},
		{"empty reason", "GET", ending(`{"version":1,"success":false,"reason":""}`), 0, "protocol", ""},
		{"failure called complete", "GET", ending(`{"version":1,"success":false,"reason":"complete"}`), 0, "protocol", ""},
		{"success called deadline", "GET", ending(`{"version":1,"success":true,"reason":"deadline"}`), 0, "protocol", ""},
		{"bytes after the end", "GET", ending(wireSuccess) + "x", 0, "protocol", ""},
		{"success with a failed exit", "GET", ending(wireSuccess), 1, "protocol", ""},
	} {
		t.Run(c.name, func(t *testing.T) {
			transport, _ := newWorker(t, c.exit, c.wire)
			_, body, err := exchange(transport, wireRequest(t, c.method))
			if c.reason == "" && (err != nil || body != c.body) {
				t.Fatalf("got %d bytes, %v; want %d", len(body), err, len(c.body))
			}
			var native *Error
			if c.reason != "" && (!errors.As(err, &native) || native.Reason != c.reason) {
				t.Fatalf("got %d bytes, %v; want the reason %q", len(body), err, c.reason)
			}
			if live := nativeHelpers.Load(); live != 0 {
				t.Fatalf("%d helpers are still counted as running", live)
			}
		})
	}
}

func TestWireReasonsAreClosed(t *testing.T) {
	for _, reason := range []string{"deadline", "cancelled", "offline", "certificate", "proxy", "connect", "unavailable", "protocol", "content_encoding"} {
		transport, _ := newWorker(t, 1, wireFrame('C', `{"version":1,"success":false,"reason":"`+reason+`"}`))
		response, _, err := exchange(transport, wireRequest(t, "GET"))
		if response != nil || reasonOf(err) != reason || err.Error() != "Native HTTP request failed: "+reason {
			t.Errorf("%s: %v", reason, err)
		}
	}
}

func TestWireResponseDescribesTheAnswer(t *testing.T) {
	transport, _ := newWorker(t, 0, head(206, `["Content-Length","5"],["X-Part","one"],["X-Part","two"]`)+wireFrame('D', "hello")+wireFrame('C', wireSuccess))
	request := wireRequest(t, "GET")
	response, body, err := exchange(transport, request)
	if err != nil || body != "hello" {
		t.Fatalf("%q %v", body, err)
	}
	if response.StatusCode != 206 || response.Status != "206 Partial Content" || response.ContentLength != 5 || response.Request != request ||
		response.Proto != "HTTP/1.1" || response.ProtoMajor != 1 || response.ProtoMinor != 1 ||
		!reflect.DeepEqual(response.Header["X-Part"], []string{"one", "two"}) {
		t.Fatalf("response %+v", response)
	}
	transport, _ = newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	if response, _, err = exchange(transport, wireRequest(t, "GET")); err != nil || response.ContentLength != -1 {
		t.Fatalf("an unknown length became %+v, %v", response, err)
	}
}

// wireInput is the request as the worker reads it.
type wireInput struct {
	Version int         `json:"version"`
	URL     string      `json:"url"`
	Method  string      `json:"method"`
	Headers [][2]string `json:"headers"`
	Timeout *float64    `json:"timeout"`
	Idle    float64     `json:"idle_timeout"`
	Direct  *bool       `json:"direct"`
}

func TestWorkerReceivesTheRequestAndItsClocks(t *testing.T) {
	transport, worker := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	transport.IdleTimeout = 20500 * time.Millisecond
	request := wireRequest(t, "GET")
	request.Header = http.Header{"Accept-Encoding": {"gzip"}, "X-Many": {"a", "b"}, "Cookie": {"c=1", "d=2"}}
	if _, _, err := exchange(transport, request); err != nil {
		t.Fatal(err)
	}
	var input wireInput
	decoder := json.NewDecoder(strings.NewReader(worker.read(t, "input")))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&input); err != nil {
		t.Fatal(err)
	}
	headers := map[string]string{}
	for _, pair := range input.Headers {
		headers[pair[0]] = pair[1]
	}
	wanted := map[string]string{"Accept-Encoding": "identity", "X-Many": "a, b", "Cookie": "c=1; d=2"}
	if !reflect.DeepEqual(headers, wanted) || len(input.Headers) != 3 {
		t.Errorf("headers %v", input.Headers)
	}
	if input.Version != 1 || input.URL != "https://origin.example/blob?q=1" || input.Method != "GET" || input.Timeout != nil || input.Idle != 20.5 || input.Direct == nil || *input.Direct {
		t.Errorf("input %+v", input)
	}
	if arguments := worker.read(t, "arguments"); arguments != "--managed-http-worker\n20.5\nnone\n" {
		t.Errorf("arguments %q", arguments)
	}

	transport, worker = newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Second)
	defer cancel()
	request, _ = http.NewRequestWithContext(ctx, "GET", "https://localhost/", nil)
	if _, _, err := exchange(transport, request); err != nil {
		t.Fatal(err)
	}
	input = wireInput{}
	if err := json.Unmarshal([]byte(worker.read(t, "input")), &input); err != nil {
		t.Fatal(err)
	}
	if input.Timeout == nil || *input.Timeout <= 10 || *input.Timeout > 50 || !*input.Direct {
		t.Errorf("deadline or route lost: %+v", input)
	}
	lines := strings.Split(worker.read(t, "arguments"), "\n")
	if absolute, err := strconv.ParseFloat(lines[2], 64); err != nil || absolute != *input.Timeout || lines[1] != "20" {
		t.Errorf("arguments %q", lines)
	}
}

func TestRequestTooLargeForOneFrameNeverStartsAWorker(t *testing.T) {
	for _, c := range []struct {
		spare   int
		started bool
	}{{0, true}, {1, false}} {
		transport, worker := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
		request := wireRequest(t, "GET")
		request.Header.Set("X-Pad", "")
		if _, _, err := exchange(transport, request); err != nil {
			t.Fatal(err)
		}
		request.Header.Set("X-Pad", strings.Repeat("a", 65536-len(worker.read(t, "input"))+c.spare))
		os.Remove(filepath.Join(worker.folder, "input"))
		_, _, err := exchange(transport, request)
		_, missing := os.Stat(filepath.Join(worker.folder, "input"))
		if (missing == nil) != c.started || (err == nil) != c.started || err != nil && reasonOf(err) != "protocol" {
			t.Errorf("%d bytes over the frame: started=%v, %v", c.spare, missing == nil, err)
		}
	}
}

func TestIdleClockRestartsWithEveryFrame(t *testing.T) {
	transport, worker := newWorker(t, 0, head(200, ""), wireFrame('D', "a"), wireFrame('D', "b"), wireFrame('D', "c")+wireFrame('C', wireSuccess))
	worker.write(t, "pause", "0.9")
	transport.IdleTimeout = 3 * time.Second
	if _, body, err := exchange(transport, wireRequest(t, "GET")); err != nil || body != "abc" {
		t.Fatalf("a slow but live answer ended: %q %v", body, err)
	}
}

func TestIdleClockEndsASilentWorker(t *testing.T) {
	for name, parts := range map[string][]string{"before headers": {""}, "after headers": {head(200, "")}} {
		transport, worker := newWorker(t, 0, parts...)
		worker.write(t, "hold", "")
		transport.IdleTimeout = 700 * time.Millisecond
		started := time.Now()
		if _, _, err := exchange(transport, wireRequest(t, "GET")); reasonOf(err) != "deadline" {
			t.Errorf("%s: %v", name, err)
		}
		if elapsed := time.Since(started); elapsed < 600*time.Millisecond || elapsed > 15*time.Second {
			t.Errorf("%s: ended after %s", name, elapsed)
		}
	}
}

func TestBodyReadsAreExactWhateverTheBuffer(t *testing.T) {
	transport, _ := newWorker(t, 0, head(200, "")+wireFrame('D', "hello")+wireFrame('D', "world")+wireFrame('C', wireSuccess))
	response, err := transport.RoundTrip(wireRequest(t, "GET"))
	if err != nil {
		t.Fatal(err)
	}
	if count, err := response.Body.Read(nil); count != 0 || err != nil {
		t.Fatalf("an empty read answered %d, %v", count, err)
	}
	received, buffer := "", make([]byte, 3)
	for {
		count, err := response.Body.Read(buffer)
		received += string(buffer[:count])
		if err == io.EOF {
			break
		}
		if err != nil || count == 0 {
			t.Fatalf("after %q: %d, %v", received, count, err)
		}
	}
	if received != "helloworld" {
		t.Fatalf("received %q", received)
	}
	if count, err := response.Body.Read(buffer); count != 0 || err != io.EOF {
		t.Fatalf("a read after the end answered %d, %v", count, err)
	}
	if err := response.Body.Close(); err != nil {
		t.Fatalf("closing a complete body: %v", err)
	}
	if count, err := response.Body.Read(buffer); count != 0 || reasonOf(err) != "protocol" {
		t.Fatalf("a closed body answered %d, %v", count, err)
	}
}

func TestClosingEarlyEndsTheWorker(t *testing.T) {
	transport, worker := newWorker(t, 0, head(200, ""))
	worker.write(t, "hold", "")
	response, err := transport.RoundTrip(wireRequest(t, "GET"))
	if err != nil {
		t.Fatal(err)
	}
	if live := nativeHelpers.Load(); live != 1 {
		t.Fatalf("%d helpers counted while one runs", live)
	}
	started := time.Now()
	if err := response.Body.Close(); err != nil {
		t.Fatalf("an early close failed: %v", err)
	}
	if elapsed := time.Since(started); elapsed > 15*time.Second || nativeHelpers.Load() != 0 {
		t.Fatalf("the worker outlived its body: %s, %d left", elapsed, nativeHelpers.Load())
	}
}

func TestCancelledBodyTellsTheCause(t *testing.T) {
	transport, worker := newWorker(t, 0, head(200, "")+wireFrame('D', "hello"))
	worker.write(t, "hold", "")
	ctx, cancel := context.WithCancel(context.Background())
	request, _ := http.NewRequestWithContext(ctx, "GET", "https://origin.example/", nil)
	response, err := transport.RoundTrip(request)
	if err != nil {
		t.Fatal(err)
	}
	cancel()
	if count, err := response.Body.Read(make([]byte, 5)); count != 0 || !errors.Is(err, context.Canceled) {
		t.Fatalf("a cancelled body answered %d, %v", count, err)
	}
	if nativeHelpers.Load() != 0 {
		t.Fatal("a cancelled read left its worker running")
	}
}

func TestWorkerThatCannotStartIsUnavailable(t *testing.T) {
	transport, worker := newWorker(t, 0)
	missing := filepath.Join(worker.folder, "missing")
	transport.ResolveWorker = func() (string, error) { return missing, nil }
	if response, err := transport.RoundTrip(wireRequest(t, "GET")); response != nil || reasonOf(err) != "unavailable" {
		t.Fatalf("%v", err)
	}
	if nativeHelpers.Load() != 0 {
		t.Fatal("a worker that never started is counted")
	}
}
