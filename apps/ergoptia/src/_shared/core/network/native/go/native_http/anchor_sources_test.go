//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/anchor_sources_test.go
package nativehttp

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/pem"
	"io"
	"math/big"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"syscall"
	"testing"
	"time"
)

// newAnchor is a fresh certificate that signs itself, with its PEM text.
func newAnchor(t *testing.T, name string) (*x509.Certificate, string) {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	template := &x509.Certificate{SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: name},
		NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour), IsCA: true, BasicConstraintsValid: true}
	content, err := x509.CreateCertificate(rand.Reader, template, template, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	certificate, err := x509.ParseCertificate(content)
	if err != nil {
		t.Fatal(err)
	}
	return certificate, string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: content}))
}

func TestExtraAnchorsAugmentTheCallersOwn(t *testing.T) {
	own, ownText := newAnchor(t, "own anchor")
	extra, extraText := newAnchor(t, "extra anchor")
	folder := anchorFolder(t, map[string]string{"own.pem": ownText, "extra.pem": extraText})
	first, err := bootstrapTLSConfig(nil, map[string]string{"SSL_CERT_FILE": filepath.Join(folder, "own.pem")})
	if err != nil {
		t.Fatal(err)
	}
	before := first.RootCAs.Clone()
	second, err := bootstrapTLSConfig(first, map[string]string{"SSL_CERT_FILE": filepath.Join(folder, "extra.pem")})
	if err != nil {
		t.Fatal(err)
	}
	if !first.RootCAs.Equal(before) {
		t.Error("the caller's own anchors changed")
	}
	for name, certificate := range map[string]*x509.Certificate{"own": own, "extra": extra} {
		if _, err := certificate.Verify(x509.VerifyOptions{Roots: second.RootCAs}); err != nil {
			t.Errorf("the %s anchor is missing: %v", name, err)
		}
	}
}

func TestAnchorsComeFromRegularFilesOnly(t *testing.T) {
	path := filepath.Join(t.TempDir(), "anchor.pem")
	if err := syscall.Mkfifo(path, 0o600); err != nil {
		t.Fatal(err)
	}
	pipe, err := os.OpenFile(path, os.O_RDWR, 0)
	if err != nil {
		t.Fatal(err)
	}
	_, text := newAnchor(t, "piped anchor")
	io.WriteString(pipe, text)
	// A reader that ignores the file's kind reads the anchor, then this end.
	time.AfterFunc(2*time.Second, func() { pipe.Close() })
	if selected, err := bootstrapTLSConfig(nil, map[string]string{"SSL_CERT_FILE": path}); selected != nil || reasonOf(err) != "certificate" {
		t.Errorf("a pipe gave an anchor: %v", err)
	}
}

// TestAnchorsWithoutSystemTrust is the child of the next test: a process reads
// the system roots once.
func TestAnchorsWithoutSystemTrust(t *testing.T) {
	path := os.Getenv("ERGOPTI_TEST_ANCHOR")
	if path == "" {
		t.Skip("child process")
	}
	if selected, err := bootstrapTLSConfig(nil, map[string]string{"SSL_CERT_FILE": path}); selected != nil || reasonOf(err) != "certificate" {
		t.Errorf("unreadable system roots were ignored: %v", err)
	}
}

func TestUnreadableSystemRootsAreRefused(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("only Linux reads its roots from files the environment names")
	}
	_, text := newAnchor(t, "extra anchor")
	path := filepath.Join(anchorFolder(t, map[string]string{"a.pem": text}), "a.pem")
	unreadable := path + "/missing"
	child := exec.Command(os.Args[0], "-test.run=^TestAnchorsWithoutSystemTrust$")
	child.Env = append(os.Environ(), "ERGOPTI_TEST_ANCHOR="+path, "SSL_CERT_FILE="+unreadable, "SSL_CERT_DIR="+unreadable)
	if output, err := child.CombinedOutput(); err != nil {
		t.Errorf("%v\n%s", err, output)
	}
}
