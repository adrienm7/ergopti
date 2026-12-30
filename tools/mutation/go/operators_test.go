// tools/mutation/go/operators_test.go

package main

import (
	"slices"
	"testing"
)

func TestComparisonsMoveTheirBoundAndTurnRound(t *testing.T) {
	expectMutants(t, `func f(a, b int) (r [6]bool) {
	r = [6]bool{a < b, a > b, a <= b, a >= b, a == b, a != b}
	return
}
`,
		"number: 6 -> 7 [invalid]",
		"comparison: < -> <= [switch]", "comparison: < -> >= [switch]",
		"comparison: > -> >= [switch]", "comparison: > -> <= [switch]",
		"comparison: <= -> < [switch]", "comparison: <= -> > [switch]",
		"comparison: >= -> > [switch]", "comparison: >= -> < [switch]",
		"comparison: == -> != [switch]", "comparison: != -> == [switch]",
	)
}

func TestArithmeticLogicAndSigns(t *testing.T) {
	expectMutants(t, `func f(a, b int, p, q bool) (int, bool) {
	c := a + b - a*b/a%b
	c &= a & b
	return -c, !p && q || p
}
`,
		"arithmetic: - -> + [switch]", "arithmetic: + -> - [switch]", "arithmetic: % -> * [switch]",
		"arithmetic: / -> * [switch]", "arithmetic: * -> / [switch]",
		"return: -c -> 0 [switch]", "return: !p && q || p -> false [switch]",
		"sign: - ->  [switch]",
		"logic: || -> && [switch]", "logic: && -> || [switch]", "negation: ! ->  [switch]",
	)
}

func TestUpdatesGoTheOtherWay(t *testing.T) {
	expectMutants(t, `func f(a int) {
	a++
	a--
	a += a
	a -= a
	a *= a
	a = a
}
`,
		"arithmetic: ++ -> -- [switch]", "arithmetic: -- -> ++ [switch]",
		"arithmetic: += -> -= [switch]", "arithmetic: -= -> += [switch]",
	)
}

func TestConditionsAreForced(t *testing.T) {
	expectMutants(t, `func f(p bool, n int) {
	if p {
	}
	for p {
	}
	for {
		break
	}
	switch {
	case p:
	default:
	}
	switch n {
	case n:
	}
}
`,
		"condition: p -> true [switch]", "condition: p -> false [switch]",
		"condition: p -> false [switch]",
		"condition: p -> true [switch]", "condition: p -> false [switch]",
	)
}

func TestCallsAreRemovedAndOtherStatementsStay(t *testing.T) {
	expectMutants(t, `func g() {}

func f(c chan int) {
	g()
	defer g()
	go g()
	<-c
}
`,
		"statement: g() ->  [switch]", "statement: defer g() ->  [switch]", "statement: go g() ->  [switch]",
	)
}

func TestLiterals(t *testing.T) {
	expectMutants(t, "func f() (string, string, string, rune, rune, int, float64, bool, bool, complex128) {\n"+
		"\treturn \"\", \"a\", ``, 'a', '\\'', 7, 1.5, true, false, 2i\n}\n",
		"return: \"a\" -> \"\" [switch]",
		"return: 'a' -> 0 [switch]", "return: '\\'' -> 0 [switch]",
		"return: 7 -> 0 [switch]", "return: 1.5 -> 0 [switch]", "return: 2i -> 0 [switch]",
		"string: \"\" -> \"mutated\" [switch]", "string: \"a\" -> \"\" [switch]", "string: `` -> \"mutated\" [switch]",
		"number: 'a' -> 'b' [switch]", "number: '\\'' -> '(' [switch]",
		"number: 7 -> 8 [switch]", "number: 1.5 -> 5/2 [switch]",
		"boolean: true -> false [switch]", "boolean: false -> true [switch]",
	)
}

func TestAnEmptyResultIsNotEmptiedAgain(t *testing.T) {
	expectMutants(t, `func f() (int, float64, string, error, bool) {
	return 0, 0.0, "", nil, true
}
`,
		"number: 0 -> 1 [switch]", "number: 0.0 -> 1 [switch]", "string: \"\" -> \"mutated\" [switch]",
		"boolean: true -> false [switch]",
	)
}

func TestEachResultIsEmptiedWithItsOwnZero(t *testing.T) {
	expectMutants(t, `type row struct{ a int }
type names []string

func one[T any](s string, b bool, f float64, r row, a [2]int, n names, e error, v T) (string, bool, float64, row, [2]int, names, error, T) {
	return s, b, f, r, a, n, e, v
}
`,
		"return: s -> \"\" [switch]", "return: b -> false [switch]", "return: f -> 0 [switch]",
		"return: r -> row{} [switch]", "return: a -> [2]int{} [switch]", "return: n -> nil [switch]",
		"return: e -> nil [switch]", "return: v -> *new(T) [switch]",
	)
}

func TestACallThatGivesEveryResultIsEmptiedWhole(t *testing.T) {
	expectMutants(t, `func pair() (string, error) { return "a", nil }

func f() (string, error) { return pair() }

func g() func() int {
	return func() int { return len("b") }
}

func h() { return }
`,
		"return: \"a\" -> \"\" [switch]", "string: \"a\" -> \"\" [switch]",
		"return: pair() -> \"\", nil [switch]",
		"return: func() int { return len(\"b\") } -> nil [switch]",
		"return: len(\"b\") -> 0 [switch]", "string: \"b\" -> \"\" [switch]",
	)
}

func TestFieldTagsAreRenamedAndImportsLeftAlone(t *testing.T) {
	expectMutants(t, "import \"strings\"\n\ntype row struct {\n\tA int `json:\"a\"`\n\tB int `json:\"mutated\"`\n\tC int\n}\n\nvar built strings.Builder\n",
		"string: `json:\"a\"` -> `json:\"mutated\"` [build]",
	)
}

func TestTheWordsOfALogLineAreLeftAlone(t *testing.T) {
	expectMutants(t, `type l struct{}

func (l) Log(string, int) {}
func logError(string)     {}
func dialog(string)       {}

func f(one l) {
	one.Log("text", 3)
	logError("text")
	dialog("text")
	func(string) {}("text")
}
`,
		"statement: one.Log(\"text\", 3) ->  [switch]", "number: 3 -> 4 [switch]",
		"statement: logError(\"text\") ->  [switch]",
		"statement: dialog(\"text\") ->  [switch]", "string: \"text\" -> \"\" [switch]",
		"statement: func(string) {}(\"text\") ->  [switch]", "string: \"text\" -> \"\" [switch]",
	)
}

func TestConstantsGetABuildOfTheirOwn(t *testing.T) {
	expectMutants(t, `const limit = 3

var list [limit + 1]int

var small uint8 = 255
`,
		"number: 3 -> 4 [build]", "arithmetic: + -> - [build]", "number: 1 -> 2 [build]",
		"number: 255 -> 256 [invalid]",
	)
}

func TestUntypedOperandsTakeTheTypeOfTheirExpression(t *testing.T) {
	expectMutants(t, `func f(n uint) (float64, int64, float64) {
	return (1 + 2) * 3, 1 << n, -(4)
}
`,
		"return: (1 + 2) * 3 -> 0 [switch]", "return: 1 << n -> 0 [switch]", "return: -(4) -> 0 [switch]",
		"arithmetic: * -> / [switch]", "arithmetic: + -> - [switch]",
		"number: 1 -> 2 [switch]", "number: 2 -> 3 [switch]", "number: 3 -> 4 [switch]",
		"number: 1 -> 2 [switch]",
		"sign: - ->  [switch]", "number: 4 -> 5 [switch]",
	)
}

func TestTheOperandsOfAConstantTakeItsType(t *testing.T) {
	expectMutants(t, `func f() (int64, bool) { return 1 << 3, 1 < 2 }
`,
		"return: 1 << 3 -> 0 [switch]",
		"number: 1 -> 2 [switch]", "number: 3 -> 4 [switch]",
		"comparison: < -> <= [switch]", "comparison: < -> >= [switch]",
		"number: 1 -> 2 [switch]", "number: 2 -> 3 [switch]",
	)
}

func TestAnUnsafePointerIsEmptiedAsNil(t *testing.T) {
	expectMutants(t, `import "unsafe"

func f(p unsafe.Pointer) unsafe.Pointer { return p }
`,
		"return: p -> nil [switch]",
	)
}

func TestTheLastSignOfTheFirstPlaneIsOneUnit(t *testing.T) {
	found := sampleUnit(t, "var a = \"\uffff\" + \"\U00010000\" + \"b\"\n").list(0)
	got := []int{}
	for _, one := range found {
		got = append(got, one.Start, one.End)
	}
	if want := []int{35, 36, 28, 29, 24, 27, 30, 34, 37, 40}; !slices.Equal(got, want) {
		t.Errorf("got %v, want %v", got, want)
	}
}

// « byte » and « uint8 » are one type with two names: an operand that has a type keeps
// its own name, since the file may have given the other one to a variable.
func TestATypedOperandKeepsTheNameOfItsType(t *testing.T) {
	expectMutants(t, `func f(a byte, b uint8) bool {
	byte := a
	return byte+b*2 > 4
}
`,
		"return: byte+b*2 > 4 -> false [switch]",
		"comparison: > -> >= [switch]", "comparison: > -> <= [switch]",
		"arithmetic: + -> - [build]", "arithmetic: * -> / [switch]",
		"number: 2 -> 3 [switch]", "number: 4 -> 5 [build]",
	)
}

func TestShadowedBooleansAreNotBooleans(t *testing.T) {
	expectMutants(t, `func f(n int) int {
	true, false := n, n
	return true + false
}
`,
		"return: true + false -> 0 [switch]", "arithmetic: + -> - [switch]",
	)
}

func TestPositionsCountUTF16UnitsAndLines(t *testing.T) {
	one := sampleUnit(t, "var a = \"é𝄞\" +\n\t\"b\"\n\nfunc g() {}\n\nfunc f() {\n\tfunc() {\n\t\tg()\n\t}()\n}\n")
	found := one.list(40)
	type place struct {
		id, start, end, line, endLine int
		original                      string
	}
	got := []place{}
	for _, each := range found {
		if each.Package != "example/sample" || each.File != one.files[0].path {
			t.Errorf("a mutant of %s in %s", each.Package, each.File)
		}
		got = append(got, place{each.ID, each.Start, each.End, each.Line, each.EndLine, each.Original})
	}
	want := []place{
		{41, 30, 31, 3, 3, "+"}, {42, 24, 29, 3, 3, "\"é𝄞\""}, {43, 33, 36, 4, 4, "\"b\""},
		{44, 63, 82, 9, 11, "func() {\n\t\tg()\n\t}()"}, {45, 74, 77, 10, 10, "g()"},
	}
	if len(got) != len(want) {
		t.Fatalf("got %v", got)
	}
	for index := range want {
		if got[index] != want[index] {
			t.Errorf("got %v, want %v", got[index], want[index])
		}
	}
}
