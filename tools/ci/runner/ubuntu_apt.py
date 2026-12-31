#!/usr/bin/env python3
# tools/ci/runner/ubuntu_apt.py
"""Acquire CI dependencies from the runner's signed Ubuntu archives only."""

import errno
import hashlib
import json
import os
import re
from pathlib import Path
import signal
import stat
import subprocess
import sys
import tempfile
import time
from urllib.parse import unquote, urlsplit


SOURCE = Path("/etc/apt/sources.list.d/ubuntu.sources")
# Only listed in a refusal's diagnostic, never read as an origin.
SOURCES_DIR = Path("/etc/apt/sources.list.d")
SOURCES_LIST = Path("/etc/apt/sources.list")
KEYRING_NAME = "/usr/share/keyrings/ubuntu-archive-keyring.gpg"
KEYRING = Path(KEYRING_NAME)
MIRRORS = Path("/etc/apt/apt-mirrors.txt")
MIRROR_URI = "mirror+file:/etc/apt/apt-mirrors.txt"
PINNED_KEYRING = Path(__file__).with_name("ubuntu-archive-keyring.gpg")
PIN_POLICY = Path(__file__).with_name("ubuntu-keyring.json")
ORIGIN_MAX_BYTES = 65536
# The cross-run archive cache, used only when a workflow has created it. Its
# restored/ half holds the previous run's archives, its used/ half collects the
# archives this run installed ({github.workflows}/ci-linux.yml, E2E rows).
DEB_CACHE = Path("/var/cache/ergopti-ubuntu-apt-debs")


def authority_refused(role, metadata):
    """Keep exact bounded role/type/UID/mode facts, never a source body or path."""
    if (
        role
        not in {
            "source",
            "mirrors",
            "private-keyring",
            "private-mirrors",
            "private-source",
            "private-namespace",
        }
        or type(metadata.st_mode) is not int
        or type(metadata.st_uid) is not int
        or not 0 <= metadata.st_uid <= 4294967295
    ):
        raise RuntimeError("Ubuntu archive authority metadata unavailable")
    kind = (
        "regular"
        if stat.S_ISREG(metadata.st_mode)
        else "directory"
        if stat.S_ISDIR(metadata.st_mode)
        else "symlink"
        if stat.S_ISLNK(metadata.st_mode)
        else "other"
    )
    facts = {
        "role": role,
        "kind": kind,
        "uid": metadata.st_uid,
        "mode": format(stat.S_IMODE(metadata.st_mode), "04o"),
    }
    raise RuntimeError(
        "Ubuntu archive authority ownership refused: " + json.dumps(facts, sort_keys=True)
    )


def require_owned(metadata, role, directory=False):
    """Only actual root-owned nonwritable source/private authorities are admitted."""
    valid = stat.S_ISDIR(metadata.st_mode) if directory else stat.S_ISREG(metadata.st_mode)
    if not valid or metadata.st_uid != 0 or metadata.st_mode & 0o022:
        authority_refused(role, metadata)


def origin_identity(metadata):
    """Compare native descriptor identity and mutation facts without path reopening."""
    values = tuple(
        getattr(metadata, name)
        for name in (
            "st_dev",
            "st_ino",
            "st_size",
            "st_mode",
            "st_uid",
            "st_mtime_ns",
            "st_ctime_ns",
        )
    )
    if any(type(value) is not int for value in values):
        raise RuntimeError("Ubuntu archive origin descriptor metadata unavailable")
    return values


def read_owned_origin(path, role):
    """Capture one bounded owned regular origin through one no-follow descriptor."""
    if role not in ("source", "mirrors"):
        raise ValueError("Ubuntu archive origin role refused")
    # Nonblocking open prevents an unexpected FIFO from hanging before fstat;
    # only the admitted regular descriptor can reach the read loop.
    descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    primary = None
    try:
        before = os.fstat(descriptor)
        require_owned(before, role)
        identity = origin_identity(before)
        if not 0 < before.st_size <= ORIGIN_MAX_BYTES:
            raise ValueError(
                "Ubuntu archive origin size refused: "
                + role
                + f" ({before.st_size} bytes, admitted 1..{ORIGIN_MAX_BYTES})"
            )
        chunks, length = [], 0
        while length <= ORIGIN_MAX_BYTES:
            requested = ORIGIN_MAX_BYTES + 1 - length
            block = os.read(descriptor, requested)
            if type(block) is not bytes or len(block) > requested:
                raise RuntimeError("Ubuntu archive origin read shape refused: " + role)
            if not block:
                break
            chunks.append(block)
            length += len(block)
            if length > ORIGIN_MAX_BYTES:
                raise ValueError("Ubuntu archive origin size refused: " + role)
        after = os.fstat(descriptor)
        require_owned(after, role)
        if identity != origin_identity(after) or length != before.st_size:
            raise RuntimeError("Ubuntu archive origin changed during capture: " + role)
        return b"".join(chunks)
    except BaseException as error:
        primary = error
        raise
    finally:
        try:
            os.close(descriptor)
        except BaseException as close_error:
            if primary is None or (
                isinstance(close_error, (KeyboardInterrupt, SystemExit))
                and not isinstance(primary, (KeyboardInterrupt, SystemExit))
            ):
                raise
            # Preserve the first primary (especially cancellation). Never retry
            # close: its native outcome may already have consumed this descriptor.
            primary.add_note("Ubuntu archive origin descriptor close refused: " + role)


def keyring_policy():
    """One package-derived public-key pin; the mutable image is never an anchor."""
    data = json.loads(PIN_POLICY.read_text(encoding="utf-8"))
    if (
        type(data) is not dict
        or set(data) != {"schema", "package", "keyring"}
        or type(data["schema"]) is not int
        or data["schema"] != 1
        or type(data["keyring"]) is not dict
        or set(data["keyring"]) != {"file", "bytes", "sha256"}
        or data["keyring"]["file"] != PINNED_KEYRING.name
        or type(data["keyring"]["bytes"]) is not int
        or not 0 < data["keyring"]["bytes"] <= 65536
        or type(data["keyring"]["sha256"]) is not str
        or re.fullmatch("[0-9a-f]{64}", data["keyring"]["sha256"]) is None
    ):
        raise ValueError("Pinned Ubuntu keyring policy refused")
    return data["keyring"]


def authentic_keyring(raw):
    """Byte authenticity is independent of the image keyring's permission bits."""
    pin = keyring_policy()
    if (
        type(raw) is not bytes
        or len(raw) != pin["bytes"]
        or hashlib.sha256(raw).hexdigest() != pin["sha256"]
    ):
        raise ValueError("Pinned Ubuntu keyring bytes refused")
    return raw


def read_pinned_keyring():
    """Read only the bounded regular public asset; reauthenticate the RAM bytes."""
    pin = keyring_policy()
    descriptor = os.open(PINNED_KEYRING, os.O_RDONLY | os.O_NOFOLLOW)
    primary = None
    try:
        metadata = os.fstat(descriptor)
        if not stat.S_ISREG(metadata.st_mode) or metadata.st_size != pin["bytes"]:
            raise ValueError("Pinned Ubuntu keyring image shape refused")
        raw = os.read(descriptor, pin["bytes"] + 1)
        return authentic_keyring(raw)
    except BaseException as error:
        primary = error
        raise
    finally:
        try:
            os.close(descriptor)
        except OSError:
            if primary is None:
                raise


def admitted_uri(uri):
    """No unlisted host, local archive, credentials, port or hidden URI component."""
    address = urlsplit(uri)
    host = address.hostname or ""
    return (
        address.scheme in ("http", "https")
        and address.username is None
        and address.password is None
        and address.port is None
        and not address.query
        and not address.fragment
        and address.path.rstrip("/") == "/ubuntu"
        and (
            host == "archive.ubuntu.com"
            or host.endswith(".archive.ubuntu.com")
            or host == "security.ubuntu.com"
        )
    )


def admitted_mirrors(raw):
    """Preserve the runner's exact signed-Ubuntu mirror order and priority bytes."""
    if type(raw) is not bytes or not 0 < len(raw) <= ORIGIN_MAX_BYTES:
        raise ValueError("Ubuntu mirror source size refused")
    listed = False
    for line in raw.decode("utf-8", errors="strict").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        parts = line.split()
        if (
            not 1 <= len(parts) <= 2
            or not admitted_uri(parts[0])
            or (len(parts) == 2 and re.fullmatch(r"priority:[1-9][0-9]*", parts[1]) is None)
        ):
            raise ValueError("Foreign Ubuntu mirror authority refused")
        listed = True
    if not listed:
        raise ValueError("Ubuntu mirror source is empty")
    return raw


def next_mirror_first(raw):
    """The admitted list with its first mirror moved last; no mirror comes or goes."""
    rows = [
        line.split()
        for line in admitted_mirrors(raw).decode("utf-8").splitlines()
        if line.strip() and not line.startswith("#")
    ]
    if len(rows) == 1:
        return raw
    # APT tries the lowest priority number first, and an unnumbered mirror last.
    rows.sort(key=lambda row: int(row[1].split(":")[1]) if len(row) == 2 else sys.maxsize)
    ordered = rows[1:] + rows[:1]
    return "".join(
        "%s\tpriority:%d\n" % (row[0], place) for place, row in enumerate(ordered, 1)
    ).encode("utf-8")


def source_records(raw):
    """Parse the one canonical stanza grammar before selecting active origins."""
    if type(raw) is not bytes or not raw or len(raw) > ORIGIN_MAX_BYTES:
        raise ValueError("Ubuntu archive source size refused")
    text = raw.decode("utf-8", errors="strict")
    records, current = [], {}
    for line in text.splitlines() + [""]:
        if line.startswith("#"):
            continue
        if not line.strip():
            if current:
                records.append(current)
                current = {}
            continue
        if line[0].isspace() or ":" not in line:
            raise ValueError("Ubuntu archive source record refused")
        key, value = line.split(":", 1)
        if key in current or key not in {
            "Types",
            "URIs",
            "Suites",
            "Components",
            "Signed-By",
            "Architectures",
            "Enabled",
        }:
            raise ValueError("Ubuntu archive source field refused")
        current[key] = value.strip()
    if not records:
        raise ValueError("Ubuntu archive source is empty")
    for record in records:
        if (
            record.get("Types") != "deb"
            or record.get("Signed-By") != KEYRING_NAME
            or record.get("Enabled", "yes") != "yes"
            or not record.get("Suites")
            or not record.get("Components")
            or not record.get("URIs")
        ):
            raise ValueError("Ubuntu archive signature policy refused")
        for uri in record["URIs"].split():
            if uri != MIRROR_URI and not admitted_uri(uri):
                raise ValueError("Foreign Ubuntu archive authority refused")
    return records


def source_uses_mirrors(raw):
    """Only a URI in an admitted active stanza selects the mirror-list origin."""
    return any(MIRROR_URI in record["URIs"].split() for record in source_records(raw))


def admitted_source(raw, mirrors=None):
    """Refuse foreign archives, unsigned stanzas and weakened trust directives."""
    if source_uses_mirrors(raw):
        admitted_mirrors(mirrors)
    return raw


def package_arguments(arguments):
    """Keep package selection while prohibiting an override of archive policy."""
    packages = False
    for argument in arguments:
        if not argument or "\x00" in argument:
            raise ValueError("APT package argument refused")
        if argument.startswith("-"):
            if argument not in ("-y", "--no-install-recommends"):
                raise ValueError("APT policy override refused")
        else:
            packages = True
    if not packages:
        raise ValueError("APT package selection is empty")
    return list(arguments)


# Wall-clock deadline of each apt-get or apt-cache call. Acquire::http::Timeout
# bounds one stalled read only, and a Common "Install native validation tools"
# step once hung for more than 95 minutes, so a call that outlives this is
# killed and fails the step instead of holding the runner for its six hours.
# The runners' Azure mirror moved for hours at a few hundred KB/s on
# 2026-11-05: the 114 MB Playwright install kept downloading when 600 s
# stopped it, three times in a row. Twenty minutes still ends a hung call.
APT_COMMAND_TIMEOUT_SECONDS = 1200

# The network calls (index update and archive download) are retried in the same
# private lists and cache directories, so a later attempt resumes the archives
# and partial files an earlier one left. Acquire::http::Timeout sees a total
# stall only: a mirror at a few dozen KB/s keeps its connection, and three
# attempts of 600 s on that same mirror outlasted the 30-minute step of the
# browser install (run 52755350586, 2026-12-30). So an attempt ended by its
# deadline puts the next listed mirror first, and the first attempt is short: a
# healthy mirror gives those 126 MB in under a minute. The later ones are
# longer, for a runner whose every mirror is slow, and both calls together stay
# under the 30 minutes. The last failure is raised unchanged; the offline dpkg
# install is never retried, since killing it could leave dpkg interrupted.
APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS = (120, 240, 480)
APT_DOWNLOAD_ATTEMPTS = len(APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS)
APT_DOWNLOAD_BACKOFF_SECONDS = (15, 30)

# A caller that something waits for bounds the whole acquisition itself. Stopping
# from inside keeps the archives already fetched for the cache, which a runner
# that kills the step does not, so the next run resumes them.
DEADLINE_ARGUMENT = re.compile(r"--deadline-seconds=([1-9][0-9]{0,4})")
# A caller of a few small archives names a shorter try of their download: on
# 2026-12-30 a mirror that all but stopped inside one of 14 MB kept the ten
# minutes of the first, and the job ended before the second could resume it.
ATTEMPT_ARGUMENT = re.compile(r"--download-attempt-seconds=([1-9][0-9]{0,4})")


def command_prefix(directory):
    """Use the same isolated indexes and signature policy for both operations."""
    options = {
        "Dir::Etc::SourceList": str(directory / "ubuntu.sources"),
        "Dir::Etc::SourceParts": "-",
        "Dir::State::lists": str(directory / "lists"),
        "Dir::Cache": str(directory / "cache"),
        "APT::Update::Error-Mode": "any",
        "APT::Get::AllowUnauthenticated": "false",
        "Acquire::AllowInsecureRepositories": "false",
        "Acquire::AllowDowngradeToInsecureRepositories": "false",
        # A stalled mirror connection held one package for 120 s per try, so a
        # 41 MB install outlasted its 10-minute step (run 39850037912). A stall
        # now fails within 30 s and the retry moves to the next listed mirror.
        "Acquire::http::Timeout": "30",
        "Acquire::Retries": "5",
    }
    return ["/usr/bin/apt-get"] + [
        value for key, item in options.items() for value in ("-o", key + "=" + item)
    ]


def private_sources(raw, directory):
    """Relocate only the admitted key/mirror references; preserve all other bytes."""
    text = raw.decode("utf-8", errors="strict")
    lines = []
    for line in text.splitlines(keepends=True):
        if line.startswith("Signed-By:"):
            before = line.split(":", 1)[1].strip()
            if before != KEYRING_NAME:
                raise ValueError("Ubuntu private signer relocation refused")
            line = line.replace(before, str(directory / "ubuntu-archive-keyring.gpg"))
        elif line.startswith("URIs:"):
            line = line.replace(MIRROR_URI, "mirror+file:" + str(directory / "apt-mirrors.txt"))
        lines.append(line)
    return "".join(lines).encode("utf-8")


def write_private(path, raw, role):
    """Publish a closed exclusive read-only file before the first APT dispatch."""
    with path.open("xb") as stream:
        if stream.write(raw) != len(raw):
            raise OSError("Incomplete Ubuntu private authority write")
        stream.flush()
        os.fsync(stream.fileno())
    path.chmod(0o444)
    require_owned(path.lstat(), role)
    if path.read_bytes() != raw:
        raise ValueError("Ubuntu private authority bytes changed")


# One --print-uris line: quoted URI, archive file name, size and a hash whose
# algorithm APT chooses (MD5Sum on apt 2.8), so the hash is read separately.
PRINTED_URI = re.compile(r"'[^'\s]+' ([A-Za-z0-9.+~%_-]+\.deb) ([0-9]+) [A-Za-z0-9]+:[0-9a-f]+")
INDEX_FIELD = re.compile(r"(Filename|Size|SHA256): (\S+)")


def planned_archives(listing):
    """Parse the archives APT will fetch; an unknown line refuses the whole plan."""
    plan = []
    for line in listing.splitlines():
        if not line.strip():
            continue
        match = PRINTED_URI.fullmatch(line.strip())
        if match is None:
            raise ValueError("APT download plan line refused")
        plan.append((match.group(1), int(match.group(2))))
    return plan


def index_selectors(plan):
    """The package=version selectors apt-cache needs for each planned archive."""
    selectors = []
    for name, _size in plan:
        parts = name[: -len(".deb")].split("_")
        if len(parts) != 3:
            raise ValueError("APT archive name refused")
        selectors.append(parts[0] + "=" + unquote(parts[1]))
    return selectors


def index_digests(stanzas, plan):
    """Map each planned archive to the SHA256 the signed index records for it."""
    sizes = dict(plan)
    digests = {}
    for stanza in stanzas.split("\n\n"):
        fields = dict(
            INDEX_FIELD.fullmatch(line).groups()
            for line in stanza.splitlines()
            if INDEX_FIELD.fullmatch(line)
        )
        name = fields.get("Filename", "").rpartition("/")[-1]
        if name in sizes and fields.get("Size") == str(sizes[name]) and "SHA256" in fields:
            digests[name] = fields["SHA256"]
    return digests


def read_cached_archive(path, size):
    """Read one regular cached archive of the planned size, never through a link."""
    try:
        descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        return None
    except OSError as error:
        # A link in the cache is never followed; APT downloads that archive.
        if error.errno == errno.ELOOP:
            return None
        raise
    try:
        metadata = os.fstat(descriptor)
        if not stat.S_ISREG(metadata.st_mode) or metadata.st_size != size:
            return None
        chunks, length = [], 0
        while length <= size:
            block = os.read(descriptor, min(1 << 20, size + 1 - length))
            if not block:
                break
            chunks.append(block)
            length += len(block)
        return b"".join(chunks) if length == size else None
    finally:
        os.close(descriptor)


def import_cached_archives(plan, digests, restored, archives):
    """Seed the private archive directory with cached files the signed index names.

    APT reuses a file already in its archive directory after checking only its
    size, so each cached file is admitted here only when its bytes match the
    hash of the signed index this call just fetched. Anything else is left to
    APT to download.
    """
    admitted = 0
    for name, size in plan:
        digest = digests.get(name)
        raw = read_cached_archive(restored / name, size) if digest else None
        if raw is None or hashlib.sha256(raw).hexdigest() != digest:
            continue
        with (archives / name).open("xb") as stream:
            stream.write(raw)
        admitted += 1
    print("Ubuntu archive cache: %d of %d planned archives reused" % (admitted, len(plan)))


def export_used_archives(plan, archives, used, *, downloaded_only=False):
    """Keep the archives this call installed for the next run's cache.

    With downloaded_only, an install stopped mid-download keeps the archives it
    completed (partial ones stay in archives/partial): on 2026-11-05 a slow
    mirror stopped the same install three runs in a row, each from zero. The
    next run's import admits a kept file only when it matches the signed index.
    """
    for name, _size in plan:
        source, target = archives / name, used / name
        if downloaded_only and not source.is_file():
            continue
        if not target.exists():
            target.write_bytes(source.read_bytes())


def turn_mirrors(directory):
    """Republish the private mirror list, at the path the sources name, turned by one."""
    path = directory / "apt-mirrors.txt"
    turned = next_mirror_first(path.read_bytes())
    directory.chmod(0o755)
    path.unlink()
    write_private(path, turned, "private-mirrors")
    directory.chmod(0o555)


def run_network_call(
    execute,
    argv,
    label,
    sleep,
    leave_slow_mirror=lambda: None,
    bounds=APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS,
):
    """Run one APT network call with bounded attempts; the last failure stands."""
    for attempt in range(1, APT_DOWNLOAD_ATTEMPTS):
        bound = bounds[attempt - 1]
        try:
            return execute(argv, check=True, timeout=bound)
        except subprocess.TimeoutExpired as failure:
            reason = "exceeded %d s" % bound
            stopped = failure
            leave_slow_mirror()
        except subprocess.CalledProcessError as failure:
            reason = "exited with status %d" % failure.returncode
            stopped = failure
        delay = APT_DOWNLOAD_BACKOFF_SECONDS[attempt - 1]
        try:
            print(
                "APT %s attempt %d of %d %s; retrying in %d s"
                % (label, attempt, APT_DOWNLOAD_ATTEMPTS, reason, delay),
                file=sys.stderr,
                flush=True,
            )
        except Exception:
            # An unannounced retry would read as a hang: the APT status stands.
            stopped.add_note("APT retry notice unavailable")
            raise stopped from None
        sleep(delay)
    try:
        return execute(argv, check=True, timeout=bounds[-1])
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as failure:
        failure.add_note(
            "APT %s failed on each of its %d attempts" % (label, APT_DOWNLOAD_ATTEMPTS)
        )
        raise


def deb_cache_directories(root):
    """The restored and used halves of a runner-owned cache; links are refused."""
    root = Path(root)
    halves = (root / "restored", root / "used")
    for path in (root,) + halves:
        if not stat.S_ISDIR(path.lstat().st_mode):
            raise ValueError("Ubuntu archive cache directory refused")
    return halves


def acquire(
    raw,
    arguments,
    execute=subprocess.run,
    *,
    keyring=None,
    mirrors=None,
    deb_cache=None,
    capture=subprocess.run,
    sleep=time.sleep,
    attempt_seconds=None,
):
    """Wait for each actual APT operation before disposing its private authorities."""
    raw = admitted_source(raw, mirrors)
    arguments = package_arguments(arguments)
    keyring = authentic_keyring(read_pinned_keyring() if keyring is None else keyring)
    temporary = tempfile.TemporaryDirectory(prefix="ergopti-ubuntu-apt-")
    primary = None
    try:
        directory = Path(temporary.name)
        for name in ("lists", "cache"):
            (directory / name).mkdir(mode=0o755)
        write_private(directory / "ubuntu-archive-keyring.gpg", keyring, "private-keyring")
        mirrored = source_uses_mirrors(raw)

        def leave_slow_mirror():
            if mirrored:
                turn_mirrors(directory)

        if mirrored:
            write_private(
                directory / "apt-mirrors.txt", admitted_mirrors(mirrors), "private-mirrors"
            )
        write_private(
            directory / "ubuntu.sources", private_sources(raw, directory), "private-source"
        )
        # Read/traverse is enough for _apt; only private lists/cache are mutable.
        directory.chmod(0o555)
        require_owned(directory.lstat(), "private-namespace", directory=True)
        prefix = command_prefix(directory)
        run_network_call(execute, prefix + ["update"], "index update", sleep, leave_slow_mirror)
        plan = []
        if deb_cache is not None:
            restored, used = deb_cache_directories(deb_cache)
            listing = capture(
                prefix + ["--print-uris", "-qq", "install", *arguments],
                check=True,
                capture_output=True,
                text=True,
                timeout=APT_COMMAND_TIMEOUT_SECONDS,
            ).stdout
            plan = planned_archives(listing)
            digests = {}
            if plan:
                digests = index_digests(
                    capture(
                        ["/usr/bin/apt-cache"] + prefix[1:] + ["show", *index_selectors(plan)],
                        check=True,
                        capture_output=True,
                        text=True,
                        timeout=APT_COMMAND_TIMEOUT_SECONDS,
                    ).stdout,
                    plan,
                )
            archives = directory / "cache" / "archives"
            (archives / "partial").mkdir(mode=0o755, parents=True)
            import_cached_archives(plan, digests, restored, archives)
        try:
            run_network_call(
                execute,
                prefix + ["install", "--download-only", *arguments],
                "download",
                sleep,
                leave_slow_mirror,
                APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS
                if attempt_seconds is None
                else (attempt_seconds,) * APT_DOWNLOAD_ATTEMPTS,
            )
            execute(
                prefix + ["install", *arguments], check=True, timeout=APT_COMMAND_TIMEOUT_SECONDS
            )
        except BaseException:
            if deb_cache is not None:
                export_used_archives(plan, archives, used, downloaded_only=True)
            raise
        if deb_cache is not None:
            export_used_archives(plan, archives, used)
    except BaseException as error:
        primary = error
        raise
    finally:
        try:
            temporary.cleanup()
        except OSError:
            if primary is None:
                raise
            # Preserve the actual status and a typed refusal even when optional
            # stderr reporting is unavailable. New cancellation still propagates.
            primary.add_note("Ubuntu private authority cleanup refused")
            try:
                print("Ubuntu private authority cleanup refused", file=sys.stderr)
            except (KeyboardInterrupt, SystemExit):
                raise
            except Exception:
                primary.add_note("Ubuntu private authority cleanup reporting unavailable")


class DeadlineReached(Exception):
    """The caller's own bound: unlike a stalled download, it is never retried."""


def within_deadline(arguments, action):
    """Run the action on the package arguments, inside the deadline they may name."""
    named = DEADLINE_ARGUMENT.fullmatch(arguments[0]) if arguments else None
    if named is None:
        return action(arguments)
    seconds = int(named[1])

    def stop(_signal, _frame):
        raise DeadlineReached(
            f"Ubuntu archives not ready in {seconds} s; the fetched ones are kept"
        )

    previous = signal.signal(signal.SIGALRM, stop)
    signal.alarm(seconds)
    try:
        return action(arguments[1:])
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)


def apt_source_layout(directory=SOURCES_DIR, listing=SOURCES_LIST):
    """Name every APT source file and its size, never a body, for a refusal note.

    A runner image that moves its archive origin out of ubuntu.sources (an
    AWS-hosted ubuntu-26.04 runner refused an empty one in CI run
    43687747663) is then recorded by the refusal itself.
    """
    rows = []
    for path in (listing, *sorted(directory.iterdir() if directory.is_dir() else ())):
        try:
            metadata = path.lstat()
        except FileNotFoundError:
            rows.append(f"{path}: absent")
            continue
        kind = "regular" if stat.S_ISREG(metadata.st_mode) else "other"
        rows.append(f"{path}: {kind}, {metadata.st_size} bytes")
    return "APT source layout: " + "; ".join(rows)


def main(arguments):
    """Require owned origins; supply the independently authenticated private anchor."""
    if sys.platform != "linux" or os.geteuid() != 0:
        raise RuntimeError("Ubuntu CI acquisition requires its privileged Linux owner")
    try:
        raw = read_owned_origin(SOURCE, "source")
    except ValueError as refusal:
        # The refusal stands; the note records the shape this runner has.
        refusal.add_note(apt_source_layout())
        raise
    mirrors = None
    if source_uses_mirrors(raw):
        mirrors = read_owned_origin(MIRRORS, "mirrors")
    keyring = read_pinned_keyring()
    named = {}
    attempt = ATTEMPT_ARGUMENT.fullmatch(arguments[0]) if arguments else None
    if attempt is not None:
        named["attempt_seconds"] = int(attempt[1])
        arguments = arguments[1:]
    if DEB_CACHE.exists():
        named["deb_cache"] = DEB_CACHE
    acquire(raw, arguments, keyring=keyring, mirrors=mirrors, **named)


if __name__ == "__main__":
    try:
        within_deadline(sys.argv[1:], main)
    except subprocess.CalledProcessError as failure:
        sys.exit(failure.returncode or 1)
    except subprocess.TimeoutExpired as failure:
        print(f"APT command exceeded {failure.timeout} s and was stopped", file=sys.stderr)
        sys.exit(1)
    except DeadlineReached as failure:
        print(failure, file=sys.stderr)
        sys.exit(1)
