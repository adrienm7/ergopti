package proxyrelay

import (
	"errors"
	"fmt"
	"reflect"
	"strings"
	"syscall"
	"testing"
	"unsafe"
)

// answer is what the stand-in for InitializeSecurityContextW gives one leg.
type answer struct {
	status uintptr
	token  []byte
	// length is what the call says of the token, when it is not the token's own.
	length *uint32
}

// signIn stands in for secur32.dll: it notes what each call was given and
// answers as planned, so that no real logon session decides a test.
type signIn struct {
	calls               []string
	acquired, completed uintptr
	answers             []answer
}

func (s *signIn) note(format string, values ...any) {
	s.calls = append(s.calls, fmt.Sprintf(format, values...))
}

func (s *signIn) said() string {
	said := strings.Join(s.calls, "\n")
	s.calls = nil
	return said
}

func text(wide *uint16) string {
	length := 0
	for *(*uint16)(unsafe.Add(unsafe.Pointer(wide), 2*length)) != 0 {
		length++
	}
	return syscall.UTF16ToString(unsafe.Slice(wide, length))
}

func described(list *secBufferDesc) string {
	if list == nil {
		return "none"
	}
	said := fmt.Sprintf("v%d n%d t%d", list.version, list.count, list.buffers.bufferType)
	if list.buffers.buffer == nil {
		return said
	}
	return said + fmt.Sprintf(" %q", unsafe.Slice(list.buffers.buffer, list.buffers.length))
}

func (s *signIn) acquire(principal uintptr, name *uint16, use, logon, data, key, argument uintptr, credentials *secHandle, _ uintptr) uintptr {
	s.note("acquire %s use %d, unused %d %d %d %d %d", text(name), use, principal, logon, data, key, argument)
	*credentials = secHandle{7, 8}
	return s.acquired
}

func (s *signIn) initialize(credentials, current *secHandle, target *uint16, asked, reserved, order uintptr,
	input *secBufferDesc, reservedToo uintptr, context *secHandle, output *secBufferDesc, _, _ uintptr) uintptr {
	s.note("step %v from %v to %s asks %#x order %#x in %s out %s, unused %d %d",
		*credentials, current, text(target), asked, order, described(input), described(output), reserved, reservedToo)
	next := s.answers[0]
	s.answers = s.answers[1:]
	*context = secHandle{9, 10}
	if next.token != nil {
		output.buffers.buffer, output.buffers.length = &next.token[0], uint32(len(next.token))
	}
	if next.length != nil {
		output.buffers.length = *next.length
	}
	return next.status
}

func (s *signIn) complete(context *secHandle, output *secBufferDesc) uintptr {
	s.note("complete %v %s", *context, described(output))
	return s.completed
}

func (s *signIn) delete(context *secHandle) uintptr {
	s.note("delete %v", *context)
	return 0
}

func (s *signIn) free(credentials *secHandle) uintptr {
	s.note("free %v", *credentials)
	return 0
}

func (s *signIn) release(buffer *byte) uintptr {
	if buffer == nil {
		s.note("release nothing")
	} else {
		s.note("release %q", *buffer)
	}
	return 0
}

// standIn puts a Go function in the place of one procedure for one test. The
// calls stay direct ones of a LazyProc, which is what keeps the memory behind
// their pointers alive, so the address is replaced and not the call.
func standIn(t *testing.T, procedure **syscall.LazyProc, function any) {
	t.Helper()
	stand := syscall.NewLazyDLL("kernel32.dll").NewProc("GetTickCount")
	if err := stand.Find(); err != nil {
		t.Fatal(err)
	}
	found := (*syscall.Proc)(reflect.ValueOf(stand).Elem().FieldByName("proc").UnsafePointer())
	address := reflect.ValueOf(found).Elem().FieldByName("addr")
	*(*uintptr)(unsafe.Pointer(address.UnsafeAddr())) = syscall.NewCallback(function)
	real := *procedure
	*procedure = stand
	t.Cleanup(func() { *procedure = real })
}

func withSignIn(t *testing.T, answers ...answer) *signIn {
	t.Helper()
	s := &signIn{answers: answers}
	standIn(t, &procAcquireCredentialsHandleW, s.acquire)
	standIn(t, &procInitializeSecurityContextW, s.initialize)
	standIn(t, &procCompleteAuthToken, s.complete)
	standIn(t, &procDeleteSecurityContext, s.delete)
	standIn(t, &procFreeCredentialsHandle, s.free)
	standIn(t, &procFreeContextBuffer, s.release)
	return s
}

func opened(t *testing.T, scheme Scheme) SecurityContext {
	t.Helper()
	security, err := DefaultAuthenticator().NewContext(scheme, "proxy.example")
	if err != nil || security == nil {
		t.Fatalf("no context: %v, %v", security, err)
	}
	return security
}

// refused checks the reason a user is told and the cause a developer finds.
func refused(t *testing.T, err error, reason, cause string) {
	t.Helper()
	if err == nil || ReasonOf(err) != reason {
		t.Fatalf("%v, not %s", err, reason)
	}
	found := errors.Unwrap(err)
	if cause == "" && found != nil || cause != "" && (found == nil || found.Error() != cause) {
		t.Errorf("the cause is %v, not %q", found, cause)
	}
}

func same(t *testing.T, got, want string) {
	t.Helper()
	if got != want {
		t.Errorf("calls:\n%s\nwanted:\n%s", got, want)
	}
}

func TestSSPIProceduresExist(t *testing.T) {
	for _, procedure := range []*syscall.LazyProc{procAcquireCredentialsHandleW, procInitializeSecurityContextW,
		procCompleteAuthToken, procDeleteSecurityContext, procFreeCredentialsHandle, procFreeContextBuffer} {
		if err := procedure.Find(); err != nil {
			t.Errorf("%q: %v", procedure.Name, err)
		}
	}
}

func TestSSPIAnswersBothSchemes(t *testing.T) {
	for scheme, answered := range map[Scheme]bool{SchemeNegotiate: true, SchemeNTLM: true, "basic": false} {
		if DefaultAuthenticator().Supports(scheme) != answered {
			t.Errorf("%s is answered: %v", scheme, !answered)
		}
	}
}

func TestSSPIExchange(t *testing.T) {
	s := withSignIn(t, answer{status: 0x90312, token: []byte("first")}, answer{token: []byte("second")})
	security := opened(t, SchemeNegotiate)
	same(t, s.said(), "acquire Negotiate use 2, unused 0 0 0 0 0")
	const step = "step {7 8} from %s to HTTP/proxy.example asks 0x900 order 0x10 in %s out v0 n1 t2, unused 0 0\nrelease %s"
	for _, leg := range [][5]string{
		{"", "first", "<nil>", "none", `'f'`},
		// One byte is a challenge too.
		{"c", "second", "&{9 10}", `v0 n1 t2 "c"`, `'s'`},
	} {
		token, err := security.Step([]byte(leg[0]))
		if err != nil || string(token) != leg[1] {
			t.Fatalf("leg %q: %q, %v", leg[0], token, err)
		}
		same(t, s.said(), fmt.Sprintf(step, leg[2], leg[3], leg[4]))
	}
	token, err := security.Step([]byte("more"))
	if token != nil {
		t.Errorf("a complete context answered %q", token)
	}
	refused(t, err, RefusalSignInRejected, "")
	same(t, s.said(), "")
	security.Close()
	same(t, s.said(), "delete {9 10}\nfree {7 8}")
}

func TestSSPIClosesAContextThatNeverStarted(t *testing.T) {
	s := withSignIn(t)
	security := opened(t, SchemeNTLM)
	same(t, s.said(), "acquire NTLM use 2, unused 0 0 0 0 0")
	security.Close()
	same(t, s.said(), "free {7 8}")
}

func TestSSPITokens(t *testing.T) {
	nothing, some := uint32(0), uint32(4)
	for name, c := range map[string]struct {
		given answer
		want  []byte
	}{
		"none":       {answer{status: 0x90312}, nil},
		"one byte":   {answer{status: 0x90312, token: []byte("x")}, []byte("x")},
		"empty":      {answer{status: 0x90312, token: []byte("x"), length: &nothing}, nil},
		"no address": {answer{status: 0x90312, length: &some}, nil},
	} {
		t.Run(name, func(t *testing.T) {
			s := withSignIn(t, c.given)
			token, err := opened(t, SchemeNTLM).Step(nil)
			if err != nil || !reflect.DeepEqual(token, c.want) {
				t.Errorf("%#v, %v", token, err)
			}
			if released := strings.Contains(s.said(), "release"); released != (c.given.token != nil) {
				t.Errorf("the buffer of Windows was released: %v", released)
			}
		})
	}
}

func TestSSPICompletesWhatWindowsAsksToComplete(t *testing.T) {
	for _, c := range []struct {
		status uintptr
		done   bool
	}{{0x90313, true}, {0x90314, false}} {
		t.Run(fmt.Sprintf("%#x", c.status), func(t *testing.T) {
			s := withSignIn(t, answer{status: c.status, token: []byte("t")}, answer{status: 0x90312})
			security := opened(t, SchemeNTLM)
			if token, err := security.Step(nil); err != nil || string(token) != "t" {
				t.Fatalf("%q, %v", token, err)
			}
			if said := s.said(); !strings.Contains(said, "\ncomplete {9 10} v0 n1 t2 \"t\"\n") {
				t.Errorf("not completed:\n%s", said)
			}
			if _, err := security.Step([]byte("next")); (err != nil) != c.done {
				t.Errorf("another leg answered %v", err)
			}
		})
	}
}

func TestSSPIRefusals(t *testing.T) {
	t.Run("credentials", func(t *testing.T) {
		withSignIn(t).acquired = 0x8009030E
		security, err := DefaultAuthenticator().NewContext(SchemeNTLM, "proxy.example")
		if security != nil {
			t.Errorf("a context without credentials: %v", security)
		}
		refused(t, err, RefusalSignInUnavailable, "sspi credentials unavailable")
	})
	t.Run("host", func(t *testing.T) {
		withSignIn(t)
		_, err := DefaultAuthenticator().NewContext(SchemeNTLM, "proxy\x00.example")
		refused(t, err, RefusalInvalidArguments, syscall.EINVAL.Error())
	})
	t.Run("library", func(t *testing.T) {
		withSignIn(t)
		real := secur32
		t.Cleanup(func() { secur32 = real })
		secur32 = syscall.NewLazyDLL("ergopti-no-such-library.dll")
		_, err := DefaultAuthenticator().NewContext(SchemeNTLM, "proxy.example")
		refused(t, err, RefusalSignInUnavailable, secur32.Load().Error())
	})
	t.Run("leg", func(t *testing.T) {
		s := withSignIn(t, answer{status: 0x8009030C, token: []byte("kept")})
		security := opened(t, SchemeNTLM)
		token, err := security.Step(nil)
		if token != nil {
			t.Errorf("a refused leg answered %q", token)
		}
		refused(t, err, RefusalSignInUnavailable, "sspi context refused")
		security.Close()
		if said := s.said(); !strings.HasSuffix(said, "\nrelease 'k'\nfree {7 8}") {
			t.Errorf("calls:\n%s", said)
		}
	})
	t.Run("completion", func(t *testing.T) {
		withSignIn(t, answer{status: 0x90313, token: []byte("t")}).completed = 0x80090302
		_, err := opened(t, SchemeNTLM).Step(nil)
		refused(t, err, RefusalSignInUnavailable, "sspi completion refused")
	})
}
