// tools/mutation/swift/shims/CNeedsMac/CNeedsMac.c
//
// MODULE: CNeedsMac
// DESCRIPTION:
// The only body a shimmed native call may have when Linux holds no equivalent:
// stop the process with one marker line. A shim that returned a plausible value
// would answer for the code under test and turn a surviving mutant green, so a
// test that gets here is recorded as "needs a Mac" and never scored. The launcher
// often starts its own workers, whose errors a test may read as its own: the mark
// is therefore also a file beside the program, when a mutation run asks for it.

#include "include/CNeedsMac.h"

#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum { NEEDS_MAC_EXIT_STATUS = 86, PATH_BYTES = 4096 };

static void leave_mark(void) {
	char path[PATH_BYTES];
	ssize_t length = readlink("/proc/self/exe", path, sizeof path - 32);
	if (length <= 0) return;
	path[length] = '\0';
	for (char *slash; (slash = strrchr(path, '/')) != NULL; *slash = '\0') {
		strcpy(slash, "/mutation-active");
		if (access(path, F_OK) != 0) continue;
		strcpy(slash, "/mutation-needs-mac");
		int descriptor = open(path, O_CREAT | O_WRONLY | O_CLOEXEC, 0600);
		if (descriptor >= 0) close(descriptor);
		return;
	}
}

void ergopti_needs_mac(const char *entry) {
	leave_mark();
	fprintf(stderr, "needs-mac: %s\n", entry);
	fflush(stderr);
	_Exit(NEEDS_MAC_EXIT_STATUS);
}
