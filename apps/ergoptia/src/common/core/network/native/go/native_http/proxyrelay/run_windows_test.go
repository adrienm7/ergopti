package proxyrelay

import (
	"os"
	"os/exec"
	"testing"
	"time"
)

// TestHelperWaits is the child of the next test: it ends well unless it is ended.
func TestHelperWaits(t *testing.T) {
	if os.Getenv("ERGOPTI_RELAY_WAITS") != "1" {
		t.Skip("helper process")
	}
	time.Sleep(2 * time.Second)
	os.Exit(0)
}

func TestForwardEndsTheChild(t *testing.T) {
	child := exec.Command(os.Args[0], "-test.run=^TestHelperWaits$")
	child.Env = append(os.Environ(), "ERGOPTI_RELAY_WAITS=1")
	child.SysProcAttr = childAttributes()
	if err := child.Start(); err != nil {
		t.Fatal(err)
	}
	forward(child.Process, os.Interrupt)
	if err := child.Wait(); err == nil {
		t.Error("the child went on to its own end")
	}
}
