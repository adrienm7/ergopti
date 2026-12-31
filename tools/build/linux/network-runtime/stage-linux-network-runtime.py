#!/usr/bin/env python3
# tools/build/linux/network-runtime/stage-linux-network-runtime.py

"""Stage the build host's actual AppImage network runtime, then admit its ABI.

The recipient supplies glibc, GLib and the C++ runtime, so the build host must
be the oldest supported Ubuntu LTS: {tools.build}/linux/check-elf-glibc-ceiling.cjs
proves that ceiling on the packaged image. It does not bundle a CA store,
alter desktop settings, or claim PAC/session delivery. Only trusted build-host
package files are inspected with ldd.
"""

import argparse
import ctypes
from contextlib import contextmanager
import json
import os
from pathlib import Path
import re
import shutil
import selectors
import signal
import stat
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (the generated projection)

ROOT = repo_root()
sys.path.insert(0, str(ROOT))
from tools.lib.host.git_bash import bash_executable  # noqa: E402


class RuntimeRefused(RuntimeError):
    """A fixed, private-output-free packaging refusal."""


# The one line a refusal prints: its fixed reason, never a filename, a setting
# or native output. The supervisor relays its worker's line only in this
# shape, so a red packaging job names the check that refused.
REFUSAL_PREFIX = "Native network packaging refused"
REFUSAL_LINE = re.compile(
    r"Native network packaging refused: [A-Z][A-Za-z0-9 ,;:'()/._+-]{0,200}\."
)


def refusal_line(reason):
    """The printed refusal for one fixed reason."""
    return f"{REFUSAL_PREFIX}: {reason}"


# Linux kernel child ownership and a WNOWAIT-reserved session leader fence
# every signal; capability refusal never substitutes a closure receipt.

_STAGE_DEADLINE = None
_DESTINATION_ROOT = None


def parse_process_fact(pid, raw):
    head, separator, tail = raw.rpartition(b") ")
    fields = tail.split()
    if (
        not separator
        or len(fields) < 20
        or not head.startswith(str(pid).encode("ascii") + b" (")
        or not re.fullmatch(rb"[A-Za-z]", fields[0])
        or not re.fullmatch(rb"(?:0|[1-9][0-9]*)", fields[1])
    ):
        raise RuntimeRefused("Native process observation refused.")
    try:
        return {
            "state": fields[0].decode("ascii"),
            "parent": int(fields[1]),
            "group": int(fields[2]),
            "session": int(fields[3]),
            "birth": int(fields[19]),
        }
    except (ValueError, UnicodeError) as error:
        raise RuntimeRefused("Native process observation refused.") from error


def process_fact(pid):
    return parse_process_fact(pid, Path(f"/proc/{pid}/stat").read_bytes())


def current_proc_owner():
    # NSpid is emitted from the mounted proc namespace through the task's
    # active namespace. Exactly one PID prevents an ancestor-view alias even
    # when its numeric owner happens to equal this process's getpid().
    owner = os.getpid()
    with Path("/proc/self/status").open("rb") as source:
        status = source.read(65537)
    lines = [line for line in status.splitlines() if line.startswith(b"NSpid:")]
    if (
        len(status) > 65536
        or len(lines) != 1
        or lines[0].split() != [b"NSpid:", str(owner).encode("ascii")]
    ):
        raise RuntimeRefused("Native process census PID view unavailable.")
    return parse_process_fact(owner, Path("/proc/self/stat").read_bytes())


def process_census():
    # One complete kernel-stat census serves both group and parent ownership.
    # This single-threaded helper is the sole reaper; children remain visible
    # until its waitpid. PPID identifies candidates, never destructive authority:
    # the existing waitid/WNOWAIT reservations still fence every signal/reap.
    result = {}
    try:
        before = current_proc_owner()
        for entry in Path("/proc").iterdir():
            if not entry.name.isdigit():
                continue
            if not re.fullmatch(r"[1-9][0-9]*", entry.name):
                raise RuntimeRefused("Native process census schema refused.")
            pid = int(entry.name)
            if pid in result:
                raise RuntimeRefused("Native process census schema refused.")
            try:
                fact = process_fact(pid)
            except (FileNotFoundError, ProcessLookupError):
                # A vanished entry (ENOENT, or ESRCH for a process that exits
                # during the read) is the same narrow exception admitted by
                # the original group census. Denials/unknown reads still fail.
                continue
            result[pid] = fact
        after = current_proc_owner()
    except OSError as error:
        raise RuntimeRefused("Native process census unavailable.") from error
    owner = result.get(os.getpid())
    if owner is None or owner["birth"] != before["birth"] or owner["birth"] != after["birth"]:
        raise RuntimeRefused("Native process census owner unavailable.")
    return result


def direct_children():
    owner = os.getpid()
    return sorted(pid for pid, fact in process_census().items() if fact["parent"] == owner)


def observe_child(pid):
    result = os.waitid(os.P_PID, pid, os.WEXITED | os.WNOHANG | os.WNOWAIT)
    if result is not None and (
        result.si_pid != pid or result.si_code not in {os.CLD_EXITED, os.CLD_KILLED, os.CLD_DUMPED}
    ):
        raise RuntimeRefused("Native child terminal observation refused.")
    return result


def has_running_threads(pid):
    # A leader whose main thread alone has exited shows "Z" while its other
    # threads still run, and only a signal ends them.
    try:
        return len(os.listdir(f"/proc/{pid}/task")) > 1
    except (FileNotFoundError, ProcessLookupError):
        return False


def group_live_members(group):
    # Only kernel stat fields are observed, never foreign argv/environment/paths.
    return [
        pid
        for pid, fact in process_census().items()
        if fact["group"] == group
        and fact["session"] == group
        and (
            fact["state"] not in {"Z", "X", "x"}
            or (fact["state"] == "Z" and has_running_threads(pid))
        )
    ]


def subreaper(enabled=None):
    libc = ctypes.CDLL(None, use_errno=True)
    native = libc.prctl
    native.restype = ctypes.c_int
    native.argtypes = [ctypes.c_int, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong]
    value = ctypes.c_int()
    address = ctypes.cast(ctypes.byref(value), ctypes.c_void_p).value
    if native(37, address, 0, 0, 0) != 0:
        raise RuntimeRefused("Native child ownership unavailable.")
    old = value.value
    if enabled is not None and native(36, int(enabled), 0, 0, 0) != 0:
        raise RuntimeRefused("Native child ownership unavailable.")
    return old


def command_label(arguments):
    """The program a refused command ran, as this stager names it.

    The executable's own name, or the $0 label of a bash -c step; never an
    argument, a path or what the command printed.
    """
    program = Path(str(arguments[0])).name
    if program == "bash" and len(arguments) > 3 and arguments[1] == "-c":
        program = Path(str(arguments[3])).name
    if Path(str(arguments[0])).name.startswith("python") and len(arguments) > 1:
        program = Path(str(arguments[1])).name
    return program if re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,63}", program) else "unnamed"


def run(arguments, *, env=None, budget_seconds=20, pass_fds=()):
    if sys.platform != "linux" or not hasattr(os, "WNOWAIT") or direct_children():
        raise RuntimeRefused("Exclusive native command ownership unavailable.")
    group_live_members(os.getpid())  # Refuse unavailable census before acquisition.
    old_subreaper = None
    cancelled = False
    old_handlers = {}
    process = None
    leader_birth = None
    captures = [bytearray(), bytearray()]
    selector = None
    primary = None
    status = None

    def cleanup(action):
        nonlocal primary
        try:
            action()
        except BaseException:
            # Resource cleanup must not replace an earlier deadline/refusal.
            # This private command owner publishes no admission with debt.
            if primary is None:
                primary = RuntimeRefused("Native command resource cleanup refused.")
            sys.stderr.write("Native command resource cleanup refused; owned inputs retained.\n")

    def collect_signal(signum, frame):
        nonlocal cancelled
        cancelled = True

    def reserved_leader():
        nonlocal leader_birth
        observed = observe_child(process.pid)
        fact = process_fact(process.pid)
        if leader_birth is None:
            leader_birth = fact["birth"]
        if (
            fact["birth"] != leader_birth
            or fact["group"] != process.pid
            or fact["session"] != process.pid
        ):
            raise RuntimeRefused("Native command reservation lost.")
        return observed

    def drain(timeout):
        for key, _ in selector.select(timeout):
            block = os.read(key.fd, 65536)
            if not block:
                selector.unregister(key.fileobj)
            else:
                captures[key.data].extend(block)
                if len(captures[key.data]) > 1048576:
                    raise RuntimeRefused("Native command output bound exceeded.")

    try:
        for signum in [signal.SIGINT, signal.SIGTERM]:
            old_handlers[signum] = signal.signal(signum, collect_signal)
        old_subreaper = subreaper(True)
        selector = selectors.DefaultSelector()
        deadline = time.monotonic() + budget_seconds
        if _STAGE_DEADLINE is not None:
            deadline = min(deadline, _STAGE_DEADLINE)
        if cancelled or time.monotonic() >= deadline:
            raise RuntimeRefused("Native packaging deadline refused.")
        inherited = list(pass_fds)
        if _DESTINATION_ROOT is not None:
            root_current()
            inherited.append(_DESTINATION_ROOT["fd"])
        inherited = tuple(dict.fromkeys(inherited))
        if any(not stat.S_ISDIR(os.fstat(descriptor).st_mode) for descriptor in inherited):
            raise RuntimeRefused("Native directory capability refused.")
        process = subprocess.Popen(
            arguments,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            start_new_session=True,
            pass_fds=inherited,
        )
        leader = process_fact(process.pid)
        leader_birth = leader["birth"]
        reserved_leader()
        for index, stream in enumerate([process.stdout, process.stderr]):
            os.set_blocking(stream.fileno(), False)
            selector.register(stream, selectors.EVENT_READ, index)
        while True:
            if cancelled or time.monotonic() >= deadline:
                raise RuntimeRefused("Native packaging command deadline or cancellation refused.")
            observed = reserved_leader()
            drain(min(0.05, max(0, deadline - time.monotonic())))
            if observed is not None and not selector.get_map():
                status = (
                    observed.si_status if observed.si_code == os.CLD_EXITED else -observed.si_status
                )
                break
    except BaseException as error:
        primary = error
    finally:
        if process is not None:
            # Keep the leader unreaped until its entire group and every kernel-
            # adopted escaped descendant are terminal. Persistent debt keeps
            # this owner alive; it never emits an admission/closure receipt.
            warned = False
            while True:
                try:
                    reserved_leader()
                    if group_live_members(process.pid):
                        reserved_leader()
                        os.killpg(process.pid, signal.SIGKILL)
                    children = direct_children()
                    if process.pid not in children:
                        raise RuntimeRefused("Native command reservation lost.")
                    for pid in children:
                        if pid == process.pid:
                            continue
                        # WNOWAIT proves this is our kernel-adopted child. Its
                        # PID stays reserved through the signal and one reap.
                        observed = observe_child(pid)
                        if observed is None:
                            os.kill(pid, signal.SIGKILL)
                        else:
                            reaped, _ = os.waitpid(pid, 0)
                            if reaped != pid:
                                raise RuntimeRefused("Native adopted child retirement refused.")
                    # Group absence is checked before the fresh direct-child
                    # census; zombie exit has already performed reparenting.
                    if not group_live_members(process.pid) and direct_children() == [process.pid]:
                        observed = reserved_leader()
                        if observed is not None:
                            reaped, wait_status = os.waitpid(process.pid, 0)
                            if reaped != process.pid:
                                raise RuntimeRefused("Native leader retirement refused.")
                            process.returncode = os.waitstatus_to_exitcode(wait_status)
                            break
                except (RuntimeRefused, OSError) as error:
                    if primary is None:
                        primary = error
                    if not warned:
                        sys.stderr.write(
                            "Native command retirement pending; owned inputs retained.\n"
                        )
                        warned = True
                time.sleep(0.02)
            # Every inherited capture endpoint is now physically retired.
            # The streams are drained under the original command deadline;
            # cleanup never grants a fresh execution budget.
            if primary is None:
                try:
                    while selector.get_map():
                        if cancelled or time.monotonic() >= deadline:
                            raise RuntimeRefused(
                                "Native packaging command deadline or cancellation refused."
                            )
                        drain(min(0.05, max(0, deadline - time.monotonic())))
                except BaseException as error:
                    primary = error
            if process.stdout is not None:
                cleanup(process.stdout.close)
            if process.stderr is not None:
                cleanup(process.stderr.close)
        elif old_subreaper is not None:
            # A failed Popen acquisition normally reaps its own exec-failure
            # child. Independently acknowledge kernel child absence before
            # restoring the subreaper; never assume that constructor cleanup.
            warned = False
            while True:
                try:
                    children = direct_children()
                    if not children:
                        break
                    for pid in children:
                        observed = observe_child(pid)
                        if observed is None:
                            os.kill(pid, signal.SIGKILL)
                        else:
                            reaped, _ = os.waitpid(pid, 0)
                            if reaped != pid:
                                raise RuntimeRefused("Native acquisition child retirement refused.")
                except (RuntimeRefused, OSError) as error:
                    if primary is None:
                        primary = error
                    if not warned:
                        sys.stderr.write(
                            "Native acquisition retirement pending; owned inputs retained.\n"
                        )
                        warned = True
                time.sleep(0.02)
        if selector is not None:
            cleanup(selector.close)
        for signum, old_handler in old_handlers.items():
            cleanup(
                lambda signum=signum, old_handler=old_handler: signal.signal(signum, old_handler)
            )
        if old_subreaper is not None:
            cleanup(lambda: subreaper(old_subreaper))
    if primary is not None:
        raise primary
    if (
        cancelled
        or status != 0
        or (_STAGE_DEADLINE is not None and time.monotonic() >= _STAGE_DEADLINE)
    ):
        refused = RuntimeRefused(f"Native packaging command refused: {command_label(arguments)}.")
        # A worker of this stager names its own fixed reason as its last line;
        # anything else a command writes stays private.
        lines = captures[1].decode("utf-8", errors="replace").splitlines()
        if lines and REFUSAL_LINE.fullmatch(lines[-1]):
            refused.relayed = lines[-1]
        raise refused
    return captures[0].decode("utf-8", errors="strict")


def regular_source(source):
    resolved = Path(source).resolve(strict=True)
    if not stat.S_ISREG(resolved.stat().st_mode):
        raise RuntimeRefused("Native packaging source refused.")
    return resolved


def directory_fd(path, *, create, use_root=True):
    """Pin each directory component; NOFOLLOW applies at actual acquisition."""
    path = Path(path)
    if not path.is_absolute():
        raise RuntimeRefused("Native packaging destination refused.")
    if use_root and _DESTINATION_ROOT is not None:
        root_current()
        root_path = _DESTINATION_ROOT["path"]
        if not path.is_relative_to(root_path):
            raise RuntimeRefused("Native packaging destination outside owned root.")
        descriptor = os.dup(_DESTINATION_ROOT["fd"])
        parts = path.relative_to(root_path).parts
    else:
        descriptor = os.open("/", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        parts = path.parts[1:]
    result = None
    primary = None
    try:
        for part in parts:
            if part in {"", ".", ".."}:
                raise RuntimeRefused("Native packaging destination refused.")
            if create:
                try:
                    os.mkdir(part, mode=0o755, dir_fd=descriptor)
                except FileExistsError:
                    # The subsequent NOFOLLOW directory open is admission.
                    pass
            acquired = os.open(
                part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=descriptor
            )
            old = descriptor
            descriptor = acquired
            os.close(old)
        result = descriptor
        descriptor = None
    except BaseException as error:
        primary = error
    finally:
        if descriptor is not None:
            try:
                os.close(descriptor)
            except BaseException:
                if primary is None:
                    primary = RuntimeRefused("Native directory descriptor retirement refused.")
                sys.stderr.write(
                    "Native directory descriptor retirement refused; owned inputs retained.\n"
                )
    if primary is not None:
        if isinstance(primary, OSError):
            raise RuntimeRefused("Native packaging directory acquisition refused.") from primary
        raise primary
    return result


def root_current():
    """Fence the original spelling; never resolve and adopt its replacement."""
    if _DESTINATION_ROOT is None:
        raise RuntimeRefused("Owned native package root unavailable.")
    descriptor = directory_fd(_DESTINATION_ROOT["path"], create=False, use_root=False)
    primary = None
    try:
        current = os.fstat(descriptor)
        retained = os.fstat(_DESTINATION_ROOT["fd"])
        identity = _DESTINATION_ROOT["identity"]
        if (current.st_dev, current.st_ino) != identity or (
            retained.st_dev,
            retained.st_ino,
        ) != identity:
            raise RuntimeRefused("Owned native package root changed.")
    except BaseException as error:
        primary = error
    finally:
        try:
            os.close(descriptor)
        except BaseException:
            if primary is None:
                primary = RuntimeRefused("Native root observation retirement refused.")
            sys.stderr.write("Native root observation retirement refused; owned inputs retained.\n")
    if primary is not None:
        raise primary


@contextmanager
def owned_root(path):
    """Keep the original AppDir capability throughout native writes/children."""
    global _DESTINATION_ROOT
    if _DESTINATION_ROOT is not None:
        raise RuntimeRefused("Duplicate native package root ownership.")
    lexical = Path(path)
    descriptor = directory_fd(lexical, create=False)
    primary = None
    try:
        original = os.fstat(descriptor)
        _DESTINATION_ROOT = {
            "path": lexical,
            "fd": descriptor,
            "identity": (original.st_dev, original.st_ino),
        }
        root_current()
        yield lexical
        root_current()
    except BaseException as error:
        primary = error
    finally:
        _DESTINATION_ROOT = None
        try:
            os.close(descriptor)
        except BaseException:
            if primary is None:
                primary = RuntimeRefused("Native package root retirement refused.")
            sys.stderr.write("Native package root retirement refused; owned inputs retained.\n")
    if primary is not None:
        raise primary


def inspection_prefix():
    root_current()
    return Path(f"/proc/self/fd/{_DESTINATION_ROOT['fd']}") / "usr"


def destination_directory(path):
    descriptor = directory_fd(path, create=True)
    os.close(descriptor)
    return Path(path)


def copy_signature(info):
    """Identity and change evidence for one already acquired regular file."""
    return (
        info.st_dev,
        info.st_ino,
        info.st_mode,
        info.st_uid,
        info.st_gid,
        info.st_size,
        info.st_mtime_ns,
        info.st_ctime_ns,
    )


def copy_unique(source, destination, owners):
    source = regular_source(source)
    destination = Path(destination)
    old = owners.get(destination)
    if old is not None:
        observed = os.stat(destination, follow_symlinks=False)
        if (
            not old["complete"]
            or not stat.S_ISREG(observed.st_mode)
            or copy_signature(observed) != old["output_signature"]
            or copy_signature(os.stat(source, follow_symlinks=False)) != old["source_signature"]
        ):
            raise RuntimeRefused("Conflicting native packaging identity.")
        return
    directory = directory_fd(destination.parent, create=True)
    source_fd = None
    output_fd = None
    primary = None
    try:
        source_fd = os.open(source, os.O_RDONLY | os.O_NOFOLLOW)
        before = os.fstat(source_fd)
        if not stat.S_ISREG(before.st_mode) or before.st_mode & (stat.S_ISUID | stat.S_ISGID):
            raise RuntimeRefused("Native packaging source admission refused.")
        output_fd = os.open(
            destination.name,
            os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
            stat.S_IMODE(before.st_mode),
            dir_fd=directory,
        )
        # The acquired output inode is owned even if a later write refuses;
        # failure retains it and never substitutes a publication receipt.
        output_identity = os.fstat(output_fd)
        owners[destination] = {
            "source": source,
            "complete": False,
            "identity": (output_identity.st_dev, output_identity.st_ino),
        }
        copied = 0
        while True:
            block = os.read(source_fd, 1048576)
            if not block:
                break
            offset = 0
            while offset < len(block):
                count = os.write(output_fd, block[offset:])
                if count <= 0:
                    raise RuntimeRefused("Native packaging write refused.")
                offset += count
            copied += len(block)
        after = os.fstat(source_fd)
        if copied != before.st_size or copy_signature(before) != copy_signature(after):
            raise RuntimeRefused("Native packaging source changed during acquisition.")
        os.fchmod(output_fd, stat.S_IMODE(before.st_mode))
        os.fsync(output_fd)
        parent = os.stat(destination.parent, follow_symlinks=False)
        pinned_parent = os.fstat(directory)
        leaf = os.stat(destination.name, dir_fd=directory, follow_symlinks=False)
        if (
            not stat.S_ISDIR(parent.st_mode)
            or (parent.st_dev, parent.st_ino) != (pinned_parent.st_dev, pinned_parent.st_ino)
            or not stat.S_ISREG(leaf.st_mode)
            or (leaf.st_dev, leaf.st_ino) != owners[destination]["identity"]
        ):
            raise RuntimeRefused("Native packaging destination changed during acquisition.")
        owners[destination]["source_signature"] = copy_signature(after)
        owners[destination]["output_signature"] = copy_signature(os.fstat(output_fd))
        owners[destination]["complete"] = True
    except BaseException as error:
        primary = error
    finally:
        for descriptor in [output_fd, source_fd, directory]:
            if descriptor is None:
                continue
            try:
                os.close(descriptor)
            except BaseException:
                # A failed close invalidates publication but does not erase
                # the source/write/destination refusal that caused cleanup.
                owners.get(destination, {}).update(complete=False)
                if primary is None:
                    primary = RuntimeRefused("Native packaging descriptor retirement refused.")
                sys.stderr.write(
                    "Native packaging descriptor retirement refused; owned inputs retained.\n"
                )
    if primary is not None:
        if isinstance(primary, OSError):
            raise RuntimeRefused("Exclusive native packaging copy refused.") from primary
        raise primary


def dependency_paths(output):
    """Parse actual trusted-host ldd output; never accept a missing dependency."""
    dependencies = []
    for line in output.splitlines():
        line = line.strip()
        if not line:
            continue
        if "=> not found" in line:
            raise RuntimeRefused("Unresolved native packaging dependency.")
        mapped = re.fullmatch(r"([^\s/]+) => (/[^\n]+) \(0x[0-9a-fA-F]+\)", line)
        if mapped:
            dependencies.append((mapped[1], mapped[2]))
            continue
        if re.fullmatch(r"(?:linux-vdso[^\s]*|/[^\n]+) \(0x[0-9a-fA-F]+\)", line):
            continue
        # Fixed reasons for the shapes ldd prints instead of a mapping, so a
        # refusal says which one without printing the host's output.
        if re.search(r"version `[^']+' not found", line):
            raise RuntimeRefused(
                "Native packaging dependency needs a newer C library than the build host's."
            )
        if line in ("statically linked", "not a dynamic executable"):
            raise RuntimeRefused("Native packaging seed is not dynamically linked.")
        if " => " in line:
            raise RuntimeRefused("Unknown native packaging dependency mapping shape.")
        raise RuntimeRefused("Unknown native packaging dependency observation.")
    return dependencies


def external_glibc(name):
    # These are one glibc installation, supplied together by the recipient.
    return name in {
        "libc.so.6",
        "libm.so.6",
        "libdl.so.2",
        "libpthread.so.0",
        "librt.so.1",
        "libresolv.so.2",
        "libutil.so.1",
    } or name.startswith("ld-linux-")


def recipient_base(name):
    # The tray and the windows load the recipient's GTK stack into the daemon,
    # and that stack links the recipient's GLib and C++ runtime. A bundled copy
    # older than the recipient's shadows it inside the daemon: a host library
    # built against GLib 2.80 then misses g_once_init_enter_pointer and the
    # tray never loads. The build host is the oldest supported LTS, so the
    # recipient's copies are never older than the ones the modules were built
    # against; neither they nor their own dependencies are staged (see
    # recipient_dependencies).
    return name in {
        "libglib-2.0.so.0",
        "libgobject-2.0.so.0",
        "libgio-2.0.so.0",
        "libgmodule-2.0.so.0",
        "libstdc++.so.6",
        "libgcc_s.so.1",
    }


# The tray binding (tray/adapters/appindicator.lua) and the libraries it pulls
# in that are not GTK itself. The AppImage catalogue runs Ubuntu 22.04 with GTK 3
# but without libayatana, and v1.0.3 exited there with no icon. Bundled, the
# library shows a StatusNotifierItem when the session has a watcher and falls
# back to an XEmbed GtkStatusIcon otherwise, which is the tray the catalogue
# provides (stalonetray). GTK, GDK, cairo, pango and their dependencies stay the
# recipient's: the webview windows load the recipient's GTK into the same
# process. An exact list, so a build host that links another library fails here.
# They link the recipient's GTK 3, so they are a fallback, not a replacement:
# staged in lib/tray, outside the lib/ every other staged file searches, they
# load only when the recipient has no libayatana of its own
# (tray/adapters/appindicator.lua tries the recipient's soname first).
TRAY_ROOT = "libayatana-appindicator3.so.1"
TRAY_LIBRARY_DIRECTORY = "lib/tray"
TRAY_LIBRARIES = frozenset(
    {
        TRAY_ROOT,
        "libayatana-indicator3.so.7",
        "libayatana-ido3-0.4.so.0",
        "libdbusmenu-glib.so.4",
        "libdbusmenu-gtk3.so.4",
    }
)


# Libraries of one owned program, kept out of the lib/ the others search. The
# build host's readline 8.1 once shadowed the recipient's through the prefix's
# environment: bash 5.3 died on Arch with "undefined symbol:
# rl_trim_arg_from_keyseq" before the daemon started. Only sqlite3 links it.
SQLITE3_LIBRARY_DIRECTORY = "lib/sqlite3"
SQLITE3_ONLY_LIBRARIES = frozenset({"libreadline.so.8"})


def tray_sources():
    """Resolve the tray libraries from the build host's own dynamic linker."""
    listing = run(["ldconfig", "-p"], env={**os.environ, "LC_ALL": "C"})
    roots = re.findall(
        r"^\s*" + re.escape(TRAY_ROOT) + r" \(libc6,x86-64\) => (/\S+)$", listing, re.MULTILINE
    )
    if len(roots) != 1:
        raise RuntimeRefused("Tray library absent from the build host.")
    sources = {TRAY_ROOT: regular_source(roots[0])}
    for name, dependency in dependency_paths(run(["ldd", str(sources[TRAY_ROOT])])):
        if name in TRAY_LIBRARIES:
            sources[name] = regular_source(dependency)
    if set(sources) != TRAY_LIBRARIES:
        raise RuntimeRefused("Tray library closure differs from the reviewed list.")
    return sources


def recipient_dependencies(seeds):
    """Name every library the recipient's GLib and C++ runtime load themselves.

    ldd lists a file's whole closure, so the libraries reached only through
    libgio (libmount, libblkid, libselinux, libffi, libpcre, libz) appeared in
    every seed's listing and were staged anyway. Built on Ubuntu 22.04, the
    image then shadowed Ubuntu 26.04's libmount with util-linux 2.37's, the
    host libgio missed MOUNT_2_40, and the tray library failed to load with it.
    Every recipient that has GLib has its own copies of these.
    """
    names = set()
    resolved = set()
    for seed in seeds:
        for name, dependency in dependency_paths(run(["ldd", str(regular_source(seed))])):
            if recipient_base(name) and dependency not in resolved:
                resolved.add(dependency)
                names.add(name)
                names.update(
                    found
                    for found, _ in dependency_paths(run(["ldd", str(regular_source(dependency))]))
                )
    return frozenset(name for name in names if not external_glibc(name))


def copy_elf_closure(seeds, library_directory, owners):
    # Every library the recipient list documents is the recipient's, whether
    # or not a seed reached it through the recipient's GLib (libz from curl).
    recipient = recipient_dependencies(seeds) | recipient_stack_policy()[1]
    pending = list(seeds)
    visited = set()
    while pending:
        source = regular_source(pending.pop())
        if source in visited:
            continue
        visited.add(source)
        if len(visited) > 256:
            raise RuntimeRefused("Native packaging dependency bound exceeded.")
        for name, dependency in dependency_paths(run(["ldd", str(source)])):
            if external_glibc(name) or name in recipient:
                continue
            directory = (
                library_directory.parent / SQLITE3_LIBRARY_DIRECTORY
                if name in SQLITE3_ONLY_LIBRARIES
                else library_directory
            )
            copy_unique(dependency, directory / name, owners)
            pending.append(dependency)


def private_runpath(destination, library_directory):
    """Name lib/ from one staged file, wherever the prefix is installed."""
    relative = os.path.relpath(library_directory, destination.parent)
    return "$ORIGIN" if relative == "." else "$ORIGIN/" + relative


def set_private_runpaths(prefix, owners):
    """Let every staged program and library find the prefix's lib/ by itself.

    The prefix's libraries used to reach everything through LD_LIBRARY_PATH,
    every host program the daemon starts included: the build host's readline
    killed bash 5.3 on Arch that way, and its libssl, libcurl and libtinfo stood
    in front of the host's for ssh, git and a browser opened by xdg-open. A
    RUNPATH applies to its own file only, so each one carries it, and it is
    also what a ffi.load by name searches from LuaJIT.
    """
    library_directory = prefix / "lib"
    staged = sorted(
        destination
        for destination in owners
        if destination.parent == prefix / "bin"
        or re.search(r"\.so(\.|$)", destination.name) is not None
    )
    for destination in staged:
        search = private_runpath(destination, library_directory)
        if destination.parent == prefix / TRAY_LIBRARY_DIRECTORY:
            # The fallback tray libraries find each other only.
            search = "$ORIGIN"
        if destination == prefix / "bin/sqlite3":
            search = "$ORIGIN/../" + SQLITE3_LIBRARY_DIRECTORY + ":" + search
        run(["patchelf", "--set-rpath", search, str(destination)])


def explicit_digest_sources(catalogue):
    """Resolve direct dlopen roots from actual OpenSSL build metadata/ELF."""
    descriptor = catalogue.get("archive_digest_runtime")
    if (
        not isinstance(descriptor, dict)
        or descriptor.get("soname") != "libcrypto.so.3"
        or descriptor.get("portable_dlopen_roots") != ["libcrypto.so.3"]
    ):
        raise RuntimeRefused("Explicit OpenSSL3 staging descriptor unavailable.")
    # libcrypto.pc is OpenSSL's actual component metadata. No architecture-
    # specific /usr/lib directory or curl's optional dependency is inferred.
    directory = Path(run(["pkg-config", "--variable=libdir", "libcrypto"]).strip())
    if not directory.is_absolute():
        raise RuntimeRefused("Actual OpenSSL build library directory unavailable.")
    sources = []
    for soname in descriptor["portable_dlopen_roots"]:
        source = regular_source(directory / soname)
        observed = run(
            ["readelf", "--dynamic", "--", str(source)], env={**os.environ, "LC_ALL": "C"}
        )
        identities = re.findall(r"\(SONAME\)[^\n]*Library soname: \[([^\]\n]+)\]", observed)
        if identities != [soname]:
            raise RuntimeRefused("Actual OpenSSL ELF SONAME refused.")
        sources.append(source)
    return sources


# The programs the private prefix carries, run by the driver from there only
# (linux/settings/engine/preferences/owned_programs.lua). luajit runs the daemon, curl every HTTP
# request, sqlite3 the keystats writer, openssl the keystats key derivation and
# zstd unpacks the Ollama archive. The owned-runtimes registry decides each PIN.
OWNED_PROGRAMS = ("luajit", "curl", "sqlite3", "openssl", "zstd")


def lua_search(luajit, name, path):
    """Ask the build host's LuaJIT where it loads one module from.

    The spelling LuaJIT found, not its target: Debian links each luaposix C
    module to a versioned library in the multiarch directory, and walking the
    target's parent stages that whole directory.
    """
    found = Path(
        run([luajit, "-e", f'io.write(assert(package.searchpath("{name}", package.{path})))'])
    )
    if not found.is_absolute():
        raise RuntimeRefused("Native Lua module location refused.")
    regular_source(found)
    return found


# A luv before 1.44.2 keys a directory handle by its address: a closed handle
# collected once the next fs_opendir reused that address closes the live
# directory, and its own closedir then frees it a second time (glibc aborts
# with "double free detected in tcache 2"; CI run 47882699395). glibc's tcache
# hands the freed uv_dir_t back to the next opendir, so such a luv aborts here.
LUV_DIRECTORY_REUSE_PROBE = """
local uv = require("luv")
for _ = 1, 64 do
    local first = assert(uv.fs_opendir("/", nil, 4))
    assert(uv.fs_closedir(first))
    local second = assert(uv.fs_opendir("/", nil, 4))
    first = nil
    collectgarbage()
    collectgarbage()
    assert(uv.fs_readdir(second))
    assert(uv.fs_closedir(second))
end
"""


def stage_lua_modules(luajit, prefix, owners):
    """Stage luv, lfs and luaposix as the build host's LuaJIT loads them.

    luaposix is a Lua package (share/lua/5.1/posix) over C modules
    (lib/lua/5.1/posix), both copied whole: its init requires its parts
    lazily, so a partial copy fails only on the first signal or stat.
    """
    run([luajit, "-e", 'local uv=require("luv"); assert(type(uv.spawn)=="function")'])
    run([luajit, "-e", LUV_DIRECTORY_REUSE_PROBE])
    run([luajit, "-e", 'local l=require("lfs"); assert(type(l.attributes)=="function")'])
    run([luajit, "-e", 'local s=require("posix.sys.stat"); assert(type(s.stat)=="function")'])
    sources = []
    for name in ("luv", "lfs"):
        source = regular_source(lua_search(luajit, name, "cpath"))
        copy_unique(source, prefix / "lib/lua/5.1" / f"{name}.so", owners)
        sources.append(source)
    trees = (
        (lua_search(luajit, "posix.ctype", "cpath").parent, prefix / "lib/lua/5.1/posix", "*.so"),
        (lua_search(luajit, "posix", "path").parent, prefix / "share/lua/5.1/posix", "*.lua"),
    )
    for root, destination, pattern in trees:
        found = sorted(root.rglob(pattern))
        if not found:
            raise RuntimeRefused("Native luaposix tree absent from the build host.")
        for entry in found:
            source = regular_source(entry)
            copy_unique(source, destination / entry.relative_to(root), owners)
            if pattern == "*.so":
                sources.append(source)
    return sources


# The typelibs GLib, GObject Introspection and the freedesktop set install, which
# lgi and the GTK 3 typelib name. The image carries them as a fallback only: the
# launch environment (templates/linux-portable-runtime-env.sh) puts the
# recipient's typelib directories first, so a recipient's GLib 2.80+ typelibs,
# which GLib now generates itself, always win. A recipient without them (Arch
# ships cairo's and xlib's in gobject-introspection-runtime, which a desktop
# need not have) still loads GTK's. An exact list, so a build host that drops
# one fails here.
FALLBACK_TYPELIBS = (
    "GLib-2.0.typelib",
    "GObject-2.0.typelib",
    "GModule-2.0.typelib",
    "Gio-2.0.typelib",
    "GIRepository-2.0.typelib",
    "cairo-1.0.typelib",
    "fontconfig-2.0.typelib",
    "freetype2-2.0.typelib",
    "xfixes-4.0.typelib",
    "xft-2.0.typelib",
    "xlib-2.0.typelib",
    "xrandr-1.3.typelib",
)


def stage_lgi(luajit, prefix, owners):
    """Stage lgi as the build host's LuaJIT loads it, with fallback typelibs.

    lgi is a Lua package (share/lua/5.1/lgi.lua and lgi/) over one C module
    (lib/lua/5.1/lgi/corelgilua51.so) that links libgirepository-1.0, which the
    closure walk stages: the recipient's GLib and libffi stay the recipient's.
    """
    run([luajit, "-e", 'local l=require("lgi"); assert(type(l.require)=="function")'])
    core = regular_source(lua_search(luajit, "lgi.corelgilua51", "cpath"))
    copy_unique(core, prefix / "lib/lua/5.1/lgi/corelgilua51.so", owners)
    entry = lua_search(luajit, "lgi", "path")
    copy_unique(entry, prefix / "share/lua/5.1/lgi.lua", owners)
    package = entry.parent / "lgi"
    found = sorted(package.rglob("*.lua"))
    if not found:
        raise RuntimeRefused("Native lgi tree absent from the build host.")
    for source in found:
        copy_unique(
            regular_source(source),
            prefix / "share/lua/5.1/lgi" / source.relative_to(package),
            owners,
        )
    typelibs = Path(
        run(["pkg-config", "--variable=typelibdir", "gobject-introspection-1.0"]).strip()
    )
    if not typelibs.is_absolute():
        raise RuntimeRefused("Native typelib location refused.")
    for name in FALLBACK_TYPELIBS:
        copy_unique(regular_source(typelibs / name), prefix / "lib/girepository-1.0" / name, owners)
    return [core]


RECIPIENT_LIBRARIES = ROOT / rel("updater", "data/linux_appimage_recipient_libraries.json")


def recipient_stack_policy():
    """The names the private runtime must leave to the recipient."""
    data = json.loads(RECIPIENT_LIBRARIES.read_text())
    policy = data["never_bundled"]
    sonames = {name for group in data["groups"] for name in group.get("sonames", [])}
    prefixes = tuple(prefix for group in data["groups"] for prefix in group.get("prefixes", []))
    patterns = [re.compile(pattern) for pattern in policy["file_patterns"]]
    return tuple(policy["directories"]), sonames, prefixes, patterns


def forbidden_staged_path(relative, policy):
    """Whether one staged path, relative to the prefix, is the recipient's."""
    directories, sonames, prefixes, patterns = policy
    text = relative.as_posix()
    name = relative.name
    return (
        any(text == entry or text.startswith(entry + "/") for entry in directories)
        or name in sonames
        or name.startswith(prefixes)
        or any(pattern.search(name) for pattern in patterns)
    )


def refuse_recipient_stack(prefix, owners):
    """Refuse a staged file that loads into, or must match, the recipient's GLib.

    GIO_MODULE_DIR once pointed the recipient's GLib at the build host's GIO
    modules, and on Arch the Ubuntu 22.04 libdconfsettings.so crashed luajit.
    """
    policy = recipient_stack_policy()
    for destination in owners:
        if destination.is_relative_to(prefix) and forbidden_staged_path(
            destination.relative_to(prefix), policy
        ):
            raise RuntimeRefused("Recipient GLib stack file staged into the private runtime.")


def gnu_build_id(path):
    """The GNU build-id note of one ELF file, or None."""
    notes = run(["readelf", "--notes", "--", str(path)], env={**os.environ, "LC_ALL": "C"})
    found = re.findall(r"Build ID: ([0-9a-f]{16,128})\b", notes)
    if len(found) > 1:
        raise RuntimeRefused("Native ELF build identity refused.")
    return found[0] if found else None


def dpkg_owners():
    """Map each file a Debian package installed to that package and version."""
    info = Path("/var/lib/dpkg/info")
    status = Path("/var/lib/dpkg/status")
    if not info.is_dir() or not status.is_file():
        return {}
    versions = {}
    for stanza in status.read_text(errors="replace").split("\n\n"):
        fields = dict(re.findall(r"^(Package|Version|Architecture): (.+)$", stanza, re.MULTILINE))
        if "Package" in fields and "Version" in fields:
            versions[fields["Package"]] = fields["Version"]
            if "Architecture" in fields:
                versions[fields["Package"] + ":" + fields["Architecture"]] = fields["Version"]
    owners = {}
    for listing in info.glob("*.list"):
        package = listing.name[: -len(".list")]
        for line in listing.read_text(errors="replace").splitlines():
            owners[line] = (package, versions.get(package))
    return owners


def dpkg_spellings(source):
    """The paths dpkg may have listed one file under, merged /usr or not."""
    names = []
    for name in (str(source), os.path.realpath(source)):
        names.append(name)
        if name.startswith("/usr/"):
            names.append(name[len("/usr") :])
        else:
            names.append("/usr" + name)
    return names


# Where the build identities are recorded, inside the prefix every package
# format copies (stage-linux-private-runtime.sh).
BUILD_IDENTITY_FILE = "share/ergopti/native-build-ids.json"


def write_build_identities(prefix, owners):
    """Record the GNU build-id and origin of every staged ELF file.

    A core dump of the bundled luajit names only its build-id and offsets:
    with the package and version recorded here, the matching debug symbols
    come from the distribution's debuginfod (debuginfod.ubuntu.com for the
    oldest-LTS build) or from the pinned source. luajit must carry one.
    """
    packages = dpkg_owners()
    files = []
    for destination in sorted(owners):
        source = owners[destination]["source"]
        if not destination.is_relative_to(prefix) or not destination.is_file():
            continue
        with open(destination, "rb") as handle:
            if handle.read(4) != b"\x7fELF":
                continue
        build_id = gnu_build_id(destination)
        package, version = next(
            (packages[name] for name in dpkg_spellings(source) if name in packages), (None, None)
        )
        files.append(
            {
                "path": destination.relative_to(prefix).as_posix(),
                "build_id": build_id,
                "package": package,
                "version": version,
            }
        )
    luajit = [entry for entry in files if entry["path"] == "bin/luajit"]
    if len(luajit) != 1 or luajit[0]["build_id"] is None:
        raise RuntimeRefused("Bundled luajit carries no GNU build-id.")
    record = {
        "version": 1,
        "description": "GNU build-id and build-host package of every ELF file of the private runtime, to symbolise a core dump (debuginfod or the pinned source).",
        "files": files,
    }
    # Copied in like every other staged file, so the receipt covers it.
    with tempfile.TemporaryDirectory(prefix="ergopti-build-ids-") as scratch:
        written = Path(scratch) / "native-build-ids.json"
        written.write_text(json.dumps(record, indent=1) + "\n")
        copy_unique(written, prefix / BUILD_IDENTITY_FILE, owners)


def stage(appdir, catalogue, template):
    global _STAGE_DEADLINE
    _STAGE_DEADLINE = time.monotonic() + 180
    if sys.platform != "linux" or os.uname().machine != "x86_64":
        raise RuntimeRefused("AppImage native build architecture refused.")
    with owned_root(appdir) as appdir:
        prefix = destination_directory(appdir / "usr")
        driver = prefix / "lib/ergopti"
        if not (driver / "core/network/adapters/runtime_probe.lua").is_file():
            raise RuntimeRefused("Installed runtime probe absent.")
        catalogue_data = json.loads(Path(catalogue).read_text())
        policy = catalogue_data["network_runtime"]["portable"]
        owners = {}
        binaries = []
        for name in OWNED_PROGRAMS:
            source = shutil.which(name)
            if source is None:
                raise RuntimeRefused("Required native packaging executable absent.")
            copy_unique(source, prefix / "bin" / name, owners)
            binaries.append(source)
        lua_modules = stage_lua_modules(binaries[0], prefix, owners)
        lua_modules += stage_lgi(binaries[0], prefix, owners)
        # No GIO module, GSettings backend or schema: each loads into the
        # recipient's GLib inside the daemon, so they stay the recipient's.
        digest_sources = explicit_digest_sources(catalogue_data)
        for source in digest_sources:
            copy_unique(
                source, prefix / "lib" / catalogue_data["archive_digest_runtime"]["soname"], owners
            )
        copy_elf_closure([*binaries, *lua_modules, *digest_sources], prefix / "lib", owners)
        # Not through the closure walk: it would stage GTK with them.
        for name, source in sorted(tray_sources().items()):
            copy_unique(source, prefix / TRAY_LIBRARY_DIRECTORY / name, owners)
        # inspect_installed() runs every owned program under the launch
        # environment, which names no library directory.
        set_private_runpaths(prefix, owners)
        refuse_recipient_stack(prefix, owners)
        copy_unique(template, driver / "network-runtime-env.sh", owners)
        # The shared environment template has a generated catalogue region.
        # It is copied unchanged, rather than generating policy in this stager.
        write_build_identities(prefix, owners)
        admitted_prefix = inspection_prefix()
        inspect_installed(admitted_prefix, admitted_prefix / "lib/ergopti")
        root_current()
    print(
        "PASS AppImage staged native network runtime: ABI/backend/schema admitted; PAC/session unqualified."
    )


def inspect_installed(prefix, driver):
    result = run(
        [
            bash_executable(),
            "-c",
            # The recipient's own GIO modules and schemas answer: none is bundled.
            'set -euo pipefail; source "$1" "$2" "$3"; exec "$2/bin/luajit" "$3/core/network/adapters/runtime_probe.lua" "$3/_shared"',
            "ergopti-owned-runtime",
            str(driver / "network-runtime-env.sh"),
            str(prefix),
            str(driver),
        ]
    )
    receipt = json.loads(result)
    if receipt != {
        "ok": True,
        "acknowledgement": "native-runtime",
        "schema_available": True,
        "schema_required": True,
        "selection_scope": "native-selection",
    }:
        raise RuntimeRefused("Installed native packaging admission refused.")
    run(
        [
            bash_executable(),
            "-c",
            'set -euo pipefail; source "$1" "$2" "$3"; '
            '"$2/bin/luajit" -e \'require("lfs"); require("posix"); require("posix.sys.stat"); require("luv")\'; '
            # The bundled typelibs alone: a binding that loads only beside the
            # build host's own typelib directory would fail on a recipient.
            'GI_TYPELIB_PATH="$2/lib/girepository-1.0" "$2/bin/luajit" -e '
            "'local lgi=require(\"lgi\"); assert(lgi.GLib.MAJOR_VERSION == 2); assert(lgi.GObject.Object)'; "
            '"$2/bin/sqlite3" -version; "$2/bin/openssl" version; "$2/bin/zstd" --version',
            "ergopti-owned-programs",
            str(driver / "network-runtime-env.sh"),
            str(prefix),
            str(driver),
        ]
    )
    curl_version = run(
        [
            bash_executable(),
            "-c",
            'set -euo pipefail; source "$1" "$2" "$3"; exec "$2/bin/curl" --disable --version',
            "ergopti-owned-curl",
            str(driver / "network-runtime-env.sh"),
            str(prefix),
            str(driver),
        ]
    )
    lines = curl_version.splitlines()
    protocols = [
        line[len("Protocols: ") :].split() for line in lines if line.startswith("Protocols: ")
    ]
    features = [
        line[len("Features: ") :].split() for line in lines if line.startswith("Features: ")
    ]
    if (
        not lines
        or not lines[0].startswith("curl ")
        or len(protocols) != 1
        or len(features) != 1
        or not {"http", "https"}.issubset(protocols[0])
        or "SSL" not in features[0]
    ):
        raise RuntimeRefused("Installed curl TLS capability refused.")


def main():
    global _STAGE_DEADLINE
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--appdir", required=True)
    parser.add_argument("--catalogue", required=True)
    parser.add_argument("--template", required=True)
    parser.add_argument("--owned-execution", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument(
        "--probe-only",
        action="store_true",
        help="Read-only installed-package admission under the same native command owner.",
    )
    arguments = parser.parse_args()
    try:
        if not arguments.owned_execution:
            # The CLI itself owns the worker session, so termination/deadline
            # of a blocked inner admission retires its adopted descendants too.
            # No independent spawnSync timeout kills only this supervisor.
            budget = 60 if arguments.probe_only else 180
            _STAGE_DEADLINE = time.monotonic() + budget
            result = run(
                [sys.executable, str(Path(__file__).resolve()), *sys.argv[1:], "--owned-execution"],
                budget_seconds=budget,
            )
            expected = (
                "PASS installed package native network runtime admitted.\n"
                if arguments.probe_only
                else "PASS AppImage staged native network runtime: ABI/backend/schema admitted; PAC/session unqualified.\n"
            )
            if result != expected:
                raise RuntimeRefused("Native packaging worker acknowledgement refused.")
            print(expected, end="")
        elif arguments.probe_only:
            _STAGE_DEADLINE = time.monotonic() + 60
            with owned_root(arguments.appdir):
                prefix = inspection_prefix()
                inspect_installed(prefix, prefix / "lib/ergopti")
                root_current()
            print("PASS installed package native network runtime admitted.")
        else:
            stage(arguments.appdir, arguments.catalogue, arguments.template)
    except RuntimeRefused as error:
        # A fixed reason, or the worker's own fixed-reason line it relayed.
        raise SystemExit(getattr(error, "relayed", None) or refusal_line(str(error))) from error
    except (OSError, ValueError, KeyError) as error:
        # These may carry filenames or native bytes: no detail escapes.
        raise SystemExit(f"{REFUSAL_PREFIX}.") from error


if __name__ == "__main__":
    main()
