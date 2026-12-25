// tools/mutation/swift/shims/CPOSIXCompatibility/LinuxNative.c
//
// The launcher's C entry points on Linux. flock and the process-exit monitor have
// a kernel call with the same contract; the others (libproc, codesign, suspended
// spawn, SO_NOSIGPIPE peers) stop the process, so no test can pass on a made-up answer.

#define _GNU_SOURCE
#include "CPOSIXCompatibility.h"

#include <errno.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/file.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

// The status NeedsMac.swift uses for the same event.
#define NEEDS_MAC_EXIT_STATUS 86

__attribute__((noreturn)) static void needs_mac(const char *entry) {
	fprintf(stderr, "needs-mac: %s\n", entry);
	fflush(stderr);
	_Exit(NEEDS_MAC_EXIT_STATUS);
}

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

#define NEEDS_MAC(type, name, parameters) type name parameters { needs_mac(#name); }

// OwnedProgramCompatibility.h
NEEDS_MAC(int, ergopti_owned_program_create_private_session, (void))
NEEDS_MAC(ergopti_owned_program_observation, ergopti_owned_program_observe, (pid_t p))
NEEDS_MAC(ergopti_owned_program_observation, ergopti_owned_program_prepared_identity, (ergopti_owned_program *o))
NEEDS_MAC(ergopti_owned_program_observation, ergopti_owned_program_active_identity, (ergopti_owned_program *o))
NEEDS_MAC(int, ergopti_owned_program_prepare,
	(const char *e, char *const a[], char *const v[], ergopti_owned_program **o))
NEEDS_MAC(int, ergopti_owned_program_prepare_with_tty,
	(const char *e, char *const a[], char *const v[], int t, ergopti_owned_program **o))
NEEDS_MAC(int, ergopti_owned_program_prepare_with_tty_source,
	(const char *e, char *const a[], char *const v[], int t, int s, ergopti_owned_program **o))
NEEDS_MAC(int, ergopti_owned_query_prepare,
	(const char *e, char *const a[], char *const v[], int out, int err, ergopti_owned_program **o))
NEEDS_MAC(int, ergopti_owned_stream_prepare,
	(const char *e, char *const a[], char *const v[], int in, int out, int err,
		ergopti_owned_stream_inheritance i, void *l, ergopti_owned_program **o))
NEEDS_MAC(ergopti_owned_program_receipt, ergopti_owned_program_activate, (ergopti_owned_program *o))
NEEDS_MAC(int, ergopti_owned_program_request_stream_stop, (ergopti_owned_program *o))
NEEDS_MAC(ergopti_owned_program_receipt, ergopti_owned_program_cancel, (ergopti_owned_program *o))
NEEDS_MAC(ergopti_owned_program_receipt, ergopti_owned_program_poll, (ergopti_owned_program *o))
NEEDS_MAC(bool, ergopti_owned_program_destroy, (ergopti_owned_program **o))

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

// LoopbackListenerCompatibility.h, OwnedSuspendedImageCompatibility.h
NEEDS_MAC(int, ergopti_listener_discover, (int s, const char *e, uint64_t d, uint64_t i, uint32_t r,
	ergopti_listener_identity *o))
NEEDS_MAC(int, ergopti_listener_discover_diagnostic, (int s, const char *e, uint64_t d, uint64_t i, uint32_t r,
	ergopti_listener_identity *o, ergopti_listener_diagnostic *g))
NEEDS_MAC(void, ergopti_listener_known_peer_diagnostic, (pid_t p, const char *e, uint64_t d, uint64_t i,
	ergopti_listener_peer_diagnostic *l, ergopti_listener_peer_diagnostic *h))
NEEDS_MAC(int, ergopti_listener_validate, (int s, const char *e, const ergopti_listener_identity *x, uint32_t r,
	ergopti_listener_identity *o))
NEEDS_MAC(int, ergopti_suspended_image_validate, (const char *e, const ergopti_listener_identity *x, uint32_t r,
	ergopti_listener_identity *o))
NEEDS_MAC(int, ergopti_active_image_validate, (const char *e, const ergopti_listener_identity *x, uint32_t r,
	ergopti_listener_identity *o))
NEEDS_MAC(int, ergopti_owned_suspended_image_validate, (ergopti_owned_program *p, const char *e, int f, uint64_t d,
	uint64_t i, uint32_t r, ergopti_listener_identity *o))
NEEDS_MAC(int, ergopti_owned_active_image_validate, (ergopti_owned_program *p, const char *e, int f, uint64_t d,
	uint64_t i, uint32_t r, ergopti_listener_identity *o))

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
