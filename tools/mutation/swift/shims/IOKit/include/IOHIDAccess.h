/* tools/mutation/swift/shims/IOKit/include/IOHIDAccess.h
 * Values of IOKit/hidsystem/IOHIDLib.h; both calls stop the process. */
#ifndef ERGOPTI_IOKIT_SHIM_H
#define ERGOPTI_IOKIT_SHIM_H
#include <stdbool.h>
#include <stdint.h>
typedef enum { kIOHIDRequestTypePostEvent, kIOHIDRequestTypeListenEvent } IOHIDRequestType;
typedef enum { kIOHIDAccessTypeGranted, kIOHIDAccessTypeDenied, kIOHIDAccessTypeUnknown } IOHIDAccessType;
IOHIDAccessType IOHIDCheckAccess(IOHIDRequestType request);
bool IOHIDRequestAccess(IOHIDRequestType request);
#endif
