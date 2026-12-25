/* tools/mutation/swift/shims/CPOSIXCompatibility/kernel/spawn.h
 *
 * Glibc's spawn with macOS's two flags, through the calls the Swift code also uses. */
#ifndef ERGOPTI_LINUX_SPAWN_H
#define ERGOPTI_LINUX_SPAWN_H

#include_next <spawn.h>
#include "CDarwinShim.h"

#define POSIX_SPAWN_START_SUSPENDED ERGOPTI_SPAWN_START_SUSPENDED
#define POSIX_SPAWN_CLOEXEC_DEFAULT ERGOPTI_SPAWN_CLOEXEC_DEFAULT
#define posix_spawn ergopti_shim_spawn
#define posix_spawnattr_setflags ergopti_shim_spawnattr_setflags
#define posix_spawn_file_actions_adddup2 ergopti_shim_actions_adddup2
#define posix_spawn_file_actions_addclose ergopti_shim_actions_addclose
#define posix_spawn_file_actions_addopen ergopti_shim_actions_addopen
#define posix_spawn_file_actions_destroy ergopti_shim_actions_destroy

#endif
