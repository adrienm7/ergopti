//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/native_body_test.go
package nativehttp

import (
	"bufio"
	"context"
	"errors"
	"io"
	"os/exec"
	"strings"
	"testing"
	"time"
)

// timedContext is a request whose deadline has not cancelled it yet.
type timedContext struct {
	context.Context
	deadline func() time.Time
}

func (c timedContext) Deadline() (time.Time, bool) { return c.deadline(), true }

func passedContext() context.Context {
	return timedContext{context.Background(), func() time.Time { return time.Now().Add(-time.Hour) }}
}

func cancelledContext() context.Context {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	return ctx
}

// newBody is an answer whose bytes are given and whose worker runs a script.
func newBody(t *testing.T, ctx context.Context, wire, script string) *nativeBody {
	t.Helper()
	command := exec.Command("/bin/sh", "-c", script)
	if err := command.Start(); err != nil {
		t.Fatal(err)
	}
	body := &nativeBody{command: command, reader: bufio.NewReader(strings.NewReader(wire)), idle: time.Minute, context: ctx,
		expected: -1, timer: time.AfterFunc(time.Minute, func() {}), physicalRetire: func() {}}
	t.Cleanup(func() { body.Close() })
	return body
}

func sameFailure(err, want error) bool {
	if want == nil || err == nil {
		return err == want
	}
	return err.Error() == want.Error()
}

func TestFrameAnswersItsTagAndPayloadOrNothing(t *testing.T) {
	for name, c := range map[string]struct {
		wire    string
		ctx     context.Context
		tag     byte
		payload string
		failure error
	}{
		"payload":              {wireFrame('D', "hello"), context.Background(), 'D', "hello", nil},
		"tag alone":            {wireFrame('D', ""), context.Background(), 'D', "", nil},
		"no size":              {"\x00\x00", context.Background(), 0, "", fail("protocol")},
		"empty":                {"\x00\x00\x00\x00", context.Background(), 0, "", fail("protocol")},
		"too large":            {"\x00\x01\x00\x01D", context.Background(), 0, "", fail("protocol")},
		"cut short":            {wireFrame('D', "hello")[:8], context.Background(), 0, "", fail("protocol")},
		"past the deadline":    {"", passedContext(), 0, "", context.DeadlineExceeded},
		"cancelled":            {"", cancelledContext(), 0, "", context.Canceled},
		"cut by a cancel":      {wireFrame('D', "hello")[:8], cancelledContext(), 0, "", context.Canceled},
		"cut by a late answer": {wireFrame('D', "hello")[:8], passedContext(), 0, "", context.DeadlineExceeded},
	} {
		tag, payload, err := newBody(t, c.ctx, c.wire, "exit 0").frame()
		if tag != c.tag || string(payload) != c.payload || !sameFailure(err, c.failure) {
			t.Errorf("%s: %q %q %v", name, tag, payload, err)
		}
	}
}

func TestTerminalIsOneWholeVerdict(t *testing.T) {
	refusal := func(reason string) string { return `{"version":1,"success":false,"reason":"` + reason + `"}` }
	staged := func(success, reason, stage string) string {
		return `{"version":1,"success":` + success + `,"reason":"` + reason + `","native_refusal_stage":"` + stage + `"}`
	}
	background := context.Background()
	inAnHour := timedContext{background, func() time.Time { return time.Now().Add(time.Hour) }}
	for name, c := range map[string]struct {
		payload, rest, script string
		ctx                   context.Context
		timedOut              bool
		failure               error
	}{
		"success":                {wireSuccess, "", "exit 0", background, false, nil},
		"later deadline":         {wireSuccess, "", "exit 0", inAnHour, false, nil},
		"named refusal":          {refusal("offline"), "", "exit 3", background, false, fail("offline")},
		"another version":        {strings.Replace(wireSuccess, "1", "2", 1), "", "exit 0", background, false, fail("protocol")},
		"unknown reason":         {refusal("weather"), "", "exit 0", background, false, fail("protocol")},
		"success with a reason":  {strings.Replace(wireSuccess, "complete", "offline", 1), "", "exit 0", background, false, fail("protocol")},
		"refusal called success": {refusal("complete"), "", "exit 0", background, false, fail("protocol")},
		"success with a stage":   {staged("true", "unavailable", "native_policy_load"), "", "exit 0", background, false, fail("protocol")},
		"unknown stage":          {staged("false", "unavailable", "native_weather"), "", "exit 0", background, false, fail("protocol")},
		"stage of another":       {staged("false", "offline", "native_policy_load"), "", "exit 0", background, false, fail("protocol")},
		"not an object":          {"[]", "", "exit 0", background, false, fail("protocol")},
		"bytes after it":         {wireSuccess, "x", "exit 0", background, false, fail("protocol")},
		"failed exit":            {wireSuccess, "", "exit 1", background, false, fail("protocol")},
		"cancelled":              {wireSuccess, "", "exit 0", cancelledContext(), false, context.Canceled},
		"out of time":            {wireSuccess, "", "exit 0", passedContext(), false, context.DeadlineExceeded},
		"idle":                   {wireSuccess, "", "exit 0", background, true, fail("deadline")},
	} {
		body := newBody(t, c.ctx, c.rest, c.script)
		body.timedOut.Store(c.timedOut)
		if err := body.terminal([]byte(c.payload)); !sameFailure(err, c.failure) || body.complete.Load() != (c.failure == nil) {
			t.Errorf("%s: %v, complete=%v", name, err, body.complete.Load())
		}
	}
	for reason, stage := range map[string]string{"unavailable": "native_policy_load", "protocol": protocolStage(t)} {
		var native *Error
		err := newBody(t, background, "", "exit 0").terminal([]byte(staged("false", reason, stage)))
		if !errors.As(err, &native) || native.Reason != reason || native.NativeFailureStage != stage {
			t.Errorf("%s at %s: %+v", reason, stage, native)
		}
	}
}

func TestReadAnswersNoByteWithAFailureAndEndsItsWorker(t *testing.T) {
	const hold, gone = "exec sleep 60", "exit 1"
	const offline = `{"version":1,"success":false,"reason":"offline"}`
	background := context.Background()
	hello := wireFrame('D', "hello")
	for name, c := range map[string]struct {
		wire     string
		script   string
		expected int64
		ctx      context.Context
		failure  error
	}{
		"cancelled":               {hello, hold, -1, cancelledContext(), context.Canceled},
		"no frame":                {"", hold, -1, background, fail("protocol")},
		"refused":                 {wireFrame('C', offline), gone, -1, background, fail("offline")},
		"unknown frame":           {wireFrame('X', "hello"), hold, -1, background, fail("protocol")},
		"empty data":              {wireFrame('D', ""), hold, -1, background, fail("protocol")},
		"past its length":         {hello + wireFrame('C', wireSuccess), hold, 4, background, fail("protocol")},
		"whole, then more":        {hello + wireFrame('D', "x"), hold, 5, background, fail("protocol")},
		"whole, then its verdict": {hello + wireFrame('D', wireSuccess), "exit 0", 5, background, fail("protocol")},
		"whole, then refused":     {hello + wireFrame('C', offline), gone, 5, background, fail("offline")},
		"whole, then nothing":     {hello, hold, 5, passedContext(), context.DeadlineExceeded},
	} {
		body := newBody(t, c.ctx, c.wire, c.script)
		body.expected = c.expected
		if count, err := body.Read(make([]byte, 9)); count != 0 || !sameFailure(err, c.failure) {
			t.Errorf("%s: %d, %v", name, count, err)
		}
		if body.command.ProcessState == nil || !body.closed.Load() {
			t.Errorf("%s: the worker is still running", name)
		}
	}
	short := newBody(t, background, wireFrame('D', "hell")+wireFrame('C', wireSuccess), "exit 0")
	short.expected = 5
	if count, err := short.Read(make([]byte, 9)); count != 4 || err != nil {
		t.Errorf("a first part: %d, %v", count, err)
	}
	if count, err := short.Read(make([]byte, 9)); count != 0 || !sameFailure(err, fail("protocol")) || !short.closed.Load() {
		t.Errorf("a body cut short: %d, %v", count, err)
	}
}

func TestSmallReadsLoseNothingAndEmptyOnesWaitForNothing(t *testing.T) {
	body := newBody(t, context.Background(), wireFrame('D', "ab")+wireFrame('C', wireSuccess), "exit 0")
	if count, err := body.Read(nil); count != 0 || err != nil || body.reader.Buffered() != 0 {
		t.Errorf("an empty read: %d, %v, %d bytes taken", count, err, body.reader.Buffered())
	}
	for _, want := range []string{"a", "b"} {
		one := make([]byte, 1)
		if count, err := body.Read(one); count != 1 || err != nil || string(one) != want {
			t.Errorf("one byte: %d %q %v", count, one, err)
		}
	}
	if count, err := body.Read(make([]byte, 1)); count != 0 || err != io.EOF {
		t.Errorf("the end: %d, %v", count, err)
	}
}
