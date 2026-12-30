// Sources/CPOSIXCompatibility/include/CPOSIXCompatibility.h

#ifndef ERGOPTI_C_POSIX_COMPATIBILITY_H
#define ERGOPTI_C_POSIX_COMPATIBILITY_H

#include <signal.h>
#include <stddef.h>
#include <sys/types.h>

#if defined(__APPLE__)
// Public macOS DHCP APIs are not exported by the SystemConfiguration umbrella.
#include <SystemConfiguration/SCDynamicStoreCopyDHCPInfo.h>
#endif

#include "OwnedProgramCompatibility.h"
#include "OwnedChildReapingCompatibility.h"
#include "OwnedInstalledConfiguration.h"
#include "LoopbackListenerCompatibility.h"
#include "OwnedImageAliasCompatibility.h"
#include "OwnedSuspendedImageCompatibility.h"
#include "OwnedListenerEventCompatibility.h"
#include "OwnedRuntimeSignatureCompatibility.h"

/// Returns one when a signal still has its default effect, zero when something handles it, minus one on native error.
static inline int ergopti_signal_disposition_is_default(int number) {
	struct sigaction disposition = { 0 };
	if (sigaction(number, NULL, &disposition) != 0) {
		return -1;
	}
	return disposition.sa_handler == SIG_DFL;
}

/// Records a signal instead of its effect, until settled. Zero on success, minus one on native error.
int ergopti_early_signal_record(int number);
/// Ignores the signal from now on, unless a listener took its place meanwhile. One when it came since the
/// recording began, zero when it did not, minus one on native error.
int ergopti_early_signal_settle(int number);

int ergopti_flock_compat(int descriptor, int operation);
int ergopti_process_exit_monitor_open(pid_t process_identifier, int *error_code);
int ergopti_process_exit_monitor_read(
	int descriptor,
	int *raw_wait_status,
	int *error_code
);

#include "OwnedVHDReportSocketIdentity.h"
#endif
