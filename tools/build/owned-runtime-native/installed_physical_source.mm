// tools/build/owned-runtime-native/installed_physical_source.mm
// Native image/task custody for the fixed signed headless capture bridge.

#import <Foundation/Foundation.h>
#include <Security/Security.h>
#include "InstalledRuntimePublisher.hpp"
extern "C" {
#include <lua.h>
#include <lauxlib.h>
}
#include <dlfcn.h>
#include <fcntl.h>
#include <libproc.h>
#include <mach/mach_time.h>
#include <signal.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <unordered_map>

extern "C" int luaopen_ergopti_installed_source_native(lua_State *state);

namespace {
constexpr size_t chunk_limit = 4096;
constexpr size_t acknowledgement_limit = 65536;
constexpr const char *metatable_name = "ergopti.installed_source.native_owner";
// Each Lua VM of this process stamps its registry once; an owner remembers the
// stamp of the VM that acquired it, so a later VM proves the holder's VM is gone.
constexpr const char *generation_key = "ergopti.installed_source.vm_generation";
// A capture child an earlier VM left has had SIGTERM and stdin EOF; past this
// grace it ignored both and only its exact, identity-checked process is killed.
constexpr uint64_t orphan_kill_grace_ns = 5ull * 1000ull * 1000ull * 1000ull;
NSString *const app_identifier = @"fr.ergopti.ergoptia";
NSString *const module_identifier = @"fr.ergopti.ergoptia.installed-physical-source";

NSData *signed_leaf(SecStaticCodeRef code, NSString *identifier) {
  const auto role = ergoptiplus::installed_publisher::closed_role(identifier.UTF8String);
  if (!role) return nil;
  const auto leaf = ergoptiplus::installed_publisher::detail::leaf(code, *role);
  return leaf ? [NSData dataWithBytes:leaf->data() length:leaf->size()] : nil;
}

NSData *path_leaf(NSString *path, NSString *identifier) {
  SecStaticCodeRef code = nullptr;
  if (SecStaticCodeCreateWithPath((__bridge CFURLRef)[NSURL fileURLWithPath:path], kSecCSDefaultFlags, &code) != errSecSuccess || !code) return nil;
  NSData *leaf = signed_leaf(code, identifier);
  CFRelease(code);
  return leaf;
}

bool process_identity(pid_t pid, proc_bsdinfo &identity) {
  return pid > 1 && proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &identity, sizeof(identity)) == sizeof(identity)
      && identity.pbi_pid == (uint32_t)pid && identity.pbi_start_tvusec < 1000000;
}

bool same_birth(const proc_bsdinfo &left, const proc_bsdinfo &right) {
  return left.pbi_pid == right.pbi_pid && left.pbi_start_tvsec == right.pbi_start_tvsec
      && left.pbi_start_tvusec == right.pbi_start_tvusec && left.pbi_uid == right.pbi_uid;
}

NSData *live_leaf(pid_t pid, NSString *identifier, NSString *expected_path) {
  proc_bsdinfo before{}, after{};
  if (!process_identity(pid, before)) return nil;
  NSDictionary *attributes = @{ (__bridge NSString *)kSecGuestAttributePid: @(pid) };
  SecCodeRef live = nullptr;
  if (SecCodeCopyGuestWithAttributes(nullptr, (__bridge CFDictionaryRef)attributes, kSecCSDefaultFlags, &live) != errSecSuccess || !live) return nil;
  SecStaticCodeRef code = nullptr;
  CFDictionaryRef information = nullptr;
  NSData *leaf = nil;
  if (SecCodeCheckValidity(live, kSecCSStrictValidate, nullptr) == errSecSuccess
      && SecCodeCopyStaticCode(live, kSecCSDefaultFlags, &code) == errSecSuccess && code
      && SecCodeCopySigningInformation(code, kSecCSSigningInformation, &information) == errSecSuccess && information) {
    NSDictionary *fields = (__bridge NSDictionary *)information;
    NSURL *executable = fields[(__bridge NSString *)kSecCodeInfoMainExecutable];
    if ([executable isKindOfClass:[NSURL class]] && [executable.path isEqualToString:expected_path]) {
      leaf = signed_leaf(code, identifier);
    }
  }
  if (information) CFRelease(information);
  if (code) CFRelease(code);
  CFRelease(live);
  return process_identity(pid, after) && same_birth(before, after) ? leaf : nil;
}

bool same_file(const struct stat &left, const struct stat &right) {
  return left.st_dev == right.st_dev && left.st_ino == right.st_ino
      && left.st_mode == right.st_mode && left.st_uid == right.st_uid && left.st_gid == right.st_gid
      && left.st_size == right.st_size && left.st_nlink == right.st_nlink
      && left.st_mtimespec.tv_sec == right.st_mtimespec.tv_sec && left.st_mtimespec.tv_nsec == right.st_mtimespec.tv_nsec
      && left.st_ctimespec.tv_sec == right.st_ctimespec.tv_sec && left.st_ctimespec.tv_nsec == right.st_ctimespec.tv_nsec;
}

bool nonblocking(int descriptor) {
  int flags = fcntl(descriptor, F_GETFL);
  return flags >= 0 && fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) == 0;
}
} // namespace

@interface ErgoptiInstalledSourceOwner : NSObject {
  std::unique_ptr<ergoptiplus::installed_publisher::owner> _publisher;
}
@property(nonatomic, strong) NSString *launcher;
@property(nonatomic, strong) NSString *outerBundle;
@property(nonatomic, strong) NSString *embeddedBundle;
@property(nonatomic, strong) NSString *module;
@property(nonatomic, strong) NSString *embeddedIdentifier;
@property(nonatomic, strong) NSData *leaf;
@property(nonatomic, strong) NSTask *task;
@property(nonatomic, strong) NSPipe *input;
@property(nonatomic, strong) NSPipe *output;
@property(nonatomic, strong) NSPipe *errors;
@property(nonatomic) int image;
@property(nonatomic) struct stat imageIdentity;
@property(nonatomic) struct proc_bsdinfo taskIdentity;
@property(nonatomic) BOOL started;
@property(nonatomic) BOOL stopping;
@property(nonatomic) BOOL finalRequested;
@property(nonatomic) BOOL imageCloseAttempted;
@property(nonatomic) BOOL imageCloseRefused;
@property(nonatomic) BOOL failed;
@property(nonatomic) BOOL closeAttempted;
@property(nonatomic) BOOL closeRefused;
@property(nonatomic) lua_Integer generation;
@property(nonatomic) BOOL orphaned;
@property(nonatomic) uint64_t orphanedAt;
@property(nonatomic) BOOL killSent;
+ (instancetype)acquireRefusing:(const char **)refusal;
- (BOOL)current;
- (BOOL)streamCurrent;
- (BOOL)start;
- (void)requestStop;
- (BOOL)closeTransport;
- (BOOL)retired;
- (void)shutdown;
- (BOOL)closed;
- (void)orphan;
- (const char *)reclaim;
@end

@implementation ErgoptiInstalledSourceOwner
+ (instancetype)acquireRefusing:(const char **)refusal {
  // Each refusal names the proof that failed (field reports 2026-12-14 and 2026-12-16: « identity » alone could
  // not tell a stale runtime, which the reinstall replaces, from an app bundle whose seal broke, which it never does).
  const auto refuse_with = [refusal](const char *check) -> ErgoptiInstalledSourceOwner * { *refusal = check; return nil; };
  if (getuid() == 0 || getuid() != geteuid()) return refuse_with("principal");
  auto publisher = ergoptiplus::installed_publisher::owner::acquire();
  if (!publisher) return refuse_with("runtime");
  NSBundle *embedded = [NSBundle mainBundle];
  if (![embedded.bundleIdentifier isEqualToString:[app_identifier stringByAppendingString:@".hammerspoon"]]) return refuse_with("embedded_identifier");
  NSString *suffix = @"/Contents/Frameworks/ErgoptiaEngine.app";
  NSString *embeddedPath = embedded.bundlePath;
  if (![embeddedPath hasSuffix:suffix]) return refuse_with("embedded_path");
  NSString *outerPath = [embeddedPath substringToIndex:embeddedPath.length - suffix.length];
  NSBundle *outer = [NSBundle bundleWithPath:outerPath];
  if (![outer.bundleIdentifier isEqualToString:app_identifier]) return refuse_with("app_identifier");
  Dl_info moduleInformation{};
  if (dladdr((const void *)&luaopen_ergopti_installed_source_native, &moduleInformation) == 0 || !moduleInformation.dli_fname) return refuse_with("module_path");
  NSString *module = [NSString stringWithUTF8String:moduleInformation.dli_fname];
  NSString *expectedModule = [outerPath stringByAppendingPathComponent:@"Contents/Resources/" ERGOPTI_MACOS_FOLDER @"/adapters/native/installed_physical_source.so"];
  if (![module isEqualToString:expectedModule]) return refuse_with("module_path");
  const auto& approved = publisher->observed_leaf();
  NSData *leaf = [NSData dataWithBytes:approved.data() length:approved.size()];
  if (!leaf) return refuse_with("runtime");
  if (![path_leaf(outerPath, app_identifier) isEqualToData:leaf]) return refuse_with("app_signature");
  if (![path_leaf(embeddedPath, embedded.bundleIdentifier) isEqualToData:leaf]) return refuse_with("embedded_signature");
  if (![path_leaf(module, module_identifier) isEqualToData:leaf]) return refuse_with("module_signature");
  if (![live_leaf(getpid(), embedded.bundleIdentifier, embedded.executablePath) isEqualToData:leaf]) return refuse_with("process_signature");
  ErgoptiInstalledSourceOwner *owner = [[self alloc] init];
  owner.image = -1;
  owner->_publisher = std::move(publisher);
  owner.launcher = outer.executablePath; owner.outerBundle = outerPath;
  owner.embeddedBundle = embeddedPath; owner.embeddedIdentifier = embedded.bundleIdentifier;
  owner.module = module; owner.leaf = leaf;
  owner.image = open(owner.launcher.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK);
  if (owner.image < 0 || fstat(owner.image, &owner->_imageIdentity) != 0
      || !S_ISREG(owner->_imageIdentity.st_mode) || owner->_imageIdentity.st_nlink != 1) return refuse_with("launcher_image");
  if (![owner current]) return refuse_with("changed");
  return owner;
}

- (BOOL)current {
  @synchronized(self) {
    if (_finalRequested || _failed || _imageCloseAttempted || _image < 0 || getuid() == 0 || getuid() != geteuid()
        || !_publisher || !_publisher->current()) return NO;
    struct stat held{}, named{};
    if (fstat(_image, &held) != 0 || lstat(_launcher.fileSystemRepresentation, &named) != 0
        || !same_file(held, _imageIdentity) || !same_file(named, _imageIdentity)
        || ![live_leaf(getpid(), _embeddedIdentifier, [NSBundle mainBundle].executablePath) isEqualToData:_leaf]
        || ![path_leaf(_outerBundle, app_identifier) isEqualToData:_leaf]
        || ![path_leaf(_module, module_identifier) isEqualToData:_leaf]) return NO;
    if (_started && !_stopping && !_closeAttempted) {
      proc_bsdinfo child{};
      if (!_task.running || !process_identity(_task.processIdentifier, child)
          || !same_birth(child, _taskIdentity) || child.pbi_ppid != (uint32_t)getpid()
          || ![live_leaf(_task.processIdentifier, app_identifier, _launcher) isEqualToData:_leaf]) return NO;
    }
    return _publisher->current();
  }
}

- (BOOL)streamCurrent {
  @synchronized(self) {
    if (_stopping || ![self current] || !_started) return NO;
    {
      proc_bsdinfo child{};
      if (!_task.running || !process_identity(_task.processIdentifier, child)
          || !same_birth(child, _taskIdentity) || child.pbi_ppid != (uint32_t)getpid()
          || ![live_leaf(_task.processIdentifier, app_identifier, _launcher) isEqualToData:_leaf]) return NO;
    }
    return YES;
  }
}

- (BOOL)start {
  @synchronized(self) {
    if (![self current]) return NO;
    if (_started) {
      if (![self retired]) return NO;
      _task = nil; _input = nil; _output = nil; _errors = nil;
      _started = NO; _stopping = NO; _closeAttempted = NO;
    }
    if (_stopping) return NO;
    _input = [NSPipe pipe]; _output = [NSPipe pipe]; _errors = [NSPipe pipe];
    _task = [[NSTask alloc] init];
    _task.executableURL = [NSURL fileURLWithPath:_launcher];
    _task.arguments = @[ @"--installed-physical-source" ];
    _task.standardInput = _input; _task.standardOutput = _output; _task.standardError = _errors;
    NSError *failure = nil;
    if (![_task launchAndReturnError:&failure]) { _failed = YES; [self requestStop]; return NO; }
    _started = YES;
    if (!process_identity(_task.processIdentifier, _taskIdentity)
        || !nonblocking(_input.fileHandleForWriting.fileDescriptor)
        || fcntl(_input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != 0
        || !nonblocking(_output.fileHandleForReading.fileDescriptor)
        || !nonblocking(_errors.fileHandleForReading.fileDescriptor) || ![self streamCurrent]) {
      _failed = YES; [self requestStop]; return NO;
    }
    return YES;
  }
}

- (void)requestStop {
  @synchronized(self) {
    if (_stopping) return;
    _stopping = YES;
    // SIGTERM is the source-owned bridge's cooperative native retirement request.
    // The NSTask instance owns the exact child, never a caller numeric PID.
    if (_started && _task.running) [_task terminate];
  }
}

- (BOOL)retired {
  @synchronized(self) {
    if (!_stopping) return NO;
    if (_started) {
      if (_task.running || _task.terminationReason != NSTaskTerminationReasonExit) return NO;
      int status = _task.terminationStatus;
      // These closed bridge outcomes settle child/socket/image custody in source.
      // Any uncontrolled death or explicit debt outcome remains unresolved.
      if (status != 0 && status != 74 && status != 77) return NO;
    }
    return [self closeTransport];
  }
}

// Closes this process's ends of the three pipes once. A refused close is sticky.
- (BOOL)closeTransport {
  @synchronized(self) {
    if (!_closeAttempted) {
      _closeAttempted = YES;
      @try {
        NSMutableArray<NSFileHandle *> *handles = [NSMutableArray array];
        if (_input) [handles addObjectsFromArray:@[_input.fileHandleForWriting, _input.fileHandleForReading]];
        if (_output) [handles addObjectsFromArray:@[_output.fileHandleForReading, _output.fileHandleForWriting]];
        if (_errors) [handles addObjectsFromArray:@[_errors.fileHandleForReading, _errors.fileHandleForWriting]];
        for (NSFileHandle *handle in handles) {
          if (handle.fileDescriptor >= 0) {
            NSError *failure = nil;
            if (![handle closeAndReturnError:&failure]) _closeRefused = YES;
          }
        }
      } @catch (NSException *) { _closeRefused = YES; }
    }
    return !_closeRefused;
  }
}

// The Lua VM that held this owner is gone: nothing will ever drain its pipes or
// ask for its retirement again. Its child gets SIGTERM and, through the closed
// pipes, stdin EOF and EPIPE, so a bridge blocked on a full stdout still ends.
- (void)orphan {
  @synchronized(self) {
    if (_orphaned) return;
    _orphaned = YES;
    _orphanedAt = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
    _finalRequested = YES;
    [self requestStop];
    [self closeTransport];
  }
}

// Drops the custody of an owner whose Lua VM is gone, once its exact child is
// proven gone: NSTask reaped it and no process carries its pid and birth time.
// Its exit status no longer matters: whatever debt it parked died with it, and
// the next bridge re-proves the Core, the Console and the image on its own.
// @return nullptr once dropped, else the stable reason it is still held.
- (const char *)reclaim {
  @synchronized(self) {
    [self orphan];
    if (_started) {
      proc_bsdinfo now{};
      const pid_t pid = _task.processIdentifier;
      const bool alive = _task.running || (process_identity(pid, now) && same_birth(now, _taskIdentity));
      if (alive) {
        if (!_killSent && clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) - _orphanedAt >= orphan_kill_grace_ns
            && process_identity(pid, now) && same_birth(now, _taskIdentity) && now.pbi_ppid == (uint32_t)getpid()) {
          _killSent = YES;
          kill(pid, SIGKILL);
        }
        return "retiring";
      }
    }
    if (![self closeTransport]) return "reclaim_refused";
    if (!_imageCloseAttempted) {
      _imageCloseAttempted = YES;
      if (_image >= 0) {
        if (close(_image) != 0) _imageCloseRefused = YES;
        _image = -1;
      }
      if (!_publisher || !_publisher->release()) _imageCloseRefused = YES;
    }
    return _imageCloseRefused ? "reclaim_refused" : nullptr;
  }
}

- (void)shutdown {
  @synchronized(self) {
    _finalRequested = YES;
    [self requestStop];
  }
}

- (BOOL)closed {
  @synchronized(self) {
    if (!_finalRequested || ![self retired]) return NO;
    if (!_imageCloseAttempted) {
      _imageCloseAttempted = YES;
      if (_image >= 0) {
        if (close(_image) != 0) _imageCloseRefused = YES;
        _image = -1;
      }
      if (!_publisher || !_publisher->release()) _imageCloseRefused = YES;
    }
    return !_imageCloseRefused;
  }
}

- (void)dealloc {
  // Acquired-but-unstarted objects own no child. Live/debt objects are retained
  // by the native registry and are not destroyed by a Lua GC acknowledgement.
  if (!_started && _image >= 0) close(_image);
}
@end

namespace {
std::unordered_map<void *, ErgoptiInstalledSourceOwner *> registry;
ErgoptiInstalledSourceOwner *active_owner = nil;

ErgoptiInstalledSourceOwner *owner_at(lua_State *state, int count = 1) {
  if (lua_gettop(state) != count) { luaL_error(state, "Invalid installed source method arguments"); return nil; }
  void *address = lua_touserdata(state, 1);
  auto found = registry.find(address);
  if (!address || found == registry.end() || lua_rawlen(state, 1) != sizeof(void *)) return nil;
  luaL_checkudata(state, 1, metatable_name);
  return found->second;
}

// The generation luaopen stamped into this VM's registry.
lua_Integer vm_generation(lua_State *state) {
  lua_getfield(state, LUA_REGISTRYINDEX, generation_key);
  const lua_Integer generation = lua_isinteger(state, -1) ? lua_tointeger(state, -1) : 0;
  lua_pop(state, 1);
  return generation;
}

// A refusal is nil plus a stable reason: `held` (this VM already holds the
// owner), `retiring` (the capture child of an earlier VM has not ended yet),
// `reclaim_refused` (closing what an earlier VM left was refused), `identity`
// (the signed bundle, runtime or running process failed its proof; a third
// value names the proof, from ErgoptiInstalledSourceOwner acquireRefusing:) or
// `allocation` (the Lua handle could not be made).
int refuse(lua_State *state, const char *reason) {
  lua_pushnil(state);
  lua_pushstring(state, reason);
  return 2;
}

int acquire(lua_State *state) {
  if (lua_gettop(state) != 0) return luaL_error(state, "Installed source acquisition accepts no arguments");
  const lua_Integer generation = vm_generation(state);
  if (generation <= 0) return luaL_error(state, "Installed source module was not opened in this Lua VM");
  if (active_owner && ![active_owner closed]) {
    // An owner of this very VM is still live: that is the caller's own custody.
    if (!active_owner.orphaned && active_owner.generation == generation) return refuse(state, "held");
    // An earlier VM of this process acquired it and is gone (collected, or a
    // newer generation asks); a reload never called its final shutdown.
    if (const char *held = [active_owner reclaim]) return refuse(state, held);
  }
  active_owner = nil;
  ErgoptiInstalledSourceOwner *owner = nil;
  try {
    const char *check = "unnamed";
    owner = [ErgoptiInstalledSourceOwner acquireRefusing:&check];
    if (!owner) {
      lua_pushnil(state);
      lua_pushstring(state, "identity");
      lua_pushstring(state, check);
      return 3;
    }
    owner.generation = generation;
    // Retain native custody before allocation can refuse the public registry entry.
    active_owner = owner;
    void *address = lua_newuserdatauv(state, sizeof(void *), 0);
    registry.emplace(address, owner);
    luaL_setmetatable(state, metatable_name);
    return 1;
  } catch (...) {
    if (owner) { active_owner = owner; [owner shutdown]; }
    return refuse(state, "allocation");
  }
}

int owns(lua_State *state) { lua_pushboolean(state, owner_at(state) != nil); return 1; }

int current(lua_State *state) { lua_pushboolean(state, [owner_at(state) current]); return 1; }
int start(lua_State *state) { lua_pushboolean(state, [owner_at(state) start]); return 1; }
int request_stop(lua_State *state) { [owner_at(state) requestStop]; return 0; }
int retired(lua_State *state) { lua_pushboolean(state, [owner_at(state) retired]); return 1; }
int shutdown(lua_State *state) { [owner_at(state) shutdown]; return 0; }
int closed(lua_State *state) { lua_pushboolean(state, [owner_at(state) closed]); return 1; }

int read_chunk(lua_State *state) {
  ErgoptiInstalledSourceOwner *owner = owner_at(state);
  if (![owner streamCurrent]) { lua_pushnil(state); return 1; }
  char error[chunk_limit];
  ssize_t errorCount = read(owner.errors.fileHandleForReading.fileDescriptor, error, sizeof(error));
  if (errorCount > 0 || (errorCount < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR)) {
    owner.failed = YES; [owner requestStop]; lua_pushnil(state); return 1;
  }
  char bytes[chunk_limit];
  ssize_t count = read(owner.output.fileHandleForReading.fileDescriptor, bytes, sizeof(bytes));
  if (count > 0 && [owner streamCurrent]) lua_pushlstring(state, bytes, (size_t)count);
  else if (count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) lua_pushliteral(state, "");
  else { owner.failed = YES; [owner requestStop]; lua_pushnil(state); }
  return 1;
}

int write_acknowledgement(lua_State *state) {
  ErgoptiInstalledSourceOwner *owner = owner_at(state, 2);
  size_t length = 0;
  const char *bytes = luaL_checklstring(state, 2, &length);
  if (![owner streamCurrent] || length == 0 || length > acknowledgement_limit) { lua_pushnil(state); return 1; }
  ssize_t count = write(owner.input.fileHandleForWriting.fileDescriptor, bytes, length);
  if (count >= 0 && [owner streamCurrent]) lua_pushinteger(state, count);
  else if (count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR)) lua_pushinteger(state, 0);
  else { owner.failed = YES; [owner requestStop]; lua_pushnil(state); }
  return 1;
}

// Native completion is an observation. Only retired() acknowledges closed custody.
int completion(lua_State *state) {
  ErgoptiInstalledSourceOwner *owner = owner_at(state);
  if (!owner || !owner.started || owner.task.running) { lua_pushnil(state); return 1; }
  int status = owner.task.terminationStatus;
  lua_pushinteger(state, owner.task.terminationReason == NSTaskTerminationReasonExit ? status : 128 + status);
  return 1;
}

// This original host epoch is the producer's mach_absolute_time domain.
// Neither a Lua receipt nor a delivery-time timestamp supplies the timebase.
int clock_information(lua_State *state) {
  ErgoptiInstalledSourceOwner *owner = owner_at(state);
  mach_timebase_info_data_t information{};
  if (![owner current] || mach_timebase_info(&information) != KERN_SUCCESS
      || information.numer == 0 || information.denom == 0 || ![owner current]) {
    lua_pushnil(state); return 1;
  }
  lua_newtable(state);
  lua_pushinteger(state, 1); lua_setfield(state, -2, "version");
  lua_pushliteral(state, "mach_absolute_time"); lua_setfield(state, -2, "domain");
  lua_pushinteger(state, information.numer); lua_setfield(state, -2, "numer");
  lua_pushinteger(state, information.denom); lua_setfield(state, -2, "denom");
  return 1;
}

int collect(lua_State *state) {
  void *address = lua_touserdata(state, 1);
  auto found = registry.find(address);
  // Collection happens when the owning Lua VM closes (a reload or a quit): that
  // VM will never drain or retire this owner, so it is orphaned at once.
  if (found != registry.end()) { [found->second orphan]; registry.erase(found); }
  return 0;
}
} // namespace

extern "C" int luaopen_ergopti_installed_source_native(lua_State *state) {
  if (lua_version(state) != 504) return luaL_error(state, "Installed native source requires the original Lua 5.4 ABI");
  // The process-global owner outlives every Lua VM, so each VM is stamped once;
  // opening the module again in the same VM keeps its stamp.
  static lua_Integer generations = 0;
  lua_getfield(state, LUA_REGISTRYINDEX, generation_key);
  const bool stamped = lua_isinteger(state, -1);
  lua_pop(state, 1);
  if (!stamped) {
    lua_pushinteger(state, ++generations);
    lua_setfield(state, LUA_REGISTRYINDEX, generation_key);
  }
  luaL_newmetatable(state, metatable_name);
  lua_pushcfunction(state, collect); lua_setfield(state, -2, "__gc");
  lua_newtable(state);
  const luaL_Reg methods[] = {{"current", current}, {"start", start}, {"read", read_chunk},
      {"write", write_acknowledgement}, {"request_stop", request_stop}, {"retired", retired},
      {"completion", completion}, {"clock", clock_information}, {"shutdown", shutdown}, {"closed", closed}, {nullptr, nullptr}};
  luaL_setfuncs(state, methods, 0); lua_setfield(state, -2, "__index"); lua_pop(state, 1);
  lua_newtable(state);
  luaL_setfuncs(state, methods, 0);
  lua_pushcfunction(state, owns); lua_setfield(state, -2, "owns");
  lua_pushcfunction(state, acquire); lua_setfield(state, -2, "acquire");
  return 1;
}
