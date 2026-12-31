// tools/mutation/go/main_test.go

package main

import (
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// command runs the tool as the lane does, and returns what it printed and its status.
func command(t *testing.T, arguments ...string) (string, string, int) {
	t.Helper()
	child := exec.Command(os.Args[0], arguments...)
	child.Env = append(os.Environ(), runsMain+"=1")
	var said strings.Builder
	child.Stderr = &said
	output, err := child.Output()
	var exited *exec.ExitError
	if err != nil && !errors.As(err, &exited) {
		t.Fatal(err)
	}
	return string(output), said.String(), child.ProcessState.ExitCode()
}

func TestTheCommandPrintsOneAnswer(t *testing.T) {
	folder := writeFiles(t, map[string]string{
		"go.mod": moduleText, "a.go": "package a\n\nvar a = 1\n", "a_test.go": "package a\n",
		"with/go.mod": "module other\n\ngo 1.22\n",
	})
	for module, arguments := range map[string][]string{"sample": {folder}, "other": {folder, filepath.Join(folder, "with/go.mod")}} {
		output, said, status := command(t, arguments...)
		if status != 0 || said != "" {
			t.Fatalf("status %d: %s", status, said)
		}
		file := filepath.Join(folder, "a.go")
		var got map[string]json.RawMessage
		if err := json.Unmarshal([]byte(output), &got); err != nil {
			t.Fatal(err)
		}
		quoted, _ := json.Marshal(file)
		inside, _ := json.Marshal(folder)
		for name, want := range map[string]string{
			"mutants": `[{"id":1,"package":"` + module + `","path":` + string(quoted) + `,"start":19,"end":20,"line":3,"endLine":3,` +
				`"original":"1","replacement":"2","operator":"number","form":"switch","site":1}]`,
			"files":    `[` + string(quoted) + `]`,
			"binaries": `[{"package":"` + module + `","folder":` + string(inside) + `,"uses":["` + module + `"]}]`,
		} {
			if string(got[name]) != want {
				t.Errorf("%s: got %s, want %s", name, got[name], want)
			}
		}
		if len(got) != 4 || !strings.Contains(string(got["overlay"]), string(quoted)+":") {
			t.Errorf("the answer holds %d parts and this overlay: %s", len(got), got["overlay"])
		}
	}
}

func TestTheCommandRefusesAnotherNumberOfArguments(t *testing.T) {
	for _, arguments := range [][]string{{}, {"a", "b", "c"}} {
		output, said, status := command(t, arguments...)
		if status != 2 || output != "" || said != "usage: mutation <module folder> [<go.mod>]\n" {
			t.Errorf("%v: status %d, %q, %q", arguments, status, output, said)
		}
	}
}

func TestTheCommandNamesWhatStoppedIt(t *testing.T) {
	folder := writeFiles(t, map[string]string{"go.mod": moduleText, "a.go": "package a\n\nvar a = absent\n"})
	output, said, status := command(t, folder)
	if status != 1 || output != "" || !strings.Contains(said, "\nmutation: ") && !strings.HasPrefix(said, "mutation: ") {
		t.Errorf("status %d, %q, %q", status, output, said)
	}
}
