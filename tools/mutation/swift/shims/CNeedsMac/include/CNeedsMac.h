// tools/mutation/swift/shims/CNeedsMac/include/CNeedsMac.h

#ifndef CNEEDSMAC_H
#define CNEEDSMAC_H

/// Ends the process, naming a native call Linux has no equivalent for.
__attribute__((noreturn)) void ergopti_needs_mac(const char *entry);

#endif
