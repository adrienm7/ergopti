//go:build darwin || linux

package nativehttp

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// replaced swaps one package value for a test.
func replaced[T any](t *testing.T, target *T, value T) {
	t.Helper()
	original := *target
	*target = value
	t.Cleanup(func() { *target = original })
}

func TestAdmissionReadsTheNamedSessionOnlyWhenSelected(t *testing.T) {
	session := &Session{Token: strings.Repeat("a", 64)}
	var asked []string
	replaced(t, &nativeSession, func(path string) *Session {
		asked = append(asked, path)
		return session
	})
	t.Setenv("ERGOPTI_OLLAMA_NATIVE_SESSION", "/private/session.json")
	for _, c := range []struct {
		selected string
		reads    int
	}{{"", 0}, {"true", 0}, {"1", 1}} {
		asked = nil
		t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", c.selected)
		response := httptest.NewRecorder()
		AdmissionHandler().ServeHTTP(response, httptest.NewRequest("GET", "/", nil))
		if len(asked) != c.reads || c.reads == 1 && asked[0] != "/private/session.json" {
			t.Errorf("selection %q read %q", c.selected, asked)
		}
		if selected := daemonAdmission.state.session != nil; selected != (c.reads == 1) {
			t.Errorf("selection %q kept a session: %v", c.selected, selected)
		}
	}
}

func TestWrapUsesTheQualifiedBootstrap(t *testing.T) {
	t.Setenv("ERGOPTI_OLLAMA_NATIVE_HTTP", "1")
	snapshot := &networkSnapshot{environment: map[string]string{"KEPT": "1"}, policy: &Policy{}, idle: 7 * time.Second}
	replaced(t, &networkBootstrap, func() (*networkSnapshot, error) { return snapshot, nil })
	original := &http.Transport{}
	transport, ok := Wrap(original).(*Transport)
	if !ok || transport.Fallback != http.RoundTripper(original) || transport.Policy != snapshot.policy ||
		transport.IdleTimeout != snapshot.idle || transport.Environment()["KEPT"] != "1" {
		t.Fatalf("selected transport %+v", transport)
	}
	if _, err := transport.ResolveWorker(); err == nil {
		t.Error("a worker resolved without a launcher")
	}
}

func TestInvalidEmbeddedServeEnvironmentIsReported(t *testing.T) {
	replaced(t, &serveEnvironmentBytes, []byte("{"))
	if err := ApplyServeEnvironment(); err == nil {
		t.Error("an invalid serve environment was applied")
	}
}

func TestWorkerRefusedForDescriptorsKeepsNone(t *testing.T) {
	transport, _ := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	request := wireRequest(t, "GET")
	before := openFiles(t)
	withFreeFiles(t, 3, func() {
		if _, err := transport.RoundTrip(request); reasonOf(err) != "unavailable" {
			t.Errorf("a worker without its input: %v", err)
		}
	})
	if kept := stayedOpen(t, before); len(kept) != 0 {
		t.Errorf("descriptors stayed open: %q", kept)
	}
}

func TestAClosedAnswerKeepsNoTimer(t *testing.T) {
	transport, _ := newWorker(t, 0, head(200, "")+wireFrame('C', wireSuccess))
	response, err := transport.RoundTrip(wireRequest(t, "GET"))
	if err != nil {
		t.Fatal(err)
	}
	response.Body.Close()
	if response.Body.(*nativeBody).timer.Stop() {
		t.Error("the idle timer outlived its answer")
	}
}
