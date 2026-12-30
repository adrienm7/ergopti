/* apps/ergoptia/src/macos/launcher/Tests/CPOSIXCompatibilityTests/exit_monitor_test.c
 *
 * MODULE: Process Exit Monitor Tests
 * DESCRIPTION:
 * The launcher learns that a program it owns has ended from one kernel event
 * queue: a single registration for the exit of one process, then reads that
 * never wait. This test stands for the kernel: it checks what is registered,
 * then answers each way the kernel can, and the monitor must report the exit
 * status, or why there is none, and never keep a queue it refused.
 *
 * FEATURES & RATIONALE:
 * 1. A call that succeeds leaves junk in errno, as the standard allows: only the
 *    errno of the call that failed may be reported.
 * 2. No process is watched here: the calls a Linux host has not are defined below.
 */
#include "c_cases.h"
#include "CPOSIXCompatibility.h"

#include <stdbool.h>
#include <sys/file.h>

enum { JUNK = EXDEV, FAILURE = 77, WATCHED = 700, UNSET = -7 };

static struct {
	int queue;
	int queue_error;
	int answer;
	int error;
	struct kevent event;
	int registrations;
	int reads;
	int closed;
	bool armed;
} g_kernel;

/* What the runtime does at the end of the process is none of the test's. */
static void disarm(void)
{
	g_kernel.armed = false;
}

static void arm(int queue, int answer, int error)
{
	static bool registered = false;
	if (!registered) CHECK(atexit(disarm) == 0);
	registered = true;
	memset(&g_kernel, 0, sizeof(g_kernel));
	g_kernel.queue = queue;
	g_kernel.answer = answer;
	g_kernel.error = error;
	g_kernel.closed = -1;
	g_kernel.armed = true;
	errno = JUNK;
}

int kqueue(void)
{
	errno = g_kernel.queue < 0 ? g_kernel.queue_error : JUNK;
	return g_kernel.queue;
}

int kevent(int queue, const struct kevent *changes, int change_count, struct kevent *events,
	int event_count, const struct timespec *timeout)
{
	CHECK(queue == g_kernel.queue);
	if (changes != NULL) {
		++g_kernel.registrations;
		CHECK(change_count == 1 && events == NULL && event_count == 0 && timeout == NULL);
		CHECK(changes->ident == WATCHED && changes->filter == EVFILT_PROC);
		/* Added, enabled and one shot; the exit and its status. */
		CHECK(changes->flags == 0x0015 && changes->fflags == 0x84000000u);
		CHECK(changes->data == 0 && changes->udata == NULL);
	} else {
		++g_kernel.reads;
		CHECK(change_count == 0 && events != NULL && event_count == 1);
		/* A missing timeout would wait for the exit. */
		CHECK(timeout != NULL && timeout->tv_sec == 0 && timeout->tv_nsec == 0);
		if (g_kernel.answer > 0) *events = g_kernel.event;
	}
	errno = g_kernel.answer < 0 ? g_kernel.error : JUNK;
	return g_kernel.answer;
}

int __real_close(int descriptor);
int __wrap_close(int descriptor)
{
	if (!g_kernel.armed) return __real_close(descriptor);
	CHECK(g_kernel.closed == -1);
	g_kernel.closed = descriptor;
	errno = JUNK;
	return 0;
}

static int g_locked;
static int g_lock_answer;
int flock(int descriptor, int operation)
{
	CHECK(descriptor == 9 && operation == (LOCK_EX | LOCK_NB));
	++g_locked;
	return g_lock_answer;
}

static void the_lock_is_the_kernel_s(void)
{
	static const int answers[] = {0, -1};
	for (size_t index = 0; index < 2; ++index) {
		g_lock_answer = answers[index];
		CHECK(ergopti_flock_compat(9, LOCK_EX | LOCK_NB) == answers[index]);
	}
	CHECK(g_locked == 2);
}

/* Descriptor 0 is a queue like another. */
static void one_exit_is_registered(void)
{
	static const int queues[] = {0, 1, 12};
	for (size_t index = 0; index < 3; ++index)
		for (int told = 0; told < 2; ++told) {
			ROW("queue %d, error wanted %d", queues[index], told);
			arm(queues[index], 0, 0);
			int error = UNSET;
			CHECK(ergopti_process_exit_monitor_open(WATCHED, told ? &error : NULL) == queues[index]);
			CHECK(error == (told ? 0 : UNSET));
			CHECK(g_kernel.registrations == 1 && g_kernel.reads == 0 && g_kernel.closed == -1);
		}
}

static void a_refused_registration_keeps_no_queue(void)
{
	for (int told = 0; told < 2; ++told) {
		ROW("error wanted %d", told);
		int error = UNSET;
		arm(-1, 0, 0);
		g_kernel.queue_error = FAILURE;
		CHECK(ergopti_process_exit_monitor_open(WATCHED, told ? &error : NULL) == -1);
		CHECK(error == (told ? FAILURE : UNSET));
		CHECK(g_kernel.registrations == 0 && g_kernel.closed == -1);
		error = UNSET;
		arm(12, -1, ESRCH);
		CHECK(ergopti_process_exit_monitor_open(WATCHED, told ? &error : NULL) == -1);
		/* The reason is the registration's, not what closing the queue left. */
		CHECK(error == (told ? ESRCH : UNSET));
		CHECK(g_kernel.registrations == 1 && g_kernel.closed == 12);
	}
}

/* One answer of the kernel, and what the monitor says of it. */
typedef struct Reading {
	int answer;
	int kernel_error;
	uint16_t flags;
	uint32_t facts;
	intptr_t data;
	int result;
	int status;
	int error;
} Reading;
static const Reading READINGS[] = {
	/* Nothing yet. */
	{0, 0, 0, 0, 0, 0, 0, 0},
	{-1, FAILURE, 0, 0, 0, -1, 0, FAILURE},
	/* Exited with 0 and with 9, killed by signal 9. */
	{1, 0, 0x0010, 0x84000000u, 0, 1, 0, 0},
	{1, 0, 0x0010, 0x84000000u, 0x0900, 1, 0x0900, 0},
	{1, 0, 0x0010, 0x84000000u, 9, 1, 9, 0},
	/* Only the low twenty bits are the status. */
	{1, 0, 0x0010, 0x84000000u, 0x7ff00900, 1, 0x00900, 0},
	{1, 0, 0x0010, 0x84000000u, 0x000fffff, 1, 0x000fffff, 0},
	/* The kernel reports an error as an event, with its number or without. */
	{1, 0, 0x4010, 0x84000000u, ESRCH, -1, 0, ESRCH},
	{1, 0, 0x4000, 0, 0, -1, 0, EIO},
	{1, 0, 0x4000, 0, 1, -1, 0, 1},
	/* An exit without its status proves nothing. */
	{1, 0, 0x0010, 0x80000000u, 0x0900, -1, 0, EPROTO}
};

static void every_answer_of_the_kernel(void)
{
	for (size_t index = 0; index < sizeof(READINGS) / sizeof(READINGS[0]); ++index) {
		const Reading *row = &READINGS[index];
		ROW("reading %zu", index);
		arm(12, row->answer, row->kernel_error);
		g_kernel.event = (struct kevent){WATCHED, EVFILT_PROC, row->flags, row->facts, row->data, NULL};
		int status = UNSET, error = UNSET;
		CHECK(ergopti_process_exit_monitor_read(12, &status, &error) == row->result);
		CHECK(status == row->status && error == row->error);
		CHECK(g_kernel.reads == 1 && g_kernel.registrations == 0 && g_kernel.closed == -1);
	}
}

static void a_reading_needs_both_answers(void)
{
	int status = UNSET, error = UNSET;
	arm(12, 0, 0);
	CHECK(ergopti_process_exit_monitor_read(12, NULL, &error) == -1);
	CHECK(error == EINVAL);
	CHECK(ergopti_process_exit_monitor_read(12, &status, NULL) == -1);
	CHECK(status == UNSET);
	CHECK(ergopti_process_exit_monitor_read(12, NULL, NULL) == -1);
	CHECK(g_kernel.reads == 0);
}

static const CCase tests[] = {
		{"the lock is the kernel's", the_lock_is_the_kernel_s},
		{"one exit is registered", one_exit_is_registered},
		{"a refused registration keeps no queue", a_refused_registration_keeps_no_queue},
		{"every answer of the kernel", every_answer_of_the_kernel},
		{"a reading needs both answers", a_reading_needs_both_answers},
	};
RUN_CASES(tests)
