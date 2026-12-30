// tools/mutation/go/weave.go

package main

import (
	"cmp"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"go/types"
	"math"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
)

const (
	formSwitch  = "switch"
	formBuild   = "build"
	formInvalid = "invalid"
	switchFile  = "ergopti_mutation_switch.go"
)

// switchImports are the packages of switchSource: a module without a test may use none of them.
var switchImports = []string{"os", "strconv", "sync"}

// switchSource answers the woven code: which mutant is on, and, in a coverage
// run, which sites ran. A child process appends to the same file.
const switchSource = `package %s

import (
	"os"
	"strconv"
	"sync"
)

var ergoptiMutation = func() (state struct {
	active  int
	reached *os.File
	seen    sync.Map
}) {
	state.active, _ = strconv.Atoi(os.Getenv("ERGOPTI_MUTATION_ACTIVE"))
	if path := os.Getenv("ERGOPTI_MUTATION_REACHED"); path != "" {
		file, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
		if err != nil {
			panic(err)
		}
		state.reached = file
	}
	return
}()

func ergoptiMutant(site int) int {
	if ergoptiMutation.reached != nil {
		if _, known := ergoptiMutation.seen.LoadOrStore(site, true); !known {
			ergoptiMutation.reached.WriteString(strconv.Itoa(site) + "\n")
		}
	}
	return ergoptiMutation.active
}
`

// site is one woven piece of syntax and the mutants it chooses between.
type site struct {
	id, start, end int
	kind           hostKind
	typed          string
	mutants        []*located
	children       []*site
}

// span remembers which site or mutant wrote a part of the woven text.
type span struct {
	start, end int
	owners     []*located
}

// weave marks each mutant's form and writes the woven files into the overlay.
// What the compiler refuses behind a switch (a constant, an array length) falls
// back to a build of its own, unless it does not compile there either.
func (u *unit) weave(mutants []*located, imports types.Importer, overlay map[string]string) error {
	for _, one := range mutants {
		one.Form = formSwitch
		if one.kind == hostNone {
			one.Form = formBuild
		}
	}
	for {
		texts, spans := u.render(mutants)
		refused, err := u.refusals(texts, spans, imports)
		if err != nil {
			return err
		}
		if len(refused) == 0 {
			for path, text := range texts {
				overlay[path] = text
			}
			break
		}
		for _, one := range refused {
			one.Form = formBuild
		}
	}
	for _, one := range mutants {
		if one.Form == formBuild && !u.compiles(one, imports) {
			one.Form = formInvalid
		}
	}
	return nil
}

// render writes the woven text of every file, with the switch of the package.
func (u *unit) render(mutants []*located) (map[string]string, map[string][]span) {
	texts := map[string]string{filepath.Join(u.folder, switchFile): fmt.Sprintf(switchSource, u.name)}
	spans := map[string][]span{}
	for _, file := range u.files {
		writer := &weaver{text: file.text}
		writer.copy(0, len(file.text), nest(u.sites(file, mutants)))
		texts[file.path], spans[file.path] = writer.out.String(), writer.spans
	}
	return texts, spans
}

// sites groups the switched mutants of a file by the syntax that hosts them.
func (u *unit) sites(file *source, mutants []*located) []*site {
	type key struct {
		host ast.Node
		kind hostKind
	}
	known, ordered := map[key]*site{}, []*site{}
	for _, one := range mutants {
		if one.file != file || one.Form != formSwitch {
			continue
		}
		at := key{one.host, one.kind}
		if known[at] == nil {
			start, end := u.set.Position(one.host.Pos()).Offset, u.set.Position(one.host.End()).Offset
			known[at] = &site{id: one.ID, start: start, end: end, kind: one.kind}
			ordered = append(ordered, known[at])
		}
		// The mutant of a returned expression comes first, with the type of the result.
		if one.typed != nil && known[at].typed == "" {
			known[at].typed = u.typeName(file, types.Default(one.typed))
		}
		one.Site = known[at].id
		known[at].mutants = append(known[at].mutants, one)
	}
	return ordered
}

// nest hangs each site under the smallest one that contains it.
func nest(sites []*site) []*site {
	slices.SortStableFunc(sites, func(a, b *site) int {
		return cmp.Or(cmp.Compare(a.start, b.start), cmp.Compare(b.end, a.end), cmp.Compare(a.kind, b.kind))
	})
	root := &site{end: math.MaxInt}
	open := []*site{root}
	for _, one := range sites {
		for one.start >= open[len(open)-1].end {
			open = open[:len(open)-1]
		}
		parent := open[len(open)-1]
		parent.children = append(parent.children, one)
		open = append(open, one)
	}
	return root.children
}

// typeName writes a type as the file itself would, with its import names.
func (u *unit) typeName(file *source, wanted types.Type) string {
	return types.TypeString(wanted, func(other *types.Package) string {
		if other.Path() == u.path {
			return ""
		}
		for _, spec := range file.tree.Imports {
			if path, _ := strconv.Unquote(spec.Path.Value); path == other.Path() && spec.Name != nil {
				return spec.Name.Name
			}
		}
		return other.Name()
	})
}

type weaver struct {
	text  []byte
	out   strings.Builder
	spans []span
}

// copy writes a range of the source with its sites woven.
func (w *weaver) copy(start, end int, sites []*site) {
	for _, one := range sites {
		w.out.Write(w.text[start:one.start])
		w.site(one)
		start = one.end
	}
	w.out.Write(w.text[start:end])
}

func (w *weaver) site(one *site) {
	from := w.out.Len()
	original := func() { w.copy(one.start, one.end, one.children) }
	switch one.kind {
	case hostRemoved:
		fmt.Fprintf(&w.out, "if ergoptiMutant(%d) != %d {\n", one.id, one.mutants[0].ID)
		original()
		w.out.WriteString("\n}")
	case hostReturn:
		w.choices(one, "")
		original()
	case hostUpdated:
		w.out.WriteString("func() {\n")
		w.choices(one, "\nreturn")
		original()
		w.out.WriteString("\n}()")
	case hostExpression:
		fmt.Fprintf(&w.out, "func() %s {\n", one.typed)
		w.choices(one, "")
		w.out.WriteString("return ")
		original()
		w.out.WriteString("\n}()")
	}
	w.spans = append(w.spans, span{from, w.out.Len(), one.mutants})
}

// choices writes one case per mutant, each with the untouched rest of the site.
func (w *weaver) choices(one *site, after string) {
	fmt.Fprintf(&w.out, "switch ergoptiMutant(%d) {\n", one.id)
	for _, choice := range one.mutants {
		fmt.Fprintf(&w.out, "case %d:\n", choice.ID)
		from := w.out.Len()
		if one.kind == hostExpression {
			w.out.WriteString("return ")
		}
		w.out.Write(w.text[one.start:choice.start])
		w.out.WriteString(choice.Replacement)
		w.out.Write(w.text[choice.end:one.end])
		w.spans = append(w.spans, span{from, w.out.Len(), []*located{choice}})
		w.out.WriteString(after + "\n")
	}
	w.out.WriteString("}\n")
}

// refusals types the woven package and returns the mutants its errors lie in.
func (u *unit) refusals(texts map[string]string, spans map[string][]span, imports types.Importer) ([]*located, error) {
	set, trees := token.NewFileSet(), []*ast.File{}
	for path, text := range texts {
		tree, err := parser.ParseFile(set, path, text, parser.SkipObjectResolution)
		if err != nil {
			return nil, fmt.Errorf("the woven source does not parse: %w", err)
		}
		trees = append(trees, tree)
	}
	refused := []*located{}
	for _, err := range typeErrors(u.path, set, trees, imports, nil) {
		// The type checker hands over no other kind of error.
		at := set.Position(err.(types.Error).Pos)
		owners := smallest(spans[at.Filename], at.Offset)
		if owners == nil {
			return nil, fmt.Errorf("the woven source does not compile outside a mutant: %w", err)
		}
		refused = append(refused, owners...)
	}
	return refused, nil
}

// smallest names the mutants of the innermost span holding an offset, else of
// the next one: a mismatch is told where its whole expression starts.
func smallest(spans []span, offset int) []*located {
	var best, next *span
	for index := range spans {
		one := &spans[index]
		if one.start > offset {
			if next == nil || one.start < next.start {
				next = one
			}
		} else if offset < one.end && (best == nil || one.end-one.start < best.end-best.start) {
			best = one
		}
	}
	if best == nil {
		best = next
	}
	if best == nil {
		return nil
	}
	return best.owners
}

// compiles types the package with one mutant written in its place.
func (u *unit) compiles(one *located, imports types.Importer) bool {
	set, trees := token.NewFileSet(), []*ast.File{}
	for _, file := range u.files {
		text := file.text
		if file == one.file {
			text = []byte(string(text[:one.start]) + one.Replacement + string(text[one.end:]))
		}
		tree, err := parser.ParseFile(set, file.path, text, parser.SkipObjectResolution)
		if err != nil {
			return false
		}
		trees = append(trees, tree)
	}
	return len(typeErrors(u.path, set, trees, imports, nil)) == 0
}
