//go:build !darwin && !linux

package nativehttp

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
)

// No certificate file is trusted here, not even one that can be read.
func TestCertificateFilesAreUnavailable(t *testing.T) {
	path := filepath.Join(t.TempDir(), "anchors.pem")
	if err := os.WriteFile(path, []byte("anchors"), 0o600); err != nil {
		t.Fatal(err)
	}
	file, err := openCertificateFile(path)
	var refusal *Error
	if file != nil || !errors.As(err, &refusal) || refusal.Reason != "unavailable" {
		t.Errorf("%v, %v", file, err)
	}
}
