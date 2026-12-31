// tools/mutation/go/weave_test.go

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// wovenBody returns the woven text of a sample, without its package line.
func wovenBody(t *testing.T, body string) string {
	t.Helper()
	_, overlay := wovenSample(t, body)
	for path, text := range overlay {
		if filepath.Base(path) == "sample.go" {
			return strings.TrimPrefix(text, "package sample\n\n")
		}
	}
	t.Fatal("the sample was not woven")
	return ""
}

func TestEachKindOfSiteIsWovenAroundItsUntouchedText(t *testing.T) {
	for name, one := range map[string][2]string{
		"a removed statement": {
			"func g() {}\nfunc f() { g() }\n",
			"func g() {}\nfunc f() { if ergoptiMutant(1) != 1 {\ng()\n} }\n",
		},
		"an update": {
			"func f(a int) { a++ }\n",
			"func f(a int) { func() {\nswitch ergoptiMutant(1) {\ncase 1:\na--\nreturn\n}\na++\n}() }\n",
		},
		"an expression": {
			"var a, b int\nvar c = a < b\n",
			"var a, b int\nvar c = func() bool {\nswitch ergoptiMutant(1) {\ncase 1:\nreturn a <= b\ncase 2:\nreturn a >= b\n}\nreturn a < b\n}()\n",
		},
		"several results at once": {
			"func g() (int, error) { return h() }\nfunc h() (int, error)\n",
			"func g() (int, error) { switch ergoptiMutant(1) {\ncase 1:\nreturn 0, nil\n}\nreturn h() }\nfunc h() (int, error)\n",
		},
		"a site inside another": {
			"func f(p bool) error { if !p { return e }; return nil }\nvar e error\n",
			"func f(p bool) error { if func() bool {\nswitch ergoptiMutant(1) {\ncase 1:\nreturn true\ncase 2:\nreturn false\ncase 3:\nreturn p\n}\nreturn !p\n}() { return func() error {\nswitch ergoptiMutant(4) {\ncase 4:\nreturn nil\n}\nreturn e\n}() }; return nil }\nvar e error\n",
		},
	} {
		if got := wovenBody(t, one[0]); got != one[1] {
			t.Errorf("%s, got:\n%s\nwant:\n%s", name, got, one[1])
		}
	}
}

func TestAReturnedValueAnswersWithTheTypeOfItsResult(t *testing.T) {
	got := wovenBody(t, "type fault struct{}\n\nfunc (*fault) Error() string { return \"\" }\n\nfunc f() error { return &fault{} }\n\nfunc g(n int) any { return n + n }\n")
	for _, want := range []string{"return func() error {", "return func() any {"} {
		if !strings.Contains(got, want) {
			t.Errorf("%q is not in\n%s", want, got)
		}
	}
}

func TestATypeIsWrittenWithTheNameItsFileImports(t *testing.T) {
	got := wovenBody(t, "import (\n\ttext \"strings\"\n\t\"sync\"\n\t. \"errors\"\n)\n\ntype own struct{}\n\n"+
		"func f(b *text.Builder, m *sync.Mutex, o *own) (*text.Builder, *sync.Mutex, *own, error) {\n\treturn b, m, o, New(\"a\")\n}\n")
	for _, want := range []string{"func() *text.Builder {", "func() *sync.Mutex {", "func() *own {"} {
		if !strings.Contains(got, want) {
			t.Errorf("%q is not in\n%s", want, got)
		}
	}
}

// The woven copy is what the lane compiles: it is run here with each mutant on.
func TestTheWovenProgramAnswersAsEachMutantWould(t *testing.T) {
	folder := writeFiles(t, map[string]string{
		"go.mod": moduleText,
		"main.go": `package main

import "os"

var note = "ran"

func fits(count int) bool { return count < 2 }

func say(text string) { os.Stdout.WriteString(text + ";") }

func main() {
	if fits(2) {
		say("fits")
	}
	say(note)
}
`,
	})
	result, err := run(folder, "")
	if err != nil {
		t.Fatal(err)
	}
	for path, text := range result.Overlay {
		if err := os.WriteFile(path, []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	program := filepath.Join(folder, "woven")
	if output, err := exec.Command("go", "build", "-C", folder, "-o", program, ".").CombinedOutput(); err != nil {
		t.Fatalf("the woven program does not compile: %s", output)
	}
	reached := filepath.Join(folder, "reached")
	answer := func(active int) string {
		command := exec.Command(program)
		command.Env = append(os.Environ(), fmt.Sprintf("ERGOPTI_MUTATION_ACTIVE=%d", active))
		if active == 0 {
			command.Env = append(command.Env, "ERGOPTI_MUTATION_REACHED="+reached)
		}
		output, err := command.Output()
		if err != nil {
			t.Fatal(err)
		}
		return string(output)
	}
	got := []string{"unchanged: " + answer(0)}
	for _, one := range result.Mutants {
		got = append(got, fmt.Sprintf("%s -> %s: %s", one.Original, one.Replacement, answer(one.ID)))
	}
	expectLines(t, got, []string{
		"unchanged: ran;",
		"\"ran\" -> \"\": ;",
		"count < 2 -> false: ran;", "< -> <=: fits;ran;", "< -> >=: fits;ran;", "2 -> 3: fits;ran;",
		"os.Stdout.WriteString(text + \";\") -> : ", "+ -> -: ran;", "\";\" -> \"\": ran",
		"fits(2) -> true: fits;ran;", "fits(2) -> false: ran;", "2 -> 3: ran;",
		"say(\"fits\") -> : ran;", "\"fits\" -> \"\": ran;", "say(note) -> : ",
	})
	// A child of the program appends what it reaches; each run names a site once.
	answer(0)
	sites, err := os.ReadFile(reached)
	if err != nil {
		t.Fatal(err)
	}
	seen := map[string]int{}
	for _, line := range strings.Fields(string(sites)) {
		seen[line]++
	}
	expected := map[string]int{}
	for _, one := range result.Mutants {
		if one.Form == formSwitch && one.Original != "say(\"fits\")" && one.Original != "\"fits\"" {
			expected[fmt.Sprint(one.Site)] = 2
		}
	}
	if fmt.Sprint(seen) != fmt.Sprint(expected) {
		t.Errorf("reached %v, want %v", seen, expected)
	}
}

func TestTheSmallestSpanAroundAnErrorOwnsIt(t *testing.T) {
	owner := func(name string) []*located { return []*located{{mutant: &mutant{Original: name}}} }
	spans := []span{{0, 30, owner("whole")}, {20, 28, owner("late")}, {10, 18, owner("early")}, {5, 29, owner("middle")}, {10, 18, owner("twin")}}
	for offset, want := range map[int]string{0: "whole", 5: "middle", 9: "middle", 10: "early", 17: "early", 18: "middle", 20: "late", 28: "middle", 29: "whole"} {
		if got := smallest(spans, offset); got == nil || got[0].Original != want {
			t.Errorf("at %d: got %v, want %s", offset, got, want)
		}
	}
	apart := []span{{50, 60, owner("far")}, {40, 45, owner("next")}, {40, 48, owner("same start")}, {10, 20, owner("before")}}
	if got := smallest(apart, 30); got == nil || got[0].Original != "next" {
		t.Errorf("between the spans: got %v", got)
	}
	if got := smallest(apart, 60); got != nil {
		t.Errorf("after the last span: got %v", got[0].Original)
	}
}

func TestWhatCannotBeWovenIsAnError(t *testing.T) {
	one := sampleUnit(t, "var a = 1\n")
	path := one.files[0].path
	for want, text := range map[string]string{
		"the woven source does not parse: ":                    "package",
		"the woven source does not compile outside a mutant: ": "package sample\n\nvar a = absent\n",
	} {
		refused, err := one.refusals(map[string]string{path: text}, nil, imports(t))
		if refused != nil || err == nil || !strings.HasPrefix(err.Error(), want) {
			t.Errorf("got %v and %v, want %q", refused, err, want)
		}
	}
	overlay := map[string]string{}
	one.name = "not a name"
	if err := one.weave(nil, imports(t), overlay); err == nil || len(overlay) != 0 {
		t.Errorf("got %v and %v", err, overlay)
	}
}

func TestAMutantTheParserRefusesDoesNotCompile(t *testing.T) {
	one := sampleUnit(t, "var a = 1\n")
	found := one.list(0)
	found[0].Replacement = ")"
	if one.compiles(found[0], imports(t)) {
		t.Error("a source that does not parse compiled")
	}
}

func TestSitesHangUnderTheSmallestThatHoldsThem(t *testing.T) {
	sites := []*site{
		{id: 6, start: 20, end: 30, kind: hostExpression}, {id: 4, start: 4, end: 8, kind: hostExpression}, {id: 1, start: 0, end: 20, kind: hostExpression},
		{id: 3, start: 4, end: 10, kind: hostExpression}, {id: 2, start: 4, end: 10, kind: hostRemoved}, {id: 5, start: 10, end: 12, kind: hostExpression},
	}
	var write func(sites []*site) string
	write = func(sites []*site) string {
		text := ""
		for _, one := range sites {
			text += fmt.Sprintf("(%d%s)", one.id, write(one.children))
		}
		return text
	}
	if got := write(nest(sites)); got != "(1(2(3(4)))(5))(6)" {
		t.Errorf("got %s", got)
	}
}

func TestEveryFileOfAPackageIsWovenWithItsOwnMutants(t *testing.T) {
	folder := writeFiles(t, map[string]string{"a.go": "package sample\n\nvar a = 1\n", "b.go": "package sample\n\nvar b = a + 2\n"})
	one := newUnit(listed{ImportPath: "example/sample", Name: "sample", Dir: folder, GoFiles: []string{"a.go", "b.go"}})
	if err := one.check(imports(t)); err != nil {
		t.Fatal(err)
	}
	found, overlay := one.list(0), map[string]string{}
	if err := one.weave(found, imports(t), overlay); err != nil {
		t.Fatal(err)
	}
	forms := []string{}
	for _, each := range found {
		forms = append(forms, fmt.Sprintf("%d %s %s %d", each.ID, filepath.Base(each.File), each.Form, each.Site))
	}
	expectLines(t, forms, []string{"1 a.go switch 1", "2 b.go switch 2", "3 b.go switch 3"})
	if got := strings.Count(overlay[filepath.Join(folder, "a.go")], "ergoptiMutant("); got != 1 {
		t.Errorf("a.go holds %d sites", got)
	}
	if got := strings.Count(overlay[filepath.Join(folder, "b.go")], "ergoptiMutant("); got != 2 {
		t.Errorf("b.go holds %d sites", got)
	}
	if !strings.HasPrefix(overlay[filepath.Join(folder, switchFile)], "package sample\n") {
		t.Error("the switch is not in the package")
	}
}
