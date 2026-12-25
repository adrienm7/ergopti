// tools/mutation/go/main.go

// Command mutation lists the mutants of every package of one Go module and
// weaves those the types allow into one copy of each file, behind a switch read
// from the environment. One compiled test binary then answers for all of them.
//
//	go run . <module folder> [<go.mod to use instead of the module's>]
//
// It prints one JSON answer. ERGOPTI_MUTATION_SYSTEM names another GOOS, whose
// build constraints then choose the files.
package main

import (
	"encoding/json"
	"fmt"
	"os"
)

// answer is what the JavaScript lane reads.
type answer struct {
	Mutants []*mutant `json:"mutants"`
	// Files are the sources this system builds.
	Files []string `json:"files"`
	// Overlay holds the woven sources by absolute path.
	Overlay map[string]string `json:"overlay"`
	// Binaries are the packages with tests, each with the packages it runs.
	Binaries []binary `json:"binaries"`
}

type binary struct {
	Package string   `json:"package"`
	Folder  string   `json:"folder"`
	Uses    []string `json:"uses"`
}

func run(folder, modfile string) (*answer, error) {
	module, err := loadModule(folder, modfile)
	if err != nil {
		return nil, err
	}
	result := &answer{Mutants: []*mutant{}, Overlay: map[string]string{}, Binaries: module.binaries}
	for _, unit := range module.units {
		if err := unit.check(module.importer); err != nil {
			return nil, err
		}
		found := unit.list(len(result.Mutants))
		if err := unit.weave(found, module.importer, result.Overlay); err != nil {
			return nil, err
		}
		for _, file := range unit.files {
			result.Files = append(result.Files, file.path)
		}
		for _, one := range found {
			result.Mutants = append(result.Mutants, one.mutant)
		}
	}
	return result, nil
}

func main() {
	if len(os.Args) != 2 && len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: mutation <module folder> [<go.mod>]")
		os.Exit(2)
	}
	modfile := ""
	if len(os.Args) == 3 {
		modfile = os.Args[2]
	}
	result, err := run(os.Args[1], modfile)
	if err == nil {
		err = json.NewEncoder(os.Stdout).Encode(result)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "mutation:", err)
		os.Exit(1)
	}
}
