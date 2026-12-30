// tools/mutation/swift/shims/IOKit/IOHIDAccess.c

#include "IOHIDAccess.h"

#include "CNeedsMac.h"

IOHIDAccessType IOHIDCheckAccess(IOHIDRequestType request) {
	(void)request;
	ergopti_needs_mac("IOHIDCheckAccess");
}

bool IOHIDRequestAccess(IOHIDRequestType request) {
	(void)request;
	ergopti_needs_mac("IOHIDRequestAccess");
}
