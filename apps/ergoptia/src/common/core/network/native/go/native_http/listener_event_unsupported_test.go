//go:build !darwin && !linux

package nativehttp

import (
	"os"
	"testing"
)

const (
	eventNonce  = "ERGOPTI_OLLAMA_LISTENER_EVENT"
	eventSocket = "ERGOPTI_OLLAMA_LISTENER_SOCKET"
)

// The listener event exists on macOS and Linux: here, being asked for one is an
// error, whichever variable asks, and nothing asked is none.
func TestListenerEventIsUnavailable(t *testing.T) {
	for name, asked := range map[string][]string{
		"nothing": nil, "nonce": {eventNonce}, "socket": {eventSocket}, "both": {eventNonce, eventSocket},
	} {
		t.Run(name, func(t *testing.T) {
			for _, variable := range []string{eventNonce, eventSocket} {
				// Setenv first: it puts back what the host had.
				t.Setenv(variable, "")
				os.Unsetenv(variable)
			}
			for _, variable := range asked {
				t.Setenv(variable, "")
			}
			for step, err := range map[string]error{"prepare": PrepareListenerEvent(), "publish": PublishListenerBound(nil)} {
				if asked == nil && err != nil {
					t.Errorf("%s: %v", step, err)
				}
				if asked != nil && (err == nil || err.Error() != "Native listener event unavailable") {
					t.Errorf("%s: %v", step, err)
				}
			}
			if err := CloseListenerEvent(); err != nil {
				t.Error(err)
			}
		})
	}
}
