//go:build linux

package nativehttp

import (
	"crypto/tls"
	"encoding/pem"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func trustWith(t *testing.T, company string) (*tls.Config, error) {
	t.Helper()
	policy, err := nativeBootstrapPolicy()
	if err != nil {
		t.Fatal(err)
	}
	return bootstrapTLSConfig(nil, map[string]string{policy.TrustNames[0]: company})
}

// TestUnreadableSystemTrust is the child of the next test: a process reads the
// certificates of the system once.
func TestUnreadableSystemTrust(t *testing.T) {
	company := os.Getenv("ERGOPTI_TEST_SYSTEM_TRUST")
	if company == "" {
		t.Skip("child process")
	}
	if config, err := trustWith(t, company); config != nil || reasonOf(err) != "certificate" {
		t.Fatalf("a system without readable certificates was trusted: %v, %v", config, err)
	}
}

// A company certificate adds to those of the system. When those cannot be read, the
// refusal must be named: the company's own alone would refuse every other server.
func TestUnreadableSystemTrustIsNamed(t *testing.T) {
	folder := t.TempDir()
	company := filepath.Join(folder, "company.pem")
	server := httptest.NewTLSServer(nil)
	defer server.Close()
	content := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: server.Certificate().Raw})
	if err := os.WriteFile(company, content, 0o600); err != nil {
		t.Fatal(err)
	}
	// The company's file is a good one: only the system's can be refused below.
	if _, err := trustWith(t, company); err != nil {
		t.Fatal(err)
	}
	child := exec.Command(os.Args[0], "-test.v", "-test.run=^TestUnreadableSystemTrust$")
	child.Env = append(os.Environ(), "ERGOPTI_TEST_SYSTEM_TRUST="+company,
		// A folder in place of the file cannot be read, and the empty one holds nothing.
		"SSL_CERT_FILE="+folder, "SSL_CERT_DIR="+filepath.Join(folder, "none"))
	output, err := child.CombinedOutput()
	if err != nil || !strings.Contains(string(output), "--- PASS: TestUnreadableSystemTrust ") {
		t.Fatalf("%v\n%s", err, output)
	}
}
