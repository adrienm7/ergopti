//go:build !windows

package main

import (
	"bytes"
	"os"
	"os/exec"
	"strings"
	"testing"
)

// The owner reads stderr as events: a usage text there would be one too many.
func TestProgramPrintsOneEventForAnUnknownOption(t *testing.T) {
	child := exec.Command(os.Args[0], "-test.run=^TestProgram$")
	child.Env = append(os.Environ(), "ERGOPTI_TEST_COMMAND_LINE="+strings.Join([]string{"relay", "probe", "--password", "x"}, "\n"))
	var stderr bytes.Buffer
	child.Stderr = &stderr
	child.Run()
	if child.ProcessState.ExitCode() != 2 || stderr.String() != programPrefix+"relay_refused invalid_arguments\n" {
		t.Errorf("exit %d, stderr %q", child.ProcessState.ExitCode(), stderr.String())
	}
}
