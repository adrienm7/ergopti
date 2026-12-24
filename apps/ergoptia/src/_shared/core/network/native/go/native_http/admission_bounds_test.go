// apps/ergoptia/src/_shared/core/network/native/go/native_http/admission_bounds_test.go
package nativehttp

import (
	"bytes"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"testing"
)

const (
	admissionURL     = "http://127.0.0.1:11434/api/ergopti-native-http-admission"
	pullURL          = "http://127.0.0.1:11434/api/pull"
	pullRefusal      = "Native pull admission unavailable"
	headerSession    = "X-Ergopti-Native-Session"
	headerChallenge  = "X-Ergopti-Native-Challenge"
	headerBody       = "X-Ergopti-Native-Body-SHA256"
	headerOperation  = "X-Ergopti-Native-Operation"
	headerProof      = "X-Ergopti-Native-Proof"
	admissionPending = "active"
)

func admissionSession() *Session {
	return &Session{Version: 1, Token: strings.Repeat("a", 64), SourceCommit: strings.Repeat("b", 40),
		BinarySHA256: strings.Repeat("c", 64), AssetSHA256: strings.Repeat("d", 64), Device: "1", Inode: "2", Port: "11434"}
}

func sha256Hex(value []byte) string {
	digest := sha256.Sum256(value)
	return hex.EncodeToString(digest[:])
}

// signRequest signs whatever the request now says, so that only the rule under
// test can refuse it: a wrong signature would hide every other check.
func signRequest(request *http.Request, token string, body []byte) {
	digest := sha256Hex(body)
	payload := strings.Join([]string{"ERGOPTI_NATIVE_AUTH_V1", request.Method, request.Host, request.URL.EscapedPath(), digest,
		request.Header.Get(headerOperation), request.Header.Get(headerChallenge)}, "\n")
	mac := hmac.New(sha256.New, []byte(token))
	mac.Write([]byte(payload))
	request.Header.Set(headerSession, hex.EncodeToString(mac.Sum(nil)))
	request.Header.Set(headerBody, digest)
}

func signedRequest(method, target string, body []byte, operation string) *http.Request {
	request := httptest.NewRequest(method, target, bytes.NewReader(body))
	request.RemoteAddr = "127.0.0.1:43210"
	request.Header.Set(headerChallenge, strings.Repeat("e", 64))
	if operation != "" {
		request.Header.Set(headerOperation, operation)
	}
	signRequest(request, admissionSession().Token, body)
	return request
}

func TestAuthorizationRefusesEachDeviationAlone(t *testing.T) {
	session, empty := admissionSession(), sha256Hex(nil)
	resign := func(change func(*http.Request)) func(*http.Request) {
		return func(r *http.Request) { change(r); signRequest(r, session.Token, nil) }
	}
	for name, c := range map[string]struct {
		change   func(*http.Request)
		accepted bool
	}{
		"untouched":              {func(*http.Request) {}, true},
		"IPv6 loopback":          {func(r *http.Request) { r.RemoteAddr = "[::1]:9" }, true},
		"address without a port": {func(r *http.Request) { r.RemoteAddr = "127.0.0.1" }, false},
		"named peer":             {func(r *http.Request) { r.RemoteAddr = "localhost:43210" }, false},
		"outside peer":           {func(r *http.Request) { r.RemoteAddr = "10.0.0.1:43210" }, false},
		"another port":           {resign(func(r *http.Request) { r.Host = "127.0.0.1:11435" }), false},
		"another name":           {resign(func(r *http.Request) { r.Host = "localhost:11434" }), false},
		"short challenge":        {resign(func(r *http.Request) { r.Header.Set(headerChallenge, strings.Repeat("e", 62)) }), false},
		"uppercase challenge":    {resign(func(r *http.Request) { r.Header.Set(headerChallenge, strings.Repeat("E", 64)) }), false},
		"foreign challenge":      {resign(func(r *http.Request) { r.Header.Set(headerChallenge, strings.Repeat("g", 64)) }), false},
		"no challenge":           {resign(func(r *http.Request) { r.Header.Del(headerChallenge) }), false},
		"two challenges":         {func(r *http.Request) { r.Header.Add(headerChallenge, strings.Repeat("e", 64)) }, false},
		"no proof":               {func(r *http.Request) { r.Header.Del(headerSession) }, false},
		"two proofs":             {func(r *http.Request) { r.Header.Add(headerSession, r.Header.Get(headerSession)) }, false},
		"uppercase proof":        {func(r *http.Request) { r.Header.Set(headerSession, strings.ToUpper(r.Header.Get(headerSession))) }, false},
		"no digest":              {func(r *http.Request) { r.Header.Del(headerBody) }, false},
		"two digests":            {func(r *http.Request) { r.Header.Add(headerBody, empty) }, false},
		"another digest":         {func(r *http.Request) { r.Header.Set(headerBody, strings.Repeat("f", 64)) }, false},
		"signed operation":       {resign(func(r *http.Request) { r.Header.Set(headerOperation, "0") }), true},
		"unsigned operation":     {func(r *http.Request) { r.Header.Set(headerOperation, "0") }, false},
		"two operations": {resign(func(r *http.Request) {
			r.Header.Add(headerOperation, "0")
			r.Header.Add(headerOperation, "0")
		}), false},
	} {
		request := signedRequest(http.MethodGet, admissionURL, nil, "")
		c.change(request)
		if authorized(session, request, empty) != c.accepted {
			t.Errorf("%s: accepted=%v, want %v", name, !c.accepted, c.accepted)
		}
	}
	two := signedRequest(http.MethodGet, admissionURL, nil, "")
	two.Header[headerOperation] = []string{"0", "0"}
	two.Header.Set(headerSession, two.Header.Get(headerSession))
	if authorized(session, two, empty) {
		t.Error("an ambiguous operation signed as none was admitted")
	}
	if authorized(nil, signedRequest(http.MethodGet, admissionURL, nil, ""), empty) {
		t.Error("a daemon without a session admitted a request")
	}
}

func TestLowerHexIsExact(t *testing.T) {
	for value, accepted := range map[string]bool{"0af9": true, "0AF9": false, "0af": false, "0af90": false, "0agz": false, "": false} {
		if lowerHex(value, 4) != accepted {
			t.Errorf("lowerHex(%q) = %v", value, !accepted)
		}
	}
	if lowerHex("abc", 3) {
		t.Error("an odd number of digits is no byte string")
	}
}

// ownAdmission makes a state the daemon's own for one test.
func ownAdmission(t *testing.T) *admissionState {
	t.Helper()
	state := &admissionState{session: admissionSession(), operations: map[string]bool{}}
	swapAdmission(t, state)
	return state
}

func swapAdmission(t *testing.T, state *admissionState) {
	t.Helper()
	daemonAdmission.Lock()
	previous := daemonAdmission.state
	daemonAdmission.state = state
	daemonAdmission.Unlock()
	t.Cleanup(func() {
		daemonAdmission.Lock()
		daemonAdmission.state = previous
		daemonAdmission.Unlock()
	})
}

func operationName(index int) string {
	text := strconv.Itoa(index)
	return strings.Repeat("0", 32-len(text)) + text
}

type closeRecorder struct {
	io.Reader
	closed bool
}

func (c *closeRecorder) Close() error { c.closed = true; return nil }

type brokenReader struct{}

func (brokenReader) Read([]byte) (int, error) { return 0, errors.New("connection reset") }

func TestBeginPullHandsTheSignedBodyOn(t *testing.T) {
	state := ownAdmission(t)
	for index, size := range []int{0, 1, maximumFrame} {
		body := bytes.Repeat([]byte("p"), size)
		request := signedRequest(http.MethodPost, pullURL, body, operationName(index))
		original := &closeRecorder{Reader: bytes.NewReader(body)}
		request.Body = original
		finish, err := BeginPull(request)
		if err != nil || finish == nil {
			t.Fatalf("a signed pull of %d bytes was refused: %v", size, err)
		}
		forwarded, err := io.ReadAll(request.Body)
		if err != nil || !bytes.Equal(forwarded, body) || !original.closed {
			t.Fatalf("the upstream handler received %d bytes of %d, original closed=%v", len(forwarded), size, original.closed)
		}
		if finished, known := state.operations[operationName(index)]; !known || finished {
			t.Fatalf("operation %d: known=%v finished=%v while it runs", index, known, finished)
		}
		finish()
		if !state.operations[operationName(index)] {
			t.Fatalf("operation %d never finished", index)
		}
	}
}

func TestBeginPullRefusals(t *testing.T) {
	state := ownAdmission(t)
	oversized := bytes.Repeat([]byte("p"), maximumFrame+1)
	unreadable := signedRequest(http.MethodPost, pullURL, nil, operationName(1))
	unreadable.Body = io.NopCloser(brokenReader{})
	altered := signedRequest(http.MethodPost, pullURL, []byte("signed"), operationName(1))
	altered.Body = io.NopCloser(strings.NewReader("foreign"))
	repeated := signedRequest(http.MethodPost, pullURL, nil, operationName(1))
	repeated.Header.Add(headerOperation, operationName(1))
	for name, request := range map[string]*http.Request{
		"oversized body":    signedRequest(http.MethodPost, pullURL, oversized, operationName(1)),
		"unreadable body":   unreadable,
		"altered body":      altered,
		"two operations":    repeated,
		"short operation":   signedRequest(http.MethodPost, pullURL, nil, strings.Repeat("a", 30)),
		"uppercase":         signedRequest(http.MethodPost, pullURL, nil, strings.Repeat("A", 32)),
		"foreign operation": signedRequest(http.MethodPost, pullURL, nil, strings.Repeat("z", 32)),
	} {
		finish, err := BeginPull(request)
		if finish != nil || err == nil || err.Error() != pullRefusal {
			t.Errorf("%s: %v", name, err)
		}
	}
	if len(state.operations) != 0 {
		t.Errorf("refused operations were recorded: %v", state.operations)
	}
	swapAdmission(t, nil)
	if finish, err := BeginPull(signedRequest(http.MethodPost, pullURL, nil, operationName(1))); finish != nil || err == nil || err.Error() != pullRefusal {
		t.Errorf("a daemon without admission accepted a private pull: %v", err)
	}
}

func TestPullLedgerKeepsSixtyFourOperationsAndForgetsTheOldestFinished(t *testing.T) {
	state := ownAdmission(t)
	begin := func(index int) (func(), error) {
		return BeginPull(signedRequest(http.MethodPost, pullURL, nil, operationName(index)))
	}
	finishers := []func(){}
	for index := range 64 {
		finish, err := begin(index)
		if err != nil {
			t.Fatalf("operation %d of 64 was refused: %v", index+1, err)
		}
		finishers = append(finishers, finish)
	}
	if finish, err := begin(64); finish != nil || err == nil || err.Error() != pullRefusal {
		t.Fatal("a 65th running operation was admitted")
	}
	if _, err := begin(3); err == nil || err.Error() != pullRefusal {
		t.Fatal("a running operation was admitted twice")
	}
	finishers[5]()
	finishers[2]()
	for _, next := range []int{64, 65} {
		if _, err := begin(next); err != nil {
			t.Fatalf("a finished operation did not make room: %v", err)
		}
	}
	for index, known := range map[int]bool{5: false, 2: false, 0: true, 64: true, 65: true} {
		if _, exists := state.operations[operationName(index)]; exists != known {
			t.Errorf("operation %d known=%v, want %v", index, exists, known)
		}
	}
	if _, err := begin(66); err == nil {
		t.Fatal("the ledger outgrew 64 running operations")
	}
	if len(state.operations) != 64 || len(state.completed) != 0 {
		t.Errorf("ledger of %d operations, %d finished", len(state.operations), len(state.completed))
	}
}

// queryAdmission asks the handler and verifies the proof over the exact bytes.
func queryAdmission(t *testing.T, handler http.Handler, operation string) (map[string]any, *httptest.ResponseRecorder) {
	t.Helper()
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, signedRequest(http.MethodGet, admissionURL, nil, operation))
	if response.Code != http.StatusOK {
		return nil, response
	}
	proof := hmac.New(sha256.New, []byte(admissionSession().Token))
	proof.Write([]byte("ERGOPTI_NATIVE_RESPONSE_V1\n" + strings.Repeat("e", 64) + "\n" + response.Body.String()))
	if response.Header().Get(headerProof) != hex.EncodeToString(proof.Sum(nil)) {
		t.Fatal("the answer is not signed over its challenge and its bytes")
	}
	var result map[string]any
	if err := json.Unmarshal(response.Body.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	return result, response
}

func TestAdmissionAnswerCarriesTheWholeSignedIdentity(t *testing.T) {
	result, response := queryAdmission(t, admissionHandler(admissionSession(), 456), "")
	want := map[string]any{
		"version": 1.0, "capability": "ERGOPTI_OLLAMA_NATIVE_HTTP_V1", "pid": 456.0, "source_commit": strings.Repeat("b", 40),
		"binary_sha256": strings.Repeat("c", 64), "asset_sha256": strings.Repeat("d", 64), "device": "1", "inode": "2",
		"lease_id": sha256Hex([]byte(strings.Repeat("a", 64))), "port": "11434",
	}
	if len(result) != len(want) {
		t.Errorf("answer %v", result)
	}
	for key, value := range want {
		if result[key] != value {
			t.Errorf("%s = %v, want %v", key, result[key], value)
		}
	}
	if response.Header().Get("Content-Type") != "application/json" || response.Header().Get("Cache-Control") != "no-store" {
		t.Errorf("headers %v", response.Header())
	}
}

func TestAdmissionTellsWhatStillRuns(t *testing.T) {
	state := ownAdmission(t)
	handler, operation := stateHandler(state, 1), operationName(7)
	expect := func(moment, status string, helpers, downloads float64) {
		t.Helper()
		result, response := queryAdmission(t, handler, operation)
		if result == nil || len(result) != 14 || result["operation_id"] != operation || result["operation_state"] != status ||
			result["native_helpers"] != helpers || result["background_downloads"] != downloads {
			t.Errorf("%s: %d %v", moment, response.Code, result)
		}
	}
	expect("before the pull", "unknown", 0, 0)
	finish, err := BeginPull(signedRequest(http.MethodPost, pullURL, nil, operation))
	if err != nil {
		t.Fatal(err)
	}
	expect("while it runs", admissionPending, 0, 0)
	finish()
	expect("once finished", "retired", 0, 0)
	retireHelper := track(&nativeHelpers)
	expect("with a live helper", admissionPending, 1, 0)
	retireHelper()
	retireDownload := TrackBackgroundDownload()
	expect("with a live download", admissionPending, 0, 1)
	retireDownload()
	expect("with nothing left", "retired", 0, 0)
	for name, foreign := range map[string]string{"short": strings.Repeat("a", 30), "uppercase": strings.Repeat("A", 32)} {
		if _, response := queryAdmission(t, handler, foreign); response.Code != http.StatusNotFound || response.Body.String() != "Unavailable\n" {
			t.Errorf("%s operation answered %d %q", name, response.Code, response.Body.String())
		}
	}
}

func TestAdmissionHandlerBecomesTheDaemonsState(t *testing.T) {
	for _, selected := range []string{"", "1"} {
		swapAdmission(t, nil)
		t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", selected)
		t.Setenv("ERGOPTI_OLLAMA_NATIVE_SESSION", t.TempDir()+"/missing")
		handler := AdmissionHandler()
		if daemonAdmission.state == nil || daemonAdmission.state.operations == nil || daemonAdmission.state.session != nil {
			t.Fatalf("the daemon state is %+v", daemonAdmission.state)
		}
		if _, response := queryAdmission(t, handler, ""); response.Code != http.StatusNotFound || response.Body.String() != "Unavailable\n" {
			t.Fatalf("a daemon without a session answered %d", response.Code)
		}
	}
}

func TestSessionFileBounds(t *testing.T) {
	encoded, _ := json.Marshal(admissionSession())
	valid := string(encoded)
	field := func(name, value string) string {
		var fields map[string]any
		json.Unmarshal(encoded, &fields)
		fields[name] = value
		if name == "version" {
			fields[name], _ = strconv.Atoi(value)
		}
		changed, _ := json.Marshal(fields)
		return string(changed)
	}
	for _, c := range []struct {
		name, content string
		accepted      bool
	}{
		{"as written", valid, true},
		{"largest file", valid + strings.Repeat(" ", 4096-len(valid)), true},
		{"one byte more", valid + strings.Repeat(" ", 4097-len(valid)), false},
		{"another version", field("version", "2"), false},
		{"short token", field("token", strings.Repeat("a", 62)), false},
		{"long commit", field("source_commit", strings.Repeat("b", 42)), false},
		{"uppercase binary", field("binary_sha256", strings.Repeat("C", 64)), false},
		{"foreign asset", field("asset_sha256", strings.Repeat("x", 64)), false},
		{"largest device", field("device", "18446744073709551615"), true},
		{"device out of range", field("device", "18446744073709551616"), false},
		{"signed inode", field("inode", "+2"), false},
		{"named inode", field("inode", "two"), false},
		{"lowest port", field("port", "1024"), true},
		{"privileged port", field("port", "1023"), false},
		{"highest port", field("port", "65535"), true},
		{"port out of range", field("port", "65536"), false},
		{"padded port", field("port", "011434"), false},
		{"named port", field("port", "http"), false},
	} {
		path := t.TempDir() + "/session.json"
		if err := os.WriteFile(path, []byte(c.content), 0o600); err != nil {
			t.Fatal(err)
		}
		file, err := os.Open(path)
		if err != nil {
			t.Fatal(err)
		}
		session := decodeNativeSession(file)
		file.Close()
		if (session != nil) != c.accepted {
			t.Errorf("%s: accepted=%v", c.name, session != nil)
		}
		if decodeNativeSession(file) != nil {
			t.Errorf("%s: an unreadable file gave a session", c.name)
		}
	}
}
