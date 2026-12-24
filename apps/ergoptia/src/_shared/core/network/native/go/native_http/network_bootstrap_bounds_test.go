//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/network_bootstrap_bounds_test.go
package nativehttp

import (
	"crypto/hmac"
	"crypto/sha256"
	"crypto/tls"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"
)

// embedded replaces one embedded declaration for a test.
func embedded(t *testing.T, target *[]byte, from, to string) {
	t.Helper()
	original := *target
	t.Cleanup(func() { *target = original })
	changed := strings.Replace(string(original), from, to, 1)
	if changed == string(original) && from != to {
		t.Fatalf("the declaration holds no %q", from)
	}
	*target = []byte(changed)
}

func TestBootstrapPolicyRefusesEachIncompleteRule(t *testing.T) {
	bytes, session, payload, store := bootstrapLiteral()
	signed := signBootstrap(bytes, payload)
	const names = `["SSL_CERT_FILE", "SSL_CERT_DIR"]`
	for _, c := range []struct{ from, to string }{
		{`"schema_version": 1`, `"schema_version": 2`},
		{`"maximum_metadata_bytes": 1048576`, `"maximum_metadata_bytes": 0`},
		{`"maximum_metadata_bytes": 1048576`, `"maximum_metadata_bytes": -1`},
		{`_V1\n"`, `_V1"`}, {`"ERGOPTI_NATIVE_NETWORK_BOOTSTRAP_V1\n"`, `""`},
		{names, `["SSL_CERT_FILE"]`}, {names, `["A", "B", "C"]`}, {names, `["A", "A"]`}, {names, `["A", ""]`},
		{names, `["A", "B=C"]`}, {names, `["A", "B\u0000"]`}, {names, `["A", "B\r"]`}, {names, `["A", "B\n"]`},
		{`"maximum_certificate_bytes": 16777216`, `"maximum_certificate_bytes": 0`},
		{`"maximum_certificate_files": 1024`, `"maximum_certificate_files": 0`},
		{`"maximum_certificate_files": 1024`, `"maximum_certificate_files": 1024, "foreign": 1`},
	} {
		t.Run(c.to, func(t *testing.T) {
			embedded(t, &bootstrapPolicyBytes, c.from, c.to)
			policy, err := nativeBootstrapPolicy()
			if policy != nil || reasonOf(err) != "protocol" {
				t.Errorf("policy %+v, %v", policy, err)
			}
			if environment, err := nativeWorkerEnvironment(nil); environment != nil || reasonOf(err) != "protocol" {
				t.Errorf("a worker environment without a policy: %v", err)
			}
			if snapshot, err := decodeNetworkBootstrap(signed, bytes, session, store); snapshot != nil || reasonOf(err) != "protocol" {
				t.Errorf("a snapshot without a policy: %v", err)
			}
			if selected, err := bootstrapTLSConfig(&tls.Config{}, nil); selected != nil || reasonOf(err) != "protocol" {
				t.Errorf("a trust configuration without a policy: %v", err)
			}
		})
	}
	policy, err := nativeBootstrapPolicy()
	want := &bootstrapPolicy{1, 1048576, "ERGOPTI_NATIVE_NETWORK_BOOTSTRAP_V1\n", []string{"SSL_CERT_FILE", "SSL_CERT_DIR"}, 16777216, 1024}
	if err != nil || !reflect.DeepEqual(policy, want) {
		t.Errorf("policy %+v, %v", policy, err)
	}
	embedded(t, &bootstrapPolicyBytes, `"maximum_metadata_bytes": 1048576`, `"maximum_metadata_bytes": 1`)
	embedded(t, &bootstrapPolicyBytes, `"maximum_certificate_bytes": 16777216`, `"maximum_certificate_bytes": 1`)
	embedded(t, &bootstrapPolicyBytes, `"maximum_certificate_files": 1024`, `"maximum_certificate_files": 1`)
	if _, err := nativeBootstrapPolicy(); err != nil {
		t.Errorf("the smallest limits were refused: %v", err)
	}
}

func TestWorkerEnvironmentDropsEveryRouteAndForeignAnchor(t *testing.T) {
	dropped := []string{"http_proxy", "HTTP_PROXY", "https_proxy", "HTTPS_PROXY", "all_proxy", "ALL_PROXY", "no_proxy", "NO_PROXY", "SSL_CERT_FILE", "SSL_CERT_DIR"}
	for _, name := range dropped {
		t.Setenv(name, "inherited")
	}
	t.Setenv("ERGOPTI_TEST_KEPT", "a=b")
	environment, err := nativeWorkerEnvironment(map[string]string{"SSL_CERT_DIR": "", "SSL_CERT_FILE": "anchor", "https_proxy": "relay"})
	if err != nil {
		t.Fatal(err)
	}
	joined := "\n" + strings.Join(environment, "\n") + "\n"
	for _, name := range dropped {
		if strings.Contains(joined, "\n"+name+"=inherited\n") {
			t.Errorf("%s reached the worker", name)
		}
	}
	for _, pair := range []string{"ERGOPTI_TEST_KEPT=a=b", "SSL_CERT_FILE=anchor", "SSL_CERT_DIR="} {
		if !strings.Contains(joined, "\n"+pair+"\n") {
			t.Errorf("%s is missing", pair)
		}
	}
	if len(environment) != len(os.Environ())-len(dropped)+2 {
		t.Errorf("%d variables of %d", len(environment), len(os.Environ()))
	}
	embedded(t, &bootstrapProxyBytes, "{", "[")
	if environment, err := nativeWorkerEnvironment(nil); environment != nil || reasonOf(err) != "protocol" {
		t.Errorf("a malformed route policy: %v", err)
	}
}

// signedPayload signs any payload with the key a session names.
func signedPayload(sessionBytes, key, payload []byte) []byte {
	sha := sha256Hex(sessionBytes)
	proof := hmac.New(sha256.New, key)
	proof.Write([]byte("ERGOPTI_NATIVE_NETWORK_BOOTSTRAP_V1\n" + sha + "\n"))
	proof.Write(payload)
	data, _ := json.Marshal(bootstrapEnvelope{Version: 1, SessionSHA256: sha, Payload: base64.StdEncoding.EncodeToString(payload), MAC: hex.EncodeToString(proof.Sum(nil))})
	return data
}

func bootstrapText(environment, store, idle string) string {
	return `{"environment":` + environment + `,"store":` + store + `,"idle_timeout_ms":` + idle + `}`
}

func TestBootstrapPayloadBounds(t *testing.T) {
	bytes, session, _, public := bootstrapLiteral()
	const store = `{"mode":"environment","value":"../outside models","cwd":"/original/work"}`
	value := func(size int) string { return `[["https_proxy","` + strings.Repeat("x", size) + `"]]` }
	for _, c := range []struct {
		name, payload string
		accepted      bool
	}{
		{"no variable", bootstrapText(`[]`, store, "1"), true},
		{"each kind of name", bootstrapText(`[["ALL_PROXY","a"],["NO_PROXY","b"],["SSL_CERT_DIR","c"]]`, store, "1"), true},
		{"longest idle", bootstrapText(`[]`, store, "9223372036854"), true},
		{"idle overflow", bootstrapText(`[]`, store, "9223372036855"), false},
		{"no idle", bootstrapText(`[]`, store, "0"), false},
		{"negative idle", bootstrapText(`[]`, store, "-1"), false},
		{"largest value", bootstrapText(value(65536), store, "1"), true},
		{"value too large", bootstrapText(value(65537), store, "1"), false},
		{"name alone", bootstrapText(`[["https_proxy"]]`, store, "1"), false},
		{"three parts", bootstrapText(`[["https_proxy","a","b"]]`, store, "1"), false},
		{"foreign name", bootstrapText(`[["PATH","a"]]`, store, "1"), false},
		{"zero byte", bootstrapText(`[["https_proxy","a\u0000"]]`, store, "1"), false},
		{"repeated name", bootstrapText(`[["https_proxy","a"],["https_proxy","a"]]`, store, "1"), false},
		{"numeric value", bootstrapText(`[["https_proxy",1]]`, store, "1"), false},
		{"invalid text", bootstrapText(`[["https_proxy","`+"\xff"+`"]]`, store, "1"), false},
		{"store with another field", bootstrapText(`[]`, strings.Replace(store, "{", `{"foreign":1,`, 1), "1"), false},
		{"store with a typed error", bootstrapText(`[]`, strings.Replace(store, `"environment"`, `1`, 1), "1"), false},
	} {
		snapshot, err := decodeNetworkBootstrap(signBootstrap(bytes, []byte(c.payload)), bytes, session, public)
		if (snapshot != nil) != c.accepted || (err == nil) != c.accepted || err != nil && reasonOf(err) != "protocol" {
			t.Errorf("%s: accepted=%v, %v", c.name, snapshot != nil, err)
		}
	}
	snapshot, err := decodeNetworkBootstrap(signBootstrap(bytes, []byte(bootstrapText(`[["ALL_PROXY","a"],["no_proxy","b"]]`, store, "1500"))), bytes, session, public)
	if err != nil || snapshot.idle != 1500*time.Millisecond || snapshot.policy == nil || snapshot.trust == nil ||
		!reflect.DeepEqual(snapshot.copyEnvironment(), map[string]string{"ALL_PROXY": "a", "no_proxy": "b"}) {
		t.Errorf("snapshot %+v, %v", snapshot, err)
	}
}

func TestBootstrapStoreMustBeTheDaemonsOwnAndWhole(t *testing.T) {
	bytes, session, _, _ := bootstrapLiteral()
	for _, c := range []struct {
		store    bootstrapStore
		accepted bool
	}{
		{bootstrapStore{"default", "", "/work"}, true},
		{bootstrapStore{"environment", "models", "/"}, true},
		{bootstrapStore{"default", "models", "/work"}, false},
		{bootstrapStore{"environment", "", "/work"}, false},
		{bootstrapStore{"migrated", "models", "/work"}, false},
		{bootstrapStore{"", "", "/work"}, false},
		{bootstrapStore{"environment", "mod\x00els", "/work"}, false},
		{bootstrapStore{"environment", "models", "work"}, false},
		{bootstrapStore{"environment", "models", ""}, false},
		{bootstrapStore{"environment", "models", "/work/../home"}, false},
		{bootstrapStore{"environment", "models", "/work/"}, false},
		{bootstrapStore{"environment", "models", "/wo\x00rk"}, false},
	} {
		encoded, _ := json.Marshal(c.store)
		data := signBootstrap(bytes, []byte(bootstrapText(`[]`, string(encoded), "1")))
		if snapshot, err := decodeNetworkBootstrap(data, bytes, session, c.store); (snapshot != nil) != c.accepted || !c.accepted && reasonOf(err) != "protocol" {
			t.Errorf("%+v: %v", c.store, err)
		}
	}
}

func TestBootstrapEnvelopeBindsItsSessionKeyAndSize(t *testing.T) {
	bytes, session, payload, store := bootstrapLiteral()
	data := signBootstrap(bytes, payload)
	refused := func(name string, data, sessionBytes []byte, session *Session) {
		t.Helper()
		if snapshot, err := decodeNetworkBootstrap(data, sessionBytes, session, store); snapshot != nil || reasonOf(err) != "protocol" {
			t.Errorf("%s: %v", name, err)
		}
	}
	replaced := func(from, to string) []byte { return []byte(strings.Replace(string(data), from, to, 1)) }
	var envelope bootstrapEnvelope
	json.Unmarshal(data, &envelope)
	refused("no session", data, bytes, nil)
	refused("another version", replaced(`"version":1`, `"version":2`), bytes, session)
	refused("uppercase proof", replaced(envelope.MAC, strings.ToUpper(envelope.MAC)), bytes, session)
	refused("uppercase digest", replaced(envelope.SessionSHA256, strings.ToUpper(envelope.SessionSHA256)), bytes, session)
	refused("short proof", replaced(envelope.MAC, envelope.MAC[:62]), bytes, session)
	refused("raw text payload", replaced(envelope.Payload, "%%"), bytes, session)
	refused("invalid text", append([]byte("\xff"), data...), bytes, session)
	other := *session
	other.Inode = "3"
	refused("another daemon", data, bytes, &other)
	for name, token := range map[string]string{"short key": "01", "long key": strings.Repeat("01", 33)} {
		weak := *session
		weak.Token = token
		encoded, _ := json.Marshal(weak)
		key, _ := hex.DecodeString(token)
		refused(name, signedPayload(encoded, key, payload), encoded, &weak)
	}
	extra := append([]byte(strings.TrimSuffix(string(bytes), "}")), `,"foreign":1}`...)
	refused("session with another field", signBootstrap(extra, payload), extra, session)

	t.Run("largest", func(t *testing.T) {
		embedded(t, &bootstrapPolicyBytes, `"maximum_metadata_bytes": 1048576`, `"maximum_metadata_bytes": `+strconv.Itoa(len(data)))
		if _, err := decodeNetworkBootstrap(data, bytes, session, store); err != nil {
			t.Errorf("the largest envelope was refused: %v", err)
		}
	})
	t.Run("too large", func(t *testing.T) {
		embedded(t, &bootstrapPolicyBytes, `"maximum_metadata_bytes": 1048576`, `"maximum_metadata_bytes": `+strconv.Itoa(len(data)-1))
		refused("one byte more", data, bytes, session)
	})
}

func TestBootstrapNeedsTheWholeRoutePolicy(t *testing.T) {
	bytes, session, payload, store := bootstrapLiteral()
	data := signBootstrap(bytes, payload)
	for _, c := range []struct{ from, to string }{
		{`"system_lookup_environment_exclusions"`, `"renamed"`}, {`"environment_bypass_precedence"`, `"renamed"`},
		{`"max_proxy_bytes": 65536`, `"max_proxy_bytes": 0`}, {`"max_proxy_bytes": 65536`, `"max_proxy_bytes": -1`},
		{`"max_proxy_bytes": 65536`, `"max_proxy_bytes": "65536"`}, {`"schema_version": 1`, `"schema_version": 2`},
	} {
		t.Run(c.to, func(t *testing.T) {
			embedded(t, &bootstrapProxyBytes, c.from, c.to)
			if snapshot, err := decodeNetworkBootstrap(data, bytes, session, store); snapshot != nil || reasonOf(err) != "protocol" {
				t.Errorf("%s: %v", c.to, err)
			}
		})
	}
	t.Run("smallest value bound", func(t *testing.T) {
		embedded(t, &bootstrapProxyBytes, `"max_proxy_bytes": 65536`, `"max_proxy_bytes": 1`)
		one := strings.Replace(string(payload), "http://user:private-value@relay.example:8080", "x", 1)
		if _, err := decodeNetworkBootstrap(signBootstrap(bytes, []byte(one)), bytes, session, store); err != nil {
			t.Errorf("a one-byte value was refused: %v", err)
		}
	})
}

// anchorPEM is one real certificate in PEM text.
func anchorPEM(t *testing.T, headers map[string]string, kind string) string {
	t.Helper()
	server := httptest.NewTLSServer(http.NotFoundHandler())
	defer server.Close()
	return string(pem.EncodeToMemory(&pem.Block{Type: kind, Headers: headers, Bytes: server.Certificate().Raw}))
}

// anchorFolder writes files and returns their folder; a trailing slash makes a folder.
func anchorFolder(t *testing.T, contents map[string]string) string {
	t.Helper()
	folder := t.TempDir()
	for name, content := range contents {
		path := filepath.Join(folder, name)
		var err error
		if strings.HasSuffix(name, "/") {
			err = os.Mkdir(path, 0o700)
		} else {
			err = os.WriteFile(path, []byte(content), 0o600)
		}
		if err != nil {
			t.Fatal(err)
		}
	}
	return folder
}

func TestExtraAnchorsAreReadWholeOrNotAtAll(t *testing.T) {
	anchor := anchorPEM(t, nil, "CERTIFICATE")
	one := anchorFolder(t, map[string]string{"a.pem": anchor})
	file := filepath.Join(one, "a.pem")
	for name, c := range map[string]struct {
		file, folders string
		accepted      bool
	}{
		"file":               {file, "", true},
		"folder":             {"", one, true},
		"file and folder":    {file, one, true},
		"two folders":        {"", one + ":" + one, true},
		"spaced copies":      {filepath.Join(anchorFolder(t, map[string]string{"a": "\n " + anchor + "\n\n" + anchor + " \n"}), "a"), "", true},
		"folder in a folder": {"", anchorFolder(t, map[string]string{"a.pem": anchor, "sub/": ""}), true},
		"missing file":       {file + ".missing", "", false},
		"missing folder":     {"", one + "/missing", false},
		"folder as a file":   {one, "", false},
		"empty file":         {filepath.Join(anchorFolder(t, map[string]string{"a": ""}), "a"), "", false},
		"blank file":         {filepath.Join(anchorFolder(t, map[string]string{"a": " \n"}), "a"), "", false},
		"text after":         {filepath.Join(anchorFolder(t, map[string]string{"a": anchor + "text"}), "a"), "", false},
		"with a header":      {filepath.Join(anchorFolder(t, map[string]string{"a": anchorPEM(t, map[string]string{"Proc-Type": "4"}, "CERTIFICATE")}), "a"), "", false},
		"another type":       {filepath.Join(anchorFolder(t, map[string]string{"a": anchorPEM(t, nil, "TRUSTED CERTIFICATE")}), "a"), "", false},
		"not a certificate":  {filepath.Join(anchorFolder(t, map[string]string{"a": "-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n"}), "a"), "", false},
		"cut short":          {filepath.Join(anchorFolder(t, map[string]string{"a": anchor[:len(anchor)-10]}), "a"), "", false},
		"empty folder":       {"", t.TempDir(), false},
		"one bad file":       {"", anchorFolder(t, map[string]string{"a.pem": anchor, "b.pem": "text"}), false},
		"good then bad":      {file, anchorFolder(t, map[string]string{"b.pem": "text"}), false},
	} {
		original := &tls.Config{ServerName: "kept.example"}
		selected, err := bootstrapTLSConfig(original, map[string]string{"SSL_CERT_FILE": c.file, "SSL_CERT_DIR": c.folders})
		if (selected != nil) != c.accepted || !c.accepted && reasonOf(err) != "certificate" {
			t.Errorf("%s: %v", name, err)
		}
		if selected != nil && (selected.ServerName != "kept.example" || selected.RootCAs == nil || original.RootCAs != nil) {
			t.Errorf("%s: the caller's configuration changed", name)
		}
	}
	original := &tls.Config{}
	for _, environment := range []map[string]string{nil, {"SSL_CERT_FILE": "", "SSL_CERT_DIR": ""}} {
		if selected, err := bootstrapTLSConfig(original, environment); selected != original || err != nil {
			t.Errorf("no extra anchor changed the configuration: %v", err)
		}
	}
}

func TestExtraAnchorLimitsCountEveryFile(t *testing.T) {
	anchor := anchorPEM(t, nil, "CERTIFICATE")
	three := anchorFolder(t, map[string]string{"a": anchor, "b": anchor, "c": anchor})
	mixed := anchorFolder(t, map[string]string{"a": anchor, "sub/": ""})
	file := filepath.Join(three, "a")
	for _, c := range []struct {
		name          string
		files, bytes  int
		file, folders string
		accepted      bool
	}{
		{"as many files", 3, 1 << 24, "", three, true},
		{"one file more", 2, 1 << 24, "", three, false},
		{"file and folder", 4, 1 << 24, file, three, true},
		{"file and one folder more", 3, 1 << 24, file, three, false},
		{"folders count as entries", 1, 1 << 24, "", mixed, false},
		{"second folder", 5, 1 << 24, "", three + ":" + three, false},
		{"as many bytes", 9, 3 * len(anchor), "", three, true},
		{"one byte more", 9, 3*len(anchor) - 1, "", three, false},
		{"one file alone", 1, len(anchor), file, "", true},
		{"one file too large", 1, len(anchor) - 1, file, "", false},
	} {
		t.Run(c.name, func(t *testing.T) {
			embedded(t, &bootstrapPolicyBytes, `"maximum_certificate_files": 1024`, `"maximum_certificate_files": `+strconv.Itoa(c.files))
			embedded(t, &bootstrapPolicyBytes, `"maximum_certificate_bytes": 16777216`, `"maximum_certificate_bytes": `+strconv.Itoa(c.bytes))
			selected, err := bootstrapTLSConfig(nil, map[string]string{"SSL_CERT_FILE": c.file, "SSL_CERT_DIR": c.folders})
			if (selected != nil) != c.accepted || !c.accepted && reasonOf(err) != "certificate" {
				t.Errorf("accepted=%v, %v", selected != nil, err)
			}
		})
	}
}
