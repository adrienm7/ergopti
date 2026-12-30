//go:build !windows

package main

import (
	"bytes"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"strings"
	"testing"
)

const programPrefix = "ergopti-proxy-relay: "

// runLine runs one command line and returns its exit code, stdout and events.
func runLine(stdin io.Reader, line ...string) (int, string, string) {
	var stdout, stderr bytes.Buffer
	code := run(line, stdin, &stdout, &stderr)
	return code, stdout.String(), stderr.String()
}

// without drops one option and its value from a command line.
func without(line []string, option string) []string {
	kept := []string{}
	for index := 0; index < len(line); index++ {
		if line[index] == option {
			index++
			continue
		}
		kept = append(kept, line[index])
	}
	return kept
}

// with puts options right after the mode.
func with(line []string, options ...string) []string {
	return append(append([]string{line[0]}, options...), line[1:]...)
}

func TestEachModeRefusesWhatItDoesNotRead(t *testing.T) {
	proxy := openProxy(t)
	probe := []string{"probe", "--upstream", proxy, "--authority", "a:443", "--dial-timeout-ms", "9000", "--handshake-timeout-ms", "9000"}
	running := []string{"run", "--upstream", proxy, "--variable", "RELAY", "--dial-timeout-ms", "9000", "--handshake-timeout-ms", "9000", "--idle-timeout-ms", "9000", "--", "true"}
	listen := []string{"listen", "--upstream", proxy, "--dial-timeout-ms", "9000", "--handshake-timeout-ms", "9000", "--idle-timeout-ms", "9000"}
	const invalid = programPrefix + "relay_refused invalid_arguments\n"
	const life = programPrefix + "relay_started\n" + programPrefix + "relay_stopped\n"
	for _, c := range []struct {
		name   string
		line   []string
		code   int
		events string
	}{
		{"probe", probe, 0, programPrefix + "relay_probe_not_needed\n"},
		{"probe with an idle time", with(probe, "--idle-timeout-ms", "1"), 2, invalid},
		{"probe with a variable", with(probe, "--variable", "RELAY"), 2, invalid},
		{"probe with a command", append(append([]string{}, probe...), "true"), 2, invalid},
		{"probe without a dial time", without(probe, "--dial-timeout-ms"), 2, invalid},
		{"probe with a negative dial time", with(without(probe, "--dial-timeout-ms"), "--dial-timeout-ms", "-1"), 2, invalid},
		{"probe with a negative handshake time", with(without(probe, "--handshake-timeout-ms"), "--handshake-timeout-ms", "-1"), 2, invalid},
		{"probe without an upstream", without(probe, "--upstream"), 2, programPrefix + "relay_refused upstream_invalid\n"},
		{"unknown option", with(probe, "--password", "x"), 2, invalid},
		{"unknown mode", append([]string{"serve"}, probe[1:]...), 2, invalid},
		{"no mode", nil, 2, invalid},
		{"run", running, 0, life},
		{"run with an authority", with(running, "--authority", "a:443"), 2, invalid},
		{"run without a variable", without(running, "--variable"), 2, invalid},
		{"run without a command", running[:len(running)-2], 2, invalid},
		{"run without an idle time", without(running, "--idle-timeout-ms"), 2, invalid},
		{"run with an invalid variable", with(without(running, "--variable"), "--variable", "9"), 2, invalid},
		{"run with a missing command", append(append([]string{}, running[:len(running)-1]...), "/nonexistent/child"), 3, programPrefix + "relay_refused child_start_failed\n"},
		{"listen", listen, 0, life},
		{"listen without a dial time", without(listen, "--dial-timeout-ms"), 2, invalid},
	} {
		code, stdout, events := runLine(strings.NewReader(""), c.line...)
		if code != c.code || events != c.events || (stdout != "") != (c.code == 0 && c.line[0] != "run") {
			t.Errorf("%s: exit %d, stdout %q, events %q", c.name, code, stdout, events)
		}
	}
}

func TestSmallestProbeTimesAreRead(t *testing.T) {
	line := []string{"probe", "--upstream", openProxy(t), "--authority", "a:443", "--dial-timeout-ms", "1", "--handshake-timeout-ms", "1"}
	// One millisecond may be too short to answer, but it is a valid time.
	if code, stdout, _ := runLine(nil, line...); code == exitInvalidArguments || stdout == "" {
		t.Errorf("exit %d, stdout %q", code, stdout)
	}
}

func TestProbeEventsNameTheOutcome(t *testing.T) {
	refusing := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Proxy-Authenticate", "NTLM")
		w.WriteHeader(http.StatusProxyAuthRequired)
	}))
	defer refusing.Close()
	line := []string{"probe", "--upstream", refusing.URL, "--authority", "a:443", "--dial-timeout-ms", "9000", "--handshake-timeout-ms", "9000"}
	code, stdout, events := runLine(nil, line...)
	if code != 3 || stdout != `{"schema":1,"status":"refused","reason":"ntlm_requires_windows"}`+"\n" || events != programPrefix+"relay_probe_refused ntlm_requires_windows\n" {
		t.Errorf("exit %d, stdout %q, events %q", code, stdout, events)
	}
	code, stdout, events = runLine(nil, append(without(line, "--authority"), "--authority", "no port")...)
	if code != 2 || !strings.Contains(stdout, `"reason":"invalid_arguments"`) || events != programPrefix+"relay_probe_refused invalid_arguments\n" {
		t.Errorf("exit %d, stdout %q, events %q", code, stdout, events)
	}
}

type closedOwner struct{}

func (closedOwner) Write([]byte) (int, error) { return 0, io.ErrClosedPipe }

func TestListenExitsThreeWithoutItsOwner(t *testing.T) {
	var events bytes.Buffer
	line := []string{"listen", "--upstream", openProxy(t), "--dial-timeout-ms", "9000", "--handshake-timeout-ms", "9000", "--idle-timeout-ms", "9000"}
	if code := run(line, strings.NewReader(""), closedOwner{}, &events); code != 3 || events.String() != programPrefix+"relay_refused relay_listen_failed\n" {
		t.Errorf("exit %d, events %q", code, events.String())
	}
}

// TestProgram is the program itself, started by the next test.
func TestProgram(t *testing.T) {
	line := os.Getenv("ERGOPTI_TEST_COMMAND_LINE")
	if line == "" {
		t.Skip("child process")
	}
	os.Args = strings.Split(line, "\n")
	main()
}

func TestProgramReadsItsArgumentsAndReturnsTheChildsCode(t *testing.T) {
	proxy := openProxy(t)
	child := exec.Command(os.Args[0], "-test.run=^TestProgram$")
	child.Env = append(os.Environ(), "ERGOPTI_TEST_COMMAND_LINE="+strings.Join([]string{"relay", "run", "--upstream", proxy, "--variable", "FIRST", "--variable", "SECOND",
		"--dial-timeout-ms", "9000", "--handshake-timeout-ms", "9000", "--idle-timeout-ms", "9000", "--",
		"/bin/sh", "-c", `echo "$FIRST"; [ "$FIRST" = "$SECOND" ] && read line && echo "$line" && exit 7`}, "\n"))
	child.Stdin = strings.NewReader("typed\n")
	var stdout, stderr bytes.Buffer
	child.Stdout, child.Stderr = &stdout, &stderr
	child.Run()
	lines := strings.Split(stdout.String(), "\n")
	if child.ProcessState.ExitCode() != 7 || len(lines) != 3 || lines[1] != "typed" || !strings.HasPrefix(lines[0], "http://ergopti:") {
		t.Fatalf("exit %d, stdout %q, stderr %q", child.ProcessState.ExitCode(), stdout.String(), stderr.String())
	}
	if strings.Contains(stderr.String(), "127.0.0.1") || !strings.Contains(stderr.String(), "relay_stopped") {
		t.Errorf("stderr %q", stderr.String())
	}
}

func TestVariablesPrintAsAList(t *testing.T) {
	names := variables{"a"}
	names.Set("b")
	if names.String() != "[a b]" {
		t.Errorf("variables %s", names.String())
	}
}
