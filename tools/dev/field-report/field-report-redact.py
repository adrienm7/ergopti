#!/usr/bin/env python3
# tools/dev/field-report/field-report-redact.py
"""Remove the machine's identity from a field report, or refuse to commit it.

A field report is pushed to a public repository. The day logs go through
field-log-scrub.py, but every other step of a collector captures a command's
raw output: `ls -la` names the file owner, `lsof` the process owner, a path
names the home folder. On a Mac bound to a company directory the owner is the
directory login with its domain (`login@corp.domain`), so one `ls -la` was
enough to publish the employer's account name in every report of the
2026-10-30 to 2026-11-09 field branches.

Two modes:

- `<folder>`: rewrites every text file under the report folder with the
  machine's identity replaced by placeholders, then verifies that nothing of it
  is left. A binary file that holds an identity token is deleted and named on
  stderr: it cannot be rewritten, and publishing it is not an option. So is a
  link, which git commits as its target path, and a UTF-16 file that holds
  anything a report never keeps. Exits 1
  when the verification still finds a token, so the collector commits nothing.
- `--staged`: the pre-commit gate. Reads the lines the index adds and exits 1
  when one holds the home folder, the directory login or its domain, or the
  host name of this machine, whatever file it is in.

The identity is read from this machine when the script runs: the repository
never holds the values it looks for. It includes the machine's serial number,
hardware UUID and machine id; any MAC address and any value a tool labels as a
serial number or hardware UUID is replaced too, whoever's it is (the
collectors' device and environment facts sit next to such output).
"""

import argparse
import codecs
import getpass
import os
import pathlib
import platform
import re
import socket
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated projection)

# A token shorter than this would also mask ordinary words of the report.
MIN_TOKEN_LENGTH = 3
# Any e-mail address, a directory login with its domain included; the part
# before the @ may hold any non-ASCII character. The top
# level label is alphabetic, so a version pin such as `uv@0.5.1` is kept, and
# not a source file extension (`step@Owner.swift` names a code location).
EMAIL = re.compile(
    r"[A-Za-z0-9._%+\-\u0080-\U0010ffff]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*"
    r"\.(?!(?:swift|lua|ahk|py|js|cjs|mjs|ts|json|sh|ps1|txt|log|md|toml|plist)\b)[A-Za-z]{2,}\b"
)
# Someone's home folder on any OS, whoever's it is; placeholders and the
# shared folders are not a person. A folder name may hold spaces ("Jean Dupont"):
# as in the diagnostics of the app (redaction.json), it is that long only when
# this makes it end where a name does, so the sentence after a path stays.
NAME_MAX_WORDS = 3
_NAME_WORD = r"[^\\/\s'\":;|=,+*?<>\[\]]+"
_MORE_WORDS = r"(?: " + _NAME_WORD + r"){1," + str(NAME_MAX_WORDS - 1) + r"}"
_NAME_SPACES = r"(?:(?<![,;])" + _MORE_WORDS + r"(?=[\\/'\":)]|[\r\n]|\Z))?"
HOME_PATHS = (
    (re.compile(r"(/Users/)(?!Shared\b|<)[^/\s'\"\\:]+" + _NAME_SPACES), r"\1<user>"),
    (re.compile(r"(/home/)(?!<)[^/\s'\"\\:]+" + _NAME_SPACES), r"\1<user>"),
    (
        re.compile(
            r"([A-Za-z]:(?:\\\\|\\|/)Users(?:\\\\|\\|/))(?!Public\b|Default\b|<)[^\\/\s'\"]+"
            + _NAME_SPACES
        ),
        r"\1<user>",
    ),
)
PLACEHOLDER_EMAIL = "<email>"
PLACEHOLDER_HOME = "~"
# What may not touch a home folder for it to be one: no path or word character
# before it (it starts a path), and no name character after it (its last name
# ends there, at a separator, a space, a quote or the end).
HOME_BEFORE = r"(?<![A-Za-z0-9_./-])"
HOME_AFTER = r"(?![A-Za-z0-9_.-])"
# Beside the profile of "jean", "/Users/Jean Dupont/" is someone else's.
OTHER_PROFILE_AFTER = r"(?!" + _MORE_WORDS + r"[\\/])"
# A network hardware address (Wi-Fi, Ethernet, a Bluetooth keyboard): it names
# the device for life, so no report keeps one, whoever's it is.
MAC_ADDRESS = re.compile(
    r"(?<![0-9A-Fa-f:-])[0-9A-Fa-f]{2}(?:([:-])[0-9A-Fa-f]{2})(?:\1[0-9A-Fa-f]{2}){4}(?![0-9A-Fa-f:-])"
)
PLACEHOLDER_MAC = "<mac>"
# A value a tool labels as a serial number or a hardware UUID (system_profiler,
# ioreg, a device listing): the label stays, the value goes.
LABELLED_SERIAL = re.compile(
    r"(?P<label>(?:Serial Number(?: \(system\))?|SerialNumber|serial_number|serial-number|IOPlatformSerialNumber"
    r"|Hardware UUID|Provisioning UDID|IOPlatformUUID|product_uuid|board_serial|product_serial)\"?\s*[:=]\s*\"?)"
    r"(?P<value>(?!<)[A-Za-z0-9][A-Za-z0-9-]{3,})",
    re.IGNORECASE,
)
PLACEHOLDER_SERIAL = "<serial>"
# Every placeholder: a machine named "mac" must not rewrite "<mac>".
PLACEHOLDER = r"<(?:user|email|domain|host|name|mac|serial)>"
# A placeholder still followed by a domain: a redaction that ran out of order.
LEFTOVER_DOMAIN = re.compile(r"<(?:user|email)>@[A-Za-z0-9.-]+")
# A hunk header of `git diff`, with the number of lines it adds (1 when unsaid).
HUNK = re.compile(r"^@@ -\S+ \+\d+(?:,(\d+))? @@")


def _run(command):
    """Returns one command's stripped output, or an empty string when it fails.

    Args:
        command: The argument list.

    Returns:
        Its standard output, stripped.
    """
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=10, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return result.stdout.strip() if result.returncode == 0 else ""


def _posix_accounts():
    """Returns the account names and full names the password database gives.

    Returns:
        A pair of sets: login names, full names.
    """
    try:
        import pwd  # POSIX only
    except ImportError:
        return set(), set()
    logins, names = set(), set()
    uids = {os.getuid()}
    try:
        uids.add(os.stat(pathlib.Path.home()).st_uid)
    except OSError:
        pass
    for uid in uids:
        try:
            entry = pwd.getpwuid(uid)
        except KeyError:
            continue
        logins.add(entry.pw_name)
        names.add(entry.pw_gecos.split(",")[0])
    return logins, names


def identity():
    """Collects what names this machine and its user.

    Returns:
        A dict of sets: `homes`, `logins` (with any `login@domain` form),
        `domains`, `hosts` and `names` (full names).
    """
    logins, names = _posix_accounts()
    for variable in ("USER", "LOGNAME", "USERNAME"):
        logins.add(os.environ.get(variable, ""))
    try:
        logins.add(getpass.getuser())
    except (OSError, KeyError):
        pass
    if platform.system() == "Darwin":
        names.add(_run(["id", "-F"]))
        # `ls -l` asks the directory for the owner, which can answer with the
        # domain the local account name lacks.
        logins.add(_run(["stat", "-f", "%Su", str(pathlib.Path.home())]))
    domains = {os.environ.get("USERDOMAIN", ""), os.environ.get("USERDNSDOMAIN", "")}
    for login in list(logins):
        # Without an @ this adds the login again and an empty domain, dropped below.
        local, _, domain = login.partition("@")
        logins.add(local)
        domains.add(domain)
        if "\\" in login:
            domain, _, local = login.partition("\\")
            logins.add(local)
            domains.add(domain)
    # Each label of a directory domain names the organisation on its own
    # (`login.corp` → `corp`), wherever it appears without the login.
    domains |= {label for domain in domains for label in domain.split(".")}
    hosts = {os.environ.get("COMPUTERNAME", ""), socket.gethostname(), socket.getfqdn()}
    if platform.system() == "Darwin":
        for key in ("ComputerName", "LocalHostName", "HostName"):
            hosts.add(_run(["scutil", "--get", key]))
    hosts |= {host.split(".")[0] for host in hosts}
    serials = _machine_serials()
    homes = {
        str(pathlib.Path.home()),
        os.environ.get("HOME", ""),
        os.environ.get("USERPROFILE", ""),
    }
    # A generic machine or account name names nobody, and masking it would
    # rewrite ordinary words of the report (REPO_ROOT, "user"). A two-letter
    # one (`ad`, `fr`) is already too short to be a token.
    generic = {
        "localhost",
        "localhost.localdomain",
        "local",
        "workgroup",
        "root",
        "user",
        "admin",
        "administrator",
        "runner",
        "guest",
        # Directory and DNS labels that name no organisation.
        "login",
        "corp",
        "lan",
        "intra",
        "intranet",
        "domain",
        "com",
        "net",
        "org",
    }

    def keep(values):
        return {v for v in values if v and len(v) >= MIN_TOKEN_LENGTH and v.lower() not in generic}

    return {
        "homes": keep(homes),
        "logins": keep(logins),
        "domains": keep(domains),
        "hosts": keep(hosts),
        "names": keep(names),
        "serials": {v for v in serials if v and len(v) >= SERIAL_MIN_LENGTH},
    }


# A serial or machine id shorter than this is a placeholder value ("0", "None").
SERIAL_MIN_LENGTH = 6
# The values firmware uses when it has no serial: they name no machine.
SERIAL_PLACEHOLDERS = {
    "none",
    "default string",
    "to be filled by o.e.m.",
    "system serial number",
    "0",
}


def _machine_serials():
    """Returns this machine's serial numbers, hardware UUIDs and machine id.

    The facts the collectors add (hardware model, devices) sit next to places
    a tool may print them; reading them here lets the redaction prove none is
    left, whatever command printed it.

    Returns:
        A set of strings, empty when none is readable.
    """
    values = set()
    system = platform.system()
    if system == "Darwin":
        text = _run(["ioreg", "-rd1", "-c", "IOPlatformExpertDevice"])
        for key in ("IOPlatformSerialNumber", "IOPlatformUUID"):
            match = re.search(r'"{}" = "([^"]+)"'.format(key), text)
            if match:
                values.add(match.group(1))
    elif system == "Linux":
        for path in (
            "/sys/class/dmi/id/product_serial",
            "/sys/class/dmi/id/product_uuid",
            "/sys/class/dmi/id/board_serial",
            "/sys/class/dmi/id/chassis_serial",
            "/etc/machine-id",
        ):
            try:
                values.add(pathlib.Path(path).read_text(encoding="utf-8").strip())
            except OSError:
                pass
    elif system == "Windows":
        text = _run(
            [
                "powershell",
                "-NoProfile",
                "-NonInteractive",
                "-Command",
                "(Get-CimInstance Win32_BIOS).SerialNumber; (Get-CimInstance Win32_ComputerSystemProduct).UUID; "
                "(Get-ItemProperty 'HKLM:\\SOFTWARE\\Microsoft\\Cryptography').MachineGuid",
            ]
        )
        values |= {line.strip() for line in text.splitlines()}
    return {v for v in values if v.lower() not in SERIAL_PLACEHOLDERS}


def _spellings(value):
    """Returns a value as text and as a JSON or Lua string escapes it.

    Args:
        value: One identity token.

    Returns:
        The set of its spellings.
    """
    return {value, value.replace("/", "\\/"), value.replace("\\", "\\\\")}


def replacements(ident):
    """Builds the ordered (pattern, placeholder) list of one identity.

    The home folder goes first, as `~`, then the longest tokens: a login with
    its domain is replaced whole, before its parts.

    Args:
        ident: The identity() dict.

    Returns:
        A list of (compiled pattern, placeholder) pairs.
    """
    pairs = []
    for home in sorted(ident["homes"], key=len, reverse=True):
        for spelling in _spellings(home):
            # A home only where a path starts and its last name ends: root's
            # /root otherwise matches the /Root of the video app's Root.tsx component.
            pattern = HOME_BEFORE + re.escape(spelling) + HOME_AFTER
            if any(rule.fullmatch(spelling) for rule, _ in HOME_PATHS):
                pattern += OTHER_PROFILE_AFTER
            pairs.append((re.compile(pattern, re.IGNORECASE), PLACEHOLDER_HOME))
    tokens = [(v, "<user>") for v in ident["logins"]]
    tokens += [(v, "<domain>") for v in ident["domains"]]
    tokens += [(v, "<host>") for v in ident["hosts"]]
    tokens += [(v, "<name>") for v in ident["names"]]
    tokens += [(v, PLACEHOLDER_SERIAL) for v in ident.get("serials", ())]
    for value, placeholder in sorted(tokens, key=lambda pair: len(pair[0]), reverse=True):
        # Bounded by non-word characters: the login `ana` leaves `banana`.
        pattern = r"(?<![A-Za-z0-9])" + re.escape(value) + r"(?![A-Za-z0-9])"
        if re.fullmatch(PLACEHOLDER, f"<{value}>", re.IGNORECASE):
            pattern = r"(?!(?<=<)" + re.escape(value) + r">)" + pattern
        pairs.append((re.compile(pattern, re.IGNORECASE), placeholder))
    return pairs


def _redact_once(text, pairs):
    """Applies every rule once, in order.

    Args:
        text: The text to rewrite.
        pairs: The replacements() list.

    Returns:
        The rewritten text.
    """
    # The generic forms first: replacing the login alone would leave its
    # domain behind (`<user>@corp.domain`), which no later pattern matches.
    text = EMAIL.sub(PLACEHOLDER_EMAIL, text)
    text = LABELLED_SERIAL.sub(lambda m: m.group("label") + PLACEHOLDER_SERIAL, text)
    text = MAC_ADDRESS.sub(PLACEHOLDER_MAC, text)
    # The other profiles before the tokens: a login or a name inside a folder
    # name would cut it, and leave the rest of it.
    homes = [pair for pair in pairs if pair[1] == PLACEHOLDER_HOME]
    tokens = [pair for pair in pairs if pair[1] != PLACEHOLDER_HOME]
    for pattern, placeholder in (*homes, *HOME_PATHS, *tokens):
        text = pattern.sub(placeholder, text)
    return text


def redact_text(text, pairs):
    """Returns text without the identity, the e-mail addresses or home paths.

    The rules run until none finds anything: one replacement can uncover what
    another one looks for (an address glued to a MAC address), and a second run
    over a report must change nothing. No rule matches a placeholder, so each
    round leaves less to replace.

    Args:
        text: The text to rewrite.
        pairs: The replacements() list.

    Returns:
        The rewritten text.
    """
    while (clean := _redact_once(text, pairs)) != text:
        text = clean
    return text


def leaks(text, pairs):
    """Lists what of the identity a text still holds.

    Args:
        text: The text to check.
        pairs: The replacements() list.

    Returns:
        The matched fragments, empty when the text is clean.
    """
    found = [m.group(0) for pattern, _ in pairs for m in pattern.finditer(text)]
    found += [m.group(0) for m in EMAIL.finditer(text)]
    found += [m.group(0) for m in LEFTOVER_DOMAIN.finditer(text)]
    found += [m.group(0) for m in MAC_ADDRESS.finditer(text)]
    found += [m.group("value") for m in LABELLED_SERIAL.finditer(text)]
    found += [m.group(0) for pattern, _ in HOME_PATHS for m in pattern.finditer(text)]
    return found


def _binary_leaks(data, pairs):
    """Tells whether binary bytes hold what a report never keeps.

    A file marked as UTF-16 is text, so every rule of leaks() applies to it.
    Other bytes are searched for the identity, in UTF-8 and UTF-16.

    Args:
        data: The file's bytes.
        pairs: The replacements() list.

    Returns:
        True when one token is found.
    """
    marked = data.startswith((codecs.BOM_UTF16_LE, codecs.BOM_UTF16_BE))
    if marked and leaks(data.decode("utf-16", errors="replace"), pairs):
        return True
    # A UTF-16 string inside binary data starts on either parity.
    for encoding, start in (("utf-8", 0), ("utf-16-le", 0), ("utf-16-le", 1)):
        text = data[start:].decode(encoding, errors="ignore")
        if any(pattern.search(text) for pattern, _ in pairs):
            return True
    return False


def redact_folder(folder, pairs):
    """Rewrites a report folder in place, then verifies it.

    Args:
        folder: The report folder.
        pairs: The replacements() list.

    Returns:
        The list of (path, fragment) leaks still found, empty when clean.
    """
    remaining = []
    for path in sorted(p for p in folder.rglob("*") if p.is_symlink() or p.is_file()):
        relative = path.relative_to(folder).as_posix()
        # Reading or writing through a link leaves the report folder.
        if path.is_symlink():
            path.unlink()
            print(
                f"[field-report-redact] withheld {relative}: a link, not a report.",
                file=sys.stderr,
            )
            continue
        if leaks(relative, pairs):
            path.unlink()
            print(
                f"[field-report-redact] withheld {relative}: its name holds an identity.",
                file=sys.stderr,
            )
            continue
        data = path.read_bytes()
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            if _binary_leaks(data, pairs):
                path.unlink()
                print(
                    f"[field-report-redact] withheld {relative}: a binary file naming the user.",
                    file=sys.stderr,
                )
            continue
        clean = redact_text(text, pairs)
        # UTF-16 without its mark decodes as UTF-8 with a NUL in every character,
        # which hides it from every rule. NUL padding in a log leaks nothing.
        if "\0" in clean and leaks(clean.replace("\0", ""), pairs):
            path.unlink()
            print(
                f"[field-report-redact] withheld {relative}: wide text naming the user.",
                file=sys.stderr,
            )
            continue
        if clean != text:
            path.write_bytes(clean.encode("utf-8"))
        remaining += [(relative, fragment) for fragment in leaks(clean, pairs)]
    return remaining


def _diff_path(name):
    """Reads the file name of a `+++` diff header.

    Git ends a name holding a space with a tab, and quotes a name holding a
    non-ASCII character, its bytes written as octal escapes.

    Args:
        name: The header after `+++ `.

    Returns:
        The path, without its `b/` prefix.
    """
    name = name.rstrip("\t")
    if len(name) >= 2 and name.startswith('"') and name.endswith('"'):
        raw = name[1:-1].encode("latin-1").decode("unicode_escape")
        name = raw.encode("latin-1").decode("utf-8", errors="replace")
    return name[2:] if name.startswith("b/") else name


def _is_pdf_name(path, placeholder, line, match):
    """Tells whether a home match in a PDF is one of its name objects.

    A PDF names its structure with a slash and a word (its trailer's Root key,
    `/Type`), so a home of one path segment, the root account's home in a
    container run as root, spells the
    trailer key of every PDF. In a PDF a home counts only as a path: followed
    by a separator.

    Args:
        path: The staged file's path.
        placeholder: The placeholder of the matching pattern.
        line: The added line.
        match: The match in that line.

    Returns:
        True when the match is to be ignored.
    """
    if placeholder != PLACEHOLDER_HOME or not path.lower().endswith(".pdf"):
        return False
    end = match.end()
    return end >= len(line) or line[end] not in "/\\"


def staged_leaks(pairs):
    """Lists the lines the index adds that hold this machine's identity.

    Only the strong tokens count here (home, directory login with its domain,
    domain, host): a short local login or a full name also appears in ordinary
    source, credits and licences. A file moved or copied from one the commit
    also changes (a folder move that leaves a mirror at the old path) adds only
    the lines that differ from its source: its other lines are already in the
    repository, and a host named like its user would refuse every credit line.

    Args:
        pairs: The replacements() list of the strong identity.

    Returns:
        A list of (file, fragment) pairs.
    """
    diff = subprocess.run(
        ["git", "diff", "--cached", "-C", "--no-color", "--unified=0", "--no-ext-diff", "--text"],
        capture_output=True,
        check=True,
    ).stdout.decode("utf-8", errors="replace")
    found, current, added_left = [], None, 0
    # Only a line feed ends a diff line: an added line may hold a bare carriage
    # return or another Unicode break, and what follows it is added too.
    for line in diff.split("\n"):
        hunk = HUNK.match(line)
        if hunk:
            added_left = int(hunk.group(1) or 1)
        # An added line "++ x" reads "+++ x": inside a hunk it is no header.
        elif line.startswith("+++ ") and not added_left:
            current = _diff_path(line[4:])
        elif line.startswith("+") and current is not None:
            added_left = max(added_left - 1, 0)
            added = line[1:]
            found += [
                (current, m.group(0))
                for p, placeholder in pairs
                for m in p.finditer(added)
                if not _is_pdf_name(current, placeholder, added, m)
            ]
    return found


def main():
    """Runs one mode and returns the process exit status."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("folder", nargs="?", type=pathlib.Path, help="the report folder to redact")
    target.add_argument("--staged", action="store_true", help="check the lines the index adds")
    arguments = parser.parse_args()
    ident = identity()
    if arguments.staged:
        strong = dict(
            ident, names=set(), logins={v for v in ident["logins"] if "@" in v or "\\" in v}
        )
        found = staged_leaks(replacements(strong))
        for file, fragment in found:
            print(
                f"[identity-gate] {file}: adds '{fragment}', which names this machine or its user.",
                file=sys.stderr,
            )
        if found:
            print(
                f"[identity-gate] Remove or redact it ({rel('tools')}/dev/field-report/field-report-redact.py) before committing.",
                file=sys.stderr,
            )
        return 1 if found else 0
    if not arguments.folder.is_dir():
        print(f"[field-report-redact] {arguments.folder} is not a folder.", file=sys.stderr)
        return 2
    remaining = redact_folder(arguments.folder, replacements(ident))
    for relative, fragment in remaining:
        print(f"[field-report-redact] {relative} still holds '{fragment}'.", file=sys.stderr)
    return 1 if remaining else 0


if __name__ == "__main__":
    sys.exit(main())
