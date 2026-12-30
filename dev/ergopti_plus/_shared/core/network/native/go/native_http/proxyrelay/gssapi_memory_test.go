//go:build cgo && linux

package proxyrelay

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// bigGSS answers every leg with a large token and never ends its exchange. It
// refuses the large names, and any leg whose challenge starts with "fail".
const bigGSS = `
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
typedef struct { size_t length; void *value; } buffer;
static char token[65536];
uint32_t gss_import_name(uint32_t *minor, buffer *name, void *type, void **result) { *result = NULL; return name->length > 1000 ? 0x20000 : 0; }
uint32_t gss_init_sec_context(uint32_t *minor, void *credential, void **context, void *name, void *mechanism,
	uint32_t flags, uint32_t lifetime, void *bindings, buffer *input, void **actual, buffer *output, uint32_t *granted, uint32_t *left) {
	memset(token, 'x', sizeof token);
	output->value = token;
	output->length = sizeof token;
	return input && !memcmp(input->value, "fail", 4) ? 0xd0000 : 1;
}
uint32_t gss_release_buffer(uint32_t *minor, buffer *output) { return 0; }
uint32_t gss_delete_sec_context(uint32_t *minor, void **context, void *token) { return 0; }
uint32_t gss_release_name(uint32_t *minor, void **name) { return 0; }
`

func residentMegabytes(t *testing.T) int {
	t.Helper()
	content, err := os.ReadFile("/proc/self/statm")
	if err != nil {
		t.Fatal(err)
	}
	pages, err := strconv.Atoi(strings.Fields(string(content))[1])
	if err != nil {
		t.Fatal(err)
	}
	return pages * os.Getpagesize() >> 20
}

// TestGSSMemory is the child of the next test.
func TestGSSMemory(t *testing.T) {
	if os.Getenv("ERGOPTI_TEST_GSS_MEMORY") == "" {
		t.Skip("child process")
	}
	large := strings.Repeat("a", 65536)
	security, err := newGSSContext("proxy.example")
	if err != nil {
		t.Fatal(err)
	}
	defer security.Close()
	for name, leg := range map[string]func(){
		"names": func() {
			if _, err := newGSSContext(large); errors.Unwrap(err) == nil || errors.Unwrap(err).Error() != "gss-api name refused" {
				t.Fatalf("a refused name: %v", errors.Unwrap(err))
			}
		},
		"challenges": func() {
			if _, err := security.Step([]byte("fail" + large)); errors.Unwrap(err) == nil || errors.Unwrap(err).Error() != "gss-api init refused" {
				t.Fatalf("a refused leg: %v", errors.Unwrap(err))
			}
		},
		"tokens": func() {
			if token, err := security.Step(nil); len(token) != 65536 || err != nil {
				t.Fatalf("a large leg: %d bytes, %v", len(token), err)
			}
		},
	} {
		leg()
		before := residentMegabytes(t)
		for range 5000 {
			leg()
		}
		if grown := residentMegabytes(t) - before; grown > 150 {
			t.Errorf("5000 %s of 64 KB kept %d MB", name, grown)
		}
	}
}

func TestGSSKeepsNoMemory(t *testing.T) {
	compiler, err := exec.LookPath("cc")
	if err != nil {
		t.Skip("no C compiler on this host")
	}
	folder := t.TempDir()
	source := filepath.Join(folder, "gss.c")
	if err := os.WriteFile(source, []byte(bigGSS), 0o600); err != nil {
		t.Fatal(err)
	}
	if output, err := exec.Command(compiler, "-w", "-shared", "-fPIC", "-o", filepath.Join(folder, "libgssapi_krb5.so.2"), source).CombinedOutput(); err != nil {
		t.Fatalf("%v\n%s", err, output)
	}
	child := exec.Command(os.Args[0], "-test.v", "-test.run=^TestGSSMemory$")
	child.Env = append(os.Environ(), "LD_LIBRARY_PATH="+folder, "ERGOPTI_TEST_GSS_MEMORY=1")
	if output, err := child.CombinedOutput(); err != nil || !strings.Contains(string(output), "--- PASS: TestGSSMemory") {
		t.Errorf("%v\n%s", err, output)
	}
}

// TestGSSWithoutALibrary is the child of the next test.
func TestGSSWithoutALibrary(t *testing.T) {
	if os.Getenv("ERGOPTI_TEST_GSS_BROKEN") == "" {
		t.Skip("child process")
	}
	if _, err := newGSSContext("proxy.example"); ReasonOf(err) != RefusalSignInUnavailable || errors.Unwrap(err) == nil || errors.Unwrap(err).Error() != "gss-api library unavailable" {
		t.Errorf("%v: %v", err, errors.Unwrap(err))
	}
}

func TestMissingGSSLibraryIsNamed(t *testing.T) {
	folder := t.TempDir()
	// Both names the relay looks for are there, and neither is a library.
	for _, name := range []string{"libgssapi_krb5.so.2", "libgssapi.so.3"} {
		if err := os.WriteFile(filepath.Join(folder, name), []byte("not a library, but long enough to be read as one"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	child := exec.Command(os.Args[0], "-test.run=^TestGSSWithoutALibrary$")
	child.Env = append(os.Environ(), "LD_LIBRARY_PATH="+folder, "ERGOPTI_TEST_GSS_BROKEN=1")
	if output, err := child.CombinedOutput(); err != nil {
		t.Errorf("%v\n%s", err, output)
	}
}
