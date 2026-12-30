// tools/mutation/go/support_test.go

package main

import (
	"fmt"
	"go/importer"
	"go/token"
	"go/types"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

// runsMain makes a child of the test binary answer as the command itself.
const runsMain = "ERGOPTI_MUTATION_TEST_MAIN"

// printsText makes a copy of it stand for a Go command that prints this text.
const printsText = "ERGOPTI_MUTATION_TEST_TEXT"

func TestMain(m *testing.M) {
	if text := os.Getenv(printsText); text != "" {
		fmt.Println(text)
		return
	}
	if os.Getenv(runsMain) != "" {
		main()
		return
	}
	os.Exit(m.Run())
}

// standard imports the packages the woven switch and the samples use, listed once.
var standard = sync.OnceValues(func() (types.Importer, error) {
	output, err := exec.Command("go", "list", "-export", "-deps", "-f", "{{.ImportPath}} {{.Export}}", "errors", "os", "strconv", "strings", "sync").Output()
	if err != nil {
		return nil, err
	}
	exports := map[string]string{}
	for _, line := range strings.Split(string(output), "\n") {
		path, file, _ := strings.Cut(line, " ")
		exports[path] = file
	}
	return importer.ForCompiler(token.NewFileSet(), "gc", func(path string) (io.ReadCloser, error) {
		return os.Open(exports[path])
	}), nil
})

func imports(t *testing.T) types.Importer {
	t.Helper()
	found, err := standard()
	if err != nil {
		t.Fatal(err)
	}
	return found
}

// writeFiles puts files in a new folder and returns it.
func writeFiles(t *testing.T, files map[string]string) string {
	t.Helper()
	// The Go command names a folder without its links.
	folder, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	for name, text := range files {
		at := filepath.Join(folder, name)
		if err := os.MkdirAll(filepath.Dir(at), 0o700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(at, []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	return folder
}

// sampleUnit reads and types one package of one file, « package sample » added.
func sampleUnit(t *testing.T, body string) *unit {
	t.Helper()
	folder := writeFiles(t, map[string]string{"sample.go": "package sample\n\n" + body})
	one := newUnit(listed{ImportPath: "example/sample", Name: "sample", Dir: folder, GoFiles: []string{"sample.go"}})
	if err := one.check(imports(t)); err != nil {
		t.Fatal(err)
	}
	return one
}

// wovenSample lists and weaves the mutants of a body.
func wovenSample(t *testing.T, body string) ([]*located, map[string]string) {
	t.Helper()
	one, overlay := sampleUnit(t, body), map[string]string{}
	found := one.list(0)
	if err := one.weave(found, imports(t), overlay); err != nil {
		t.Fatal(err)
	}
	return found, overlay
}

func describeMutant(one *located) string {
	return fmt.Sprintf("%s: %s -> %s [%s]", one.Operator, one.Original, one.Replacement, one.Form)
}

// expectMutants compares the mutants of a body with one line each, in order.
func expectMutants(t *testing.T, body string, want ...string) {
	t.Helper()
	found, _ := wovenSample(t, body)
	got := []string{}
	for _, one := range found {
		got = append(got, describeMutant(one))
	}
	expectLines(t, got, want)
}

func expectLines(t *testing.T, got, want []string) {
	t.Helper()
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Errorf("got:\n\t%s\nwant:\n\t%s", strings.Join(got, "\n\t"), strings.Join(want, "\n\t"))
	}
}
