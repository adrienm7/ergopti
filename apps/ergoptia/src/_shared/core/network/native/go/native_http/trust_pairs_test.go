//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/trust_pairs_test.go
package nativehttp

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// One unusable anchor refuses the whole trust, whatever good ones stand beside it.
func TestOneUnusableAnchorRefusesTheGoodOnes(t *testing.T) {
	_, good := newAnchor(t, "good anchor")
	headed := strings.Replace(good, "-----BEGIN CERTIFICATE-----\n", "-----BEGIN CERTIFICATE-----\nProc-Type: 4\n\n", 1)
	for name, content := range map[string]string{
		"blank": " \n", "text": "text", "headed": headed, "another type": strings.ReplaceAll(good, "CERTIFICATE", "TRUSTED CERTIFICATE"),
		"cut short": good[:len(good)-10], "not a certificate": "-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n",
		"good, then text": good + "text",
	} {
		folder := anchorFolder(t, map[string]string{"a.pem": good, "b.pem": content})
		alone := anchorFolder(t, map[string]string{"a.pem": good})
		for _, environment := range []map[string]string{
			{"SSL_CERT_DIR": folder},
			{"SSL_CERT_FILE": filepath.Join(folder, "b.pem"), "SSL_CERT_DIR": alone},
			{"SSL_CERT_FILE": filepath.Join(folder, "a.pem"), "SSL_CERT_DIR": folder},
		} {
			if selected, err := bootstrapTLSConfig(nil, environment); selected != nil || reasonOf(err) != "certificate" {
				t.Errorf("%s: %v", name, err)
			}
		}
	}
	folder := anchorFolder(t, map[string]string{"a.pem": good, "sub/": ""})
	if err := os.Symlink(filepath.Join(folder, "missing"), filepath.Join(folder, "b.pem")); err != nil {
		t.Fatal(err)
	}
	for name, environment := range map[string]map[string]string{
		"dangling link":  {"SSL_CERT_DIR": folder},
		"empty name":     {"SSL_CERT_DIR": anchorFolder(t, map[string]string{"a.pem": good}) + ":"},
		"folder as file": {"SSL_CERT_FILE": filepath.Join(folder, "sub"), "SSL_CERT_DIR": anchorFolder(t, map[string]string{"a.pem": good})},
	} {
		if selected, err := bootstrapTLSConfig(nil, environment); selected != nil || reasonOf(err) != "certificate" {
			t.Errorf("%s: %v", name, err)
		}
	}
}

func TestAnchorFilesAreBoundedReadWholeAndClosed(t *testing.T) {
	_, good := newAnchor(t, "good anchor")
	padded := filepath.Join(anchorFolder(t, map[string]string{"a.pem": good + strings.Repeat(" ", 10)}), "a.pem")
	refused := anchorFolder(t, map[string]string{"a.pem": good, "b.pem": "text"})
	before := openFiles(t)
	for limit, accepted := range map[int]bool{len(good) + 10: true, len(good) + 9: false, len(good): false} {
		t.Run(name(accepted), func(t *testing.T) {
			setLimit(t, limit)
			selected, err := bootstrapTLSConfig(nil, map[string]string{"SSL_CERT_FILE": padded})
			if (selected != nil) != accepted || !accepted && reasonOf(err) != "certificate" {
				t.Errorf("%d bytes for %d: %v", limit, len(good)+10, err)
			}
		})
	}
	bootstrapTLSConfig(nil, map[string]string{"SSL_CERT_DIR": refused})
	if after := openFiles(t); after != before {
		t.Errorf("%d anchor files stayed open", after-before)
	}
	original := readWhole
	defer func() { readWhole = original }()
	readWhole = func(source io.Reader) ([]byte, error) {
		data, _ := io.ReadAll(source)
		return data, errors.New("input/output error")
	}
	if selected, err := bootstrapTLSConfig(nil, map[string]string{"SSL_CERT_FILE": padded}); selected != nil || reasonOf(err) != "certificate" {
		t.Errorf("an anchor read in part was admitted: %v", err)
	}
}

func name(accepted bool) string {
	if accepted {
		return "fits"
	}
	return "too large"
}

func setLimit(t *testing.T, bytes int) {
	t.Helper()
	changePolicy(t, &bootstrapPolicyBytes, "maximum_certificate_bytes", bytes)
}

// changePolicy replaces one field of an embedded declaration for a test.
func changePolicy(t *testing.T, target *[]byte, field string, value any) {
	t.Helper()
	original := *target
	t.Cleanup(func() { *target = original })
	var policy map[string]any
	if err := json.Unmarshal(original, &policy); err != nil {
		t.Fatal(err)
	}
	if _, known := policy[field]; !known {
		t.Fatalf("no field %s", field)
	}
	policy[field] = value
	changed, err := json.Marshal(policy)
	if err != nil {
		t.Fatal(err)
	}
	*target = changed
}

func TestWorkerEnvironmentAddsNoAbsentAnchor(t *testing.T) {
	environment, err := nativeWorkerEnvironment(nil)
	if err != nil {
		t.Fatal(err)
	}
	for _, pair := range environment {
		if strings.HasPrefix(pair, "SSL_CERT_") {
			t.Errorf("the worker received %q", pair)
		}
	}
}

func TestSnapshotNeedsEachRouteListEvenWithoutAVariable(t *testing.T) {
	bytes, session, _, public := bootstrapLiteral()
	const store = `{"mode":"environment","value":"../outside models","cwd":"/original/work"}`
	data := signBootstrap(bytes, []byte(bootstrapText(`[]`, store, "1")))
	for index, c := range []struct {
		field    string
		value    any
		accepted bool
	}{
		{"system_lookup_environment_exclusions", []string{}, false},
		{"system_lookup_environment_exclusions", []any{"https_proxy", 1}, false},
		{"system_lookup_environment_exclusions", []string{"https_proxy"}, true},
		{"environment_bypass_precedence", []string{}, false},
		{"environment_bypass_precedence", []string{"no_proxy"}, true},
		{"max_proxy_bytes", 0, false},
		{"max_proxy_bytes", 1, true},
	} {
		t.Run(c.field, func(t *testing.T) {
			changePolicy(t, &bootstrapProxyBytes, c.field, c.value)
			snapshot, err := decodeNetworkBootstrap(data, bytes, session, public)
			if (snapshot != nil) != c.accepted || (err == nil) != c.accepted || err != nil && reasonOf(err) != "protocol" {
				t.Errorf("case %d: %+v, %v", index, snapshot, err)
			}
		})
	}
	forged := []byte(string(signBootstrap(bytes, []byte(bootstrapText(`[]`, store, "2")))))
	var first, second bootstrapEnvelope
	if json.Unmarshal(data, &first) != nil || json.Unmarshal(forged, &second) != nil {
		t.Fatal("the fixture is no envelope")
	}
	second.MAC = first.MAC
	forged, _ = json.Marshal(second)
	if snapshot, err := decodeNetworkBootstrap(forged, bytes, session, public); snapshot != nil || reasonOf(err) != "protocol" || err == nil {
		t.Errorf("a proof of other bytes: %+v, %v", snapshot, err)
	}
}

func TestPrivateFilesMustBePrivateBeforeTheyAreRead(t *testing.T) {
	original := readWhole
	defer func() { readWhole = original }()
	for name, c := range map[string]struct{ loosen, tighten func(*privateBootstrap) error }{
		"folder": {func(p *privateBootstrap) error { return os.Chmod(p.folder, 0o755) }, func(p *privateBootstrap) error { return os.Chmod(p.folder, 0o700) }},
		"file":   {func(p *privateBootstrap) error { return os.Chmod(p.session, 0o644) }, func(p *privateBootstrap) error { return os.Chmod(p.session, 0o600) }},
	} {
		files := newPrivateBootstrap(t)
		if err := c.loosen(files); err != nil {
			t.Fatal(err)
		}
		readWhole = func(source io.Reader) ([]byte, error) {
			c.tighten(files)
			return io.ReadAll(source)
		}
		if snapshot, err := readBootstrapFiles(files.network, files.device, files.inode, files.session, files.admitted, files.store); snapshot != nil || reasonOf(err) != "protocol" {
			t.Errorf("a %s open to others before the read was admitted: %v", name, err)
		}
	}
	readWhole = original
	files := newPrivateBootstrap(t)
	if _, err := readBootstrapFiles(files.network, files.device, "0"+files.inode, files.session, files.admitted, files.store); reasonOf(err) != "protocol" {
		t.Errorf("a padded inode: %v", err)
	}
}

func TestServeEnvironmentIsAppliedWhole(t *testing.T) {
	names := map[string]string{"ERGOPTI_TEST_ONE": "1", "ERGOPTI_TEST_TWO": "2", "ERGOPTI_TEST_THREE": "3"}
	for name := range names {
		t.Setenv(name, "")
	}
	changePolicy(t, &serveEnvironmentBytes, "serve_environment", names)
	if err := ApplyServeEnvironment(); err != nil {
		t.Fatal(err)
	}
	for name, value := range names {
		if os.Getenv(name) != value {
			t.Errorf("%s=%q", name, os.Getenv(name))
		}
	}
}

func TestTypedStageRefusalIsNotAVerdict(t *testing.T) {
	payload := `{"version":1,"success":"no","reason":"unavailable","native_refusal_stage":"native_policy_load"}`
	var native *Error
	err := newBody(t, context.Background(), "", "exit 0").terminal([]byte(payload))
	if !errors.As(err, &native) || native.Reason != "protocol" || native.NativeFailureStage != "" {
		t.Errorf("%+v", native)
	}
}
