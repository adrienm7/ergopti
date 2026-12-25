// tools/mutation/swift/shims/CPOSIXCompatibility/LinuxNative.c
//
// The launcher's C entry points on Linux. flock and the process-exit monitor have
// a kernel call with the same contract, and LinuxProcesses.c answers what the launcher asks
// of processes and connections; the others (codesign, LOCAL_PEERPID peers) stop the process, so no test can pass on a made-up answer.

#define _GNU_SOURCE
#include "CNeedsMac.h"
#include "CPOSIXCompatibility.h"

#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/file.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

int ergopti_flock_compat(int descriptor, int operation) { return flock(descriptor, operation); }

// A pidfd becomes readable when the process exits, as the kqueue descriptor does.
int ergopti_process_exit_monitor_open(pid_t process_identifier, int *error_code) {
	if (error_code != NULL) { *error_code = 0; }
	int descriptor = (int)syscall(SYS_pidfd_open, process_identifier, 0);
	if (descriptor < 0 && error_code != NULL) { *error_code = errno; }
	return descriptor;
}

int ergopti_process_exit_monitor_read(int descriptor, int *raw_wait_status, int *error_code) {
	if (raw_wait_status == NULL || error_code == NULL) {
		if (error_code != NULL) { *error_code = EINVAL; }
		return -1;
	}
	*raw_wait_status = 0;
	*error_code = 0;
	siginfo_t information = { 0 };
	// WNOWAIT leaves the zombie to its owner, as EVFILT_PROC does.
	if (waitid(P_PIDFD, (id_t)descriptor, &information, WEXITED | WNOHANG | WNOWAIT) != 0) {
		*error_code = errno;
		return -1;
	}
	if (information.si_pid == 0) { return 0; }
	*raw_wait_status = information.si_code == CLD_EXITED ? information.si_status << 8
		: information.si_status | (information.si_code == CLD_DUMPED ? 0x80 : 0);
	return 1;
}

#define NEEDS_MAC(type, name, parameters) type name parameters { ergopti_needs_mac(#name); }

// OwnedInstalledConfiguration.h
NEEDS_MAC(ergopti_owned_configuration *, ergopti_owned_configuration_acquire, (void))
NEEDS_MAC(int, ergopti_owned_configuration_observe_route,
	(ergopti_owned_configuration *c, ergopti_owned_configuration_route *r))
NEEDS_MAC(int, ergopti_owned_configuration_capture, (ergopti_owned_configuration *c))
NEEDS_MAC(int, ergopti_owned_configuration_current, (ergopti_owned_configuration *c))
NEEDS_MAC(int, ergopti_owned_configuration_namespace_current, (ergopti_owned_configuration *c))
NEEDS_MAC(int, ergopti_owned_configuration_release, (ergopti_owned_configuration *c))
NEEDS_MAC(int, ergopti_owned_configuration_retired, (ergopti_owned_configuration *c))
NEEDS_MAC(int, ergopti_owned_configuration_destroy, (ergopti_owned_configuration *c))

// OwnedVHDReportSocketIdentity.h
NEEDS_MAC(int, ergopti_vhd_report_channel_peer, (int d, ergopti_vhd_report_peer_identity *o))
NEEDS_MAC(int, ergopti_vhd_report_socket_capture, (int d, struct ergopti_vhd_report_socket_identity *o))
NEEDS_MAC(int, ergopti_vhd_report_socket_matches, (int d, const struct ergopti_vhd_report_socket_identity *o))
NEEDS_MAC(int, ergopti_vhd_report_self_image_capture, (struct ergopti_vhd_report_self_image *o))
NEEDS_MAC(int, ergopti_vhd_report_self_image_matches, (const struct ergopti_vhd_report_self_image *o))

// OwnedListenerEventCompatibility.h: the peer is identified through LOCAL_PEERPID
NEEDS_MAC(int, ergopti_owned_listener_event_create, (ergopti_owned_listener_event **o))
NEEDS_MAC(const char *, ergopti_owned_listener_event_path, (ergopti_owned_listener_event *e))
NEEDS_MAC(int, ergopti_owned_listener_event_descriptor, (ergopti_owned_listener_event *e))
NEEDS_MAC(int, ergopti_owned_listener_event_receive, (ergopti_owned_listener_event *e, ergopti_owned_program *p,
	const char *x, int f, uint64_t d, uint64_t i, uint32_t r, const char *n))
NEEDS_MAC(bool, ergopti_owned_listener_event_destroy, (ergopti_owned_listener_event **o))
NEEDS_MAC(int, ergopti_listener_event_native_fixture, (const char *e, const char *m))
NEEDS_MAC(int, ergopti_listener_event_peer_fixture, (const char *p, const char *n, const char *m))
