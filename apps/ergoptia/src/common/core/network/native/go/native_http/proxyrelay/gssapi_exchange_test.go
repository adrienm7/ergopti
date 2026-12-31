//go:build cgo && linux

package proxyrelay

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// fakeGSS is a GSS-API library that answers by its input and records its calls.
const fakeGSS = `
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { size_t length; void *value; } buffer;
static void note(const char *what, const void *text, size_t length) {
	FILE *log = fopen(getenv("ERGOPTI_TEST_GSS_LOG"), "a");
	fprintf(log, "%s %.*s\n", what, (int)length, (const char *)text);
	fclose(log);
}
uint32_t gss_import_name(uint32_t *minor, buffer *name, void *type, void **result) {
	note("name", name->value, name->length);
	*result = strdup("name");
	return strstr(name->value, "refused") ? 0x20000 : strstr(name->value, "called") ? 0x1000000 : 1;
}
uint32_t gss_init_sec_context(uint32_t *minor, void *credential, void **context, void *name, void *mechanism,
	uint32_t flags, uint32_t lifetime, void *bindings, buffer *input, void **actual, buffer *output, uint32_t *granted, uint32_t *left) {
	note("step", input ? input->value : "none", input ? input->length : 4);
	if (!*context) *context = strdup("context");
	int failed = input && !memcmp(input->value, "fail", 4), silent = input && !memcmp(input->value, "mute", 4);
	output->value = silent ? NULL : strdup(input ? "second" : "first");
	output->length = silent ? 0 : strlen(output->value);
	return failed ? 0xd0000 : input ? 0 : 1;
}
uint32_t gss_release_buffer(uint32_t *minor, buffer *output) { free(output->value); return 0; }
uint32_t gss_delete_sec_context(uint32_t *minor, void **context, void *token) {
	note("delete", *context, 7); free(*context); *context = NULL; return 0;
}
#ifndef INCOMPLETE
uint32_t gss_release_name(uint32_t *minor, void **name) { note("release", *name, 4); free(*name); *name = NULL; return 0; }
#endif
`

// TestGSSExchange is the child of the next test: the library is chosen when a
// process starts.
func TestGSSExchange(t *testing.T) {
	switch os.Getenv("ERGOPTI_TEST_GSS") {
	case "":
		t.Skip("child process")
	case "incomplete":
		if security, err := newGSSContext("proxy.example"); security != nil || ReasonOf(err) != RefusalSignInUnavailable {
			t.Errorf("an incomplete library: %v, %v", security, err)
		}
		return
	}
	for _, host := range []string{"refused.example", "called.example"} {
		if security, err := newGSSContext(host); security != nil || err == nil || ReasonOf(err) != RefusalSignInUnavailable {
			t.Errorf("%s: %v, %v", host, security, err)
		}
	}
	security, err := DefaultAuthenticator().NewContext(SchemeNegotiate, "proxy.example")
	if err != nil {
		t.Fatal(err)
	}
	for _, leg := range [][2]string{{"", "first"}, {"again", "second"}} {
		if token, err := security.Step([]byte(leg[0])); err != nil || string(token) != leg[1] {
			t.Errorf("leg %q: %q, %v", leg[0], token, err)
		}
	}
	if token, err := security.Step([]byte("more")); token != nil || ReasonOf(err) != RefusalSignInRejected || err == nil {
		t.Errorf("a complete context answered %q, %v", token, err)
	}
	security.Close()
	security.Close()
	other, err := newGSSContext("other.example")
	if err != nil {
		t.Fatal(err)
	}
	defer other.Close()
	if token, err := other.Step([]byte("fail")); token != nil || err == nil || ReasonOf(err) != RefusalSignInUnavailable {
		t.Errorf("a refused leg answered %q, %v", token, err)
	}
	if token, err := other.Step([]byte("mute")); len(token) != 0 || err != nil {
		t.Errorf("a leg without a token answered %q, %v", token, err)
	}
}

const gssCalls = `name HTTP@refused.example
release name
name HTTP@called.example
release name
name HTTP@proxy.example
step none
step again
delete context
release name
name HTTP@other.example
step fail
step mute
delete context
release name
`

func TestGSSExchangeWithALibrary(t *testing.T) {
	compiler, err := exec.LookPath("cc")
	if err != nil {
		t.Skip("no C compiler on this host")
	}
	for _, kind := range []string{"whole", "incomplete"} {
		folder := t.TempDir()
		source, log := filepath.Join(folder, "gss.c"), filepath.Join(folder, "log")
		if err := os.WriteFile(source, []byte(fakeGSS), 0o600); err != nil {
			t.Fatal(err)
		}
		arguments := []string{"-w", "-shared", "-fPIC", "-o", filepath.Join(folder, "libgssapi_krb5.so.2"), source}
		if kind == "incomplete" {
			arguments = append(arguments, "-DINCOMPLETE")
		}
		if output, err := exec.Command(compiler, arguments...).CombinedOutput(); err != nil {
			t.Fatalf("%v\n%s", err, output)
		}
		child := exec.Command(os.Args[0], "-test.v", "-test.run=^TestGSSExchange$")
		child.Env = append(os.Environ(), "LD_LIBRARY_PATH="+folder, "ERGOPTI_TEST_GSS="+kind, "ERGOPTI_TEST_GSS_LOG="+log)
		if output, err := child.CombinedOutput(); err != nil || !strings.Contains(string(output), "--- PASS: TestGSSExchange") {
			t.Fatalf("%s: %v\n%s", kind, err, output)
		}
		if calls, _ := os.ReadFile(log); kind == "whole" && string(calls) != gssCalls {
			t.Errorf("calls:\n%s", calls)
		}
	}
}
