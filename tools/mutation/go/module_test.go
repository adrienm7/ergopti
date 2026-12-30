// tools/mutation/go/module_test.go

package main

import (
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"testing"
)

const (
	moduleText = "module sample\n\ngo 1.22\n"
	// The packages: « top » uses « low », « alone » has no test.
	topText   = "package top\n\nimport \"sample/low\"\n\nfunc Top() int { return low.Low() }\n"
	lowText   = "package low\n\nfunc Low() int { return 5 }\n"
	aloneText = "package alone\n\nfunc Alone() {}\n"
)

func sampleModule(t *testing.T, more map[string]string) string {
	t.Helper()
	files := map[string]string{
		"go.mod": moduleText, "top/top.go": topText, "low/low.go": lowText, "alone/alone.go": aloneText,
		"top/top_test.go": "package top\n\nimport \"testing\"\n\nfunc TestTop(t *testing.T) { Top() }\n",
		"low/low_test.go": "package low_test\n\nimport (\n\t\"sample/low\"\n\t\"testing\"\n)\n\nfunc TestLow(t *testing.T) { low.Low() }\n",
	}
	for name, text := range more {
		files[name] = text
	}
	return writeFiles(t, files)
}

func TestAModuleAnswersForEveryPackageItBuilds(t *testing.T) {
	folder := sampleModule(t, nil)
	result, err := run(folder, "")
	if err != nil {
		t.Fatal(err)
	}
	expectLines(t, result.Files, []string{
		filepath.Join(folder, "alone/alone.go"), filepath.Join(folder, "low/low.go"), filepath.Join(folder, "top/top.go"),
	})
	mutants := []string{}
	for index, one := range result.Mutants {
		if one.ID != index+1 {
			t.Errorf("mutant %d has the number %d", index+1, one.ID)
		}
		mutants = append(mutants, one.Package+" "+one.Original+" -> "+one.Replacement)
	}
	expectLines(t, mutants, []string{"sample/low 5 -> 0", "sample/low 5 -> 6", "sample/top low.Low() -> 0"})
	binaries := []string{}
	for _, one := range result.Binaries {
		uses := slices.Clone(one.Uses)
		slices.Sort(uses)
		binaries = append(binaries, one.Package+" in "+one.Folder+" uses "+strings.Join(uses, ","))
	}
	expectLines(t, binaries, []string{
		"sample/low in " + filepath.Join(folder, "low") + " uses sample/low",
		"sample/top in " + filepath.Join(folder, "top") + " uses sample/low,sample/top",
	})
	woven := []string{}
	for path := range result.Overlay {
		woven = append(woven, path)
	}
	slices.Sort(woven)
	expectLines(t, woven, []string{
		filepath.Join(folder, "alone/alone.go"), filepath.Join(folder, "alone", switchFile),
		filepath.Join(folder, "low", switchFile), filepath.Join(folder, "low/low.go"),
		filepath.Join(folder, "top", switchFile), filepath.Join(folder, "top/top.go"),
	})
}

func TestAModuleWithoutMutantAnswersEmptyLists(t *testing.T) {
	folder := writeFiles(t, map[string]string{"go.mod": moduleText, "a.go": "package a\n"})
	result, err := run(folder, "")
	if err != nil {
		t.Fatal(err)
	}
	if result.Mutants == nil || len(result.Mutants) != 0 || len(result.Binaries) != 0 {
		t.Errorf("got %v and %v", result.Mutants, result.Binaries)
	}
}

func TestAnotherSystemChoosesItsFiles(t *testing.T) {
	folder := sampleModule(t, map[string]string{
		"low/low_windows.go": "package low\n\nfunc Only() int { return 1 }\n",
		"low/low_darwin.go":  "package low\n\nfunc Only() int { return 2 }\n",
		"low/cgo.go":         "//go:build cgo\n\npackage low\n",
		"low/pure.go":        "//go:build !cgo\n\npackage low\n",
	})
	for _, system := range []string{"windows", "darwin"} {
		t.Setenv("ERGOPTI_MUTATION_SYSTEM", system)
		t.Setenv("ERGOPTI_MUTATION_CGO", "0")
		module, err := loadModule(folder, "")
		if err != nil {
			t.Fatal(err)
		}
		names := []string{}
		for _, file := range module.units[1].files {
			names = append(names, filepath.Base(file.path))
		}
		expectLines(t, names, []string{"low.go", "low_" + system + ".go", "pure.go"})
	}
}

func TestCgoIsLeftOutWhenAsked(t *testing.T) {
	folder := writeFiles(t, map[string]string{
		"go.mod": moduleText, "with.go": "//go:build cgo\n\npackage a\n", "without.go": "//go:build !cgo\n\npackage a\n",
	})
	for _, one := range []struct{ own, asked, want string }{
		{"1", "0", "without.go"}, {"0", "1", "with.go"},
		// Nothing asked: what the person set for Go still holds.
		{"0", "", "without.go"},
	} {
		t.Setenv("CGO_ENABLED", one.own)
		t.Setenv("ERGOPTI_MUTATION_CGO", one.asked)
		module, err := loadModule(folder, "")
		if err != nil {
			t.Fatal(err)
		}
		if got := module.units[0].files; len(got) != 1 || filepath.Base(got[0].path) != one.want {
			t.Errorf("asked %q over %q: got %v", one.asked, one.own, got)
		}
	}
}

func TestAPackageRebuiltForATestIsNamedOnce(t *testing.T) {
	folders := map[string]string{"sample/a": "a", "sample/b": "b"}
	got := own([]string{"sample/a", "errors", "sample/b [sample/a.test]", "sample/a [sample/a.test]"}, folders)
	expectLines(t, got, []string{"sample/a", "sample/b"})
}

func TestCgoFilesAreMutatedAndACValueWaitsForItsOwnBuild(t *testing.T) {
	t.Setenv("ERGOPTI_MUTATION_CGO", "1")
	folder := writeFiles(t, map[string]string{
		"go.mod": moduleText,
		"b.go":   "package a\n\nconst Pure = 1\n",
		"c.go":   "package a\n\n/*\nstatic int two(void) { return 2; }\n*/\nimport \"C\"\n\nfunc Two() bool { return C.two() == 3 && 3 == C.two() }\n",
	})
	result, err := run(folder, "")
	if err != nil {
		t.Fatal(err)
	}
	expectLines(t, result.Files, []string{filepath.Join(folder, "b.go"), filepath.Join(folder, "c.go")})
	got := []string{}
	for _, one := range result.Mutants {
		got = append(got, one.Original+" -> "+one.Replacement+" ["+one.Form+"]")
	}
	expectLines(t, got, []string{
		"1 -> 2 [build]", "C.two() == 3 && 3 == C.two() -> false [switch]", "&& -> || [switch]",
		"== -> != [build]", "3 -> 4 [build]", "== -> != [build]", "3 -> 4 [build]",
	})
}

func TestAnotherGoModCanNameTheDependencies(t *testing.T) {
	folder := writeFiles(t, map[string]string{
		"module/a.go": "package a\n\nimport \"other\"\n\nvar A = other.B\n", "module/go.mod": moduleText,
		"other/b.go": "package other\n\nvar B = 1\n", "other/go.mod": "module other\n\ngo 1.22\n",
		"with/go.mod": "module sample\n\ngo 1.22\n\nrequire other v0.0.0\n\nreplace other => ../other\n",
	})
	module := filepath.Join(folder, "module")
	if _, err := run(module, ""); err == nil || !strings.HasPrefix(err.Error(), "go list: ") {
		t.Errorf("without the other go.mod: %v", err)
	}
	result, err := run(module, filepath.Join(folder, "with/go.mod"))
	if err != nil {
		t.Fatal(err)
	}
	expectLines(t, result.Files, []string{filepath.Join(module, "a.go")})
	// Without one, the flags of the person who runs the tool still hold.
	t.Setenv("GOFLAGS", "-modfile="+filepath.Join(folder, "with/go.mod"))
	if _, err := run(module, ""); err != nil {
		t.Error(err)
	}
}

func TestAPackageWithTheNameOfTheSwitchStopsTheRun(t *testing.T) {
	result, err := run(writeFiles(t, map[string]string{"go.mod": moduleText, "a.go": "package a\n\nfunc ergoptiMutant() {}\n"}), "")
	if result != nil || err == nil || !strings.Contains(err.Error(), "does not compile outside a mutant") {
		t.Errorf("got %v and %v", result, err)
	}
}

// standInGo puts a copy of this binary first as the Go command, which prints a text.
func standInGo(t *testing.T, text string) {
	t.Helper()
	folder, name := t.TempDir(), "go"
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	self, err := os.ReadFile(os.Args[0])
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(folder, name), self, 0o700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", folder)
	t.Setenv(printsText, text)
}

func TestAListThatIsNotJSONStopsTheRun(t *testing.T) {
	standInGo(t, "not a list")
	if module, err := loadModule(t.TempDir(), ""); module != nil || err == nil || !strings.Contains(err.Error(), "invalid character") {
		t.Errorf("got %v and %v", module, err)
	}
}

func TestASourceThatLeftSinceItWasListedStopsTheRun(t *testing.T) {
	standInGo(t, `{"ImportPath":"sample","Dir":"left","Name":"a","GoFiles":["gone.go"],"Module":{"Main":true}}`)
	if result, err := run(t.TempDir(), ""); result != nil || !errors.Is(err, fs.ErrNotExist) {
		t.Errorf("got %v and %v", result, err)
	}
}

func TestAPackageThatCannotBeReadStopsTheRun(t *testing.T) {
	entry := listed{ImportPath: "example/sample", Name: "sample", GoFiles: []string{"a.go"}}
	check := func(files map[string]string) error {
		entry.Dir = writeFiles(t, files)
		return newUnit(entry).check(imports(t))
	}
	for want, files := range map[string]map[string]string{
		"no such file":       {},
		"expected 'package'": {"a.go": "nothing"},
		"undefined: absent":  {"a.go": "package sample\n\nvar a = absent\nvar b = missing\n"},
		"undefined: missing": {"a.go": "package sample\n\nvar a = absent\nvar b = missing\n"},
	} {
		if err := check(files); err == nil || !strings.Contains(err.Error(), want) {
			t.Errorf("got %v, want %q", err, want)
		}
	}
	if err := check(map[string]string{"a.go": "package sample\n"}); err != nil {
		t.Error(err)
	}
}
