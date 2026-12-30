// tools/mutation/go/module.go

package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"go/ast"
	"go/importer"
	"go/parser"
	"go/token"
	"go/types"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// listed is the part of `go list -json` the tool reads.
type listed struct {
	ImportPath, Dir, Name, Export, ForTest string
	GoFiles, CgoFiles, Deps                []string
	Module                                 *struct{ Main bool }
}

type loaded struct {
	units    []*unit
	binaries []binary
	importer types.Importer
}

// unit is one package: its files as written, and what the type checker says.
type unit struct {
	path, name, folder string
	files              []*source
	set                *token.FileSet
	info               *types.Info
}

type source struct {
	path string
	text []byte
	tree *ast.File
}

const testBinary = ".test"

func loadModule(folder, modfile string) (*loaded, error) {
	arguments := []string{"list", "-json=ImportPath,Dir,Name,Export,ForTest,GoFiles,CgoFiles,Deps,Module", "-deps", "-test", "-export"}
	if modfile != "" {
		arguments = append(arguments, "-modfile="+modfile)
	}
	arguments = append(append(arguments, "./..."), switchImports...)
	command := exec.Command("go", arguments...)
	command.Dir, command.Stderr, command.Env = folder, os.Stderr, targetEnvironment()
	output, err := command.Output()
	if err != nil {
		return nil, fmt.Errorf("go list: %w", err)
	}
	result, exports := &loaded{}, map[string]string{}
	folders, dependencies := map[string]string{}, map[string][]string{}
	decoder := json.NewDecoder(strings.NewReader(string(output)))
	for {
		var entry listed
		if err := decoder.Decode(&entry); errors.Is(err, io.EOF) {
			break
		} else if err != nil {
			return nil, err
		}
		if strings.HasSuffix(entry.ImportPath, testBinary) {
			dependencies[strings.TrimSuffix(entry.ImportPath, testBinary)] = entry.Deps
			continue
		}
		if entry.ForTest != "" {
			continue
		}
		exports[entry.ImportPath] = entry.Export
		if entry.Module == nil || !entry.Module.Main {
			continue
		}
		folders[entry.ImportPath] = entry.Dir
		result.units = append(result.units, newUnit(entry))
	}
	for _, one := range result.units {
		if used, tested := dependencies[one.path]; tested {
			result.binaries = append(result.binaries, binary{one.path, one.folder, own(used, folders)})
		}
	}
	result.importer = importer.ForCompiler(token.NewFileSet(), "gc", func(path string) (io.ReadCloser, error) {
		return os.Open(exports[path])
	})
	return result, nil
}

// targetEnvironment lists for another system while the tool itself runs here.
func targetEnvironment() []string {
	environment := os.Environ()
	for from, to := range map[string]string{"ERGOPTI_MUTATION_SYSTEM": "GOOS", "ERGOPTI_MUTATION_CGO": "CGO_ENABLED"} {
		if value := os.Getenv(from); value != "" {
			environment = append(environment, to+"="+value)
		}
	}
	return environment
}

// own keeps the module's packages of a test binary, whose names carry the
// binary they were rebuilt for ("path [path.test]").
func own(dependencies []string, folders map[string]string) []string {
	kept, seen := []string{}, map[string]bool{}
	for _, name := range dependencies {
		name, _, _ = strings.Cut(name, " ")
		if folders[name] != "" && !seen[name] {
			seen[name] = true
			kept = append(kept, name)
		}
	}
	return kept
}

func newUnit(entry listed) *unit {
	result := &unit{path: entry.ImportPath, name: entry.Name, folder: entry.Dir}
	for _, name := range append(append([]string{}, entry.GoFiles...), entry.CgoFiles...) {
		result.files = append(result.files, &source{path: filepath.Join(entry.Dir, name)})
	}
	return result
}

// check reads, parses and types the package as it stands on disk.
func (u *unit) check(imports types.Importer) error {
	u.set = token.NewFileSet()
	trees := []*ast.File{}
	for _, file := range u.files {
		text, err := os.ReadFile(file.path)
		if err != nil {
			return err
		}
		tree, err := parser.ParseFile(u.set, file.path, text, parser.SkipObjectResolution)
		if err != nil {
			return err
		}
		file.text, file.tree = text, tree
		trees = append(trees, tree)
	}
	u.info = &types.Info{
		Types: map[ast.Expr]types.TypeAndValue{},
		Defs:  map[*ast.Ident]types.Object{},
		Uses:  map[*ast.Ident]types.Object{},
	}
	return errors.Join(typeErrors(u.path, u.set, trees, imports, u.info)...)
}

// typeErrors types some files and returns every error rather than the first.
func typeErrors(path string, set *token.FileSet, trees []*ast.File, imports types.Importer, info *types.Info) []error {
	var found []error
	config := types.Config{Importer: imports, FakeImportC: true, Error: func(err error) { found = append(found, err) }}
	// The first error is also returned; the list above already holds it.
	_, _ = config.Check(path, set, trees, info)
	return found
}
