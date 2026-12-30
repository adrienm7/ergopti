/* tools/mutation/swift/shims/CPOSIXCompatibility/OwnedRuntimeSignatureFlag.h
 * The production header reads this flag from Security/SecCode.h, Apple only. */
#ifndef ERGOPTI_OWNED_RUNTIME_SIGNATURE_FLAG_H
#define ERGOPTI_OWNED_RUNTIME_SIGNATURE_FLAG_H
#include <stdint.h>
/* kSecCodeSignatureAdhoc, CSCommon.h */
static inline uint32_t ergopti_owned_runtime_signature_adhoc_flag(void) { return 0x0002u; }
#endif
