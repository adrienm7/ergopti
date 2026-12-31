// Sources/CPOSIXCompatibility/StopSignalCompatibility.c
// Keeps the signals that come while another thread still registers their listener.

#include "CPOSIXCompatibility.h"

#include <errno.h>
#include <signal.h>

static volatile sig_atomic_t early_signals[NSIG];

static void record_early_signal(int number) { early_signals[number] = 1; }

int ergopti_early_signal_record(int number) {
	if (number <= 0 || number >= NSIG) {
		errno = EINVAL;
		return -1;
	}
	early_signals[number] = 0;
	struct sigaction action = { 0 };
	action.sa_handler = record_early_signal;
	action.sa_flags = SA_RESTART;
	sigemptyset(&action.sa_mask);
	return sigaction(number, &action, NULL);
}

int ergopti_early_signal_settle(int number) {
	struct sigaction action = { 0 };
	if (number <= 0 || number >= NSIG || sigaction(number, NULL, &action) != 0) {
		return -1;
	}
	if (action.sa_handler == record_early_signal) {
		action.sa_handler = SIG_IGN;
		action.sa_flags = 0;
		if (sigaction(number, &action, NULL) != 0) {
			return -1;
		}
	}
	// Read last: whatever came before the signal was ignored is seen here.
	return early_signals[number] != 0;
}
