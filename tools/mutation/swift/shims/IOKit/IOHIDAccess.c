// tools/mutation/swift/shims/IOKit/IOHIDAccess.c

#include "IOHIDAccess.h"

#include <stdio.h>
#include <stdlib.h>

// The status NeedsMac.swift uses for the same event.
#define NEEDS_MAC_EXIT_STATUS 86

static void needs_mac(const char *entry) {
	fprintf(stderr, "needs-mac: %s\n", entry);
	fflush(stderr);
	_Exit(NEEDS_MAC_EXIT_STATUS);
}

IOHIDAccessType IOHIDCheckAccess(IOHIDRequestType request) {
	(void)request;
	needs_mac("IOHIDCheckAccess");
	return kIOHIDAccessTypeUnknown;
}

bool IOHIDRequestAccess(IOHIDRequestType request) {
	(void)request;
	needs_mac("IOHIDRequestAccess");
	return false;
}
