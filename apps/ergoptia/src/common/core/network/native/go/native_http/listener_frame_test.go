//go:build darwin || linux

package nativehttp

import (
	"errors"
	"io"
	"testing"
)

// scriptedGuardian fails at a chosen step and otherwise ends as told.
type scriptedGuardian struct {
	write, half, read error
	extra             int
	received          string
}

func (g *scriptedGuardian) Write(frame []byte) (int, error) {
	g.received += string(frame)
	return len(frame), g.write
}
func (g *scriptedGuardian) CloseWrite() error        { return g.half }
func (g *scriptedGuardian) Read([]byte) (int, error) { return g.extra, g.read }

func TestPublicationNeedsEveryStep(t *testing.T) {
	broken := errors.New("broken")
	for name, c := range map[string]struct {
		guardian scriptedGuardian
		accepted bool
	}{
		"whole":        {scriptedGuardian{read: io.EOF}, true},
		"unwritten":    {scriptedGuardian{write: broken, read: io.EOF}, false},
		"not ended":    {scriptedGuardian{half: broken, read: io.EOF}, false},
		"one more":     {scriptedGuardian{extra: 1, read: io.EOF}, false},
		"broken end":   {scriptedGuardian{read: broken}, false},
		"no end given": {scriptedGuardian{}, false},
	} {
		err := publishFrame(&c.guardian, []byte("frame"))
		if (err == nil) != c.accepted || c.guardian.received != "frame" {
			t.Errorf("%s: %v after %q", name, err, c.guardian.received)
		}
	}
}
