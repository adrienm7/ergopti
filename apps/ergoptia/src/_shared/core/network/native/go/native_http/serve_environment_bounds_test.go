// apps/ergoptia/src/_shared/core/network/native/go/native_http/serve_environment_bounds_test.go
package nativehttp

import (
	"os"
	"reflect"
	"testing"
)

func TestServeEnvironmentAdmitsExactlyThePublicNames(t *testing.T) {
	for payload, expected := range map[string]map[string]string{
		`{"schema_version":1,"serve_environment":{"OLLAMA_NO_CLOUD":"1","A9_B":"two words"}}`: {"OLLAMA_NO_CLOUD": "1", "A9_B": "two words"},
		`{"schema_version":1,"serve_environment":{"OLLAMA_KEEP_ALIVE":""}}`:                   {"OLLAMA_KEEP_ALIVE": ""},
		`{"schema_version":1,"serve_environment":{"9LEADING":"1"}}`:                           nil,
		`{"schema_version":1,"serve_environment":{"NAME=X":"1"}}`:                             nil,
		`{"schema_version":1,"serve_environment":{"NAME":"1\r"}}`:                             nil,
		`{"schema_version":1,"serve_environment":{"NAME":"1\u0000"}}`:                         nil,
		`{"schema_version":1,"serve_environment":{"NAME":"a\nb"}}`:                            nil,
		`not json`: nil,
	} {
		environment, err := serveEnvironment([]byte(payload))
		if !reflect.DeepEqual(environment, expected) || (err == nil) != (expected != nil) {
			t.Errorf("%s: got %v, %v", payload, environment, err)
		}
		if err != nil && reasonOf(err) != "protocol" {
			t.Errorf("%s: refused as %q", payload, reasonOf(err))
		}
	}
}

func TestApplyServeEnvironmentReportsWhatItCannotSet(t *testing.T) {
	original := serveEnvironmentBytes
	t.Cleanup(func() { serveEnvironmentBytes = original })
	t.Setenv("OLLAMA_NO_CLOUD", "0")
	serveEnvironmentBytes = []byte(`{"schema_version":3,"serve_environment":{"OLLAMA_NO_CLOUD":"1"}}`)
	if err := ApplyServeEnvironment(); reasonOf(err) != "protocol" || os.Getenv("OLLAMA_NO_CLOUD") != "0" {
		t.Fatalf("an invalid declaration was applied: %v", err)
	}
}

// reasonOf reads the closed reason of a native error, empty for any other one.
func reasonOf(err error) string {
	if native, ok := err.(*Error); ok {
		return native.Reason
	}
	return ""
}
