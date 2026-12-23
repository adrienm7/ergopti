#!/usr/bin/env python3
# tools/diagnostics/linux_update_proof.py
"""Update published Linux installations to the package this checkout builds, for real.

An installed copy updates with the code it already has, so no test of the new
code alone can show that it still can. Each published package is installed with
its own installer, then its own updater, unmodified, asks GitHub for the newest
release, downloads it, checks it, installs it and restarts on it
(linux_update_proof.lua).

GitHub is a local server that answers under GitHub's own names, inside private
network and mount namespaces: the published code meets the addresses, the
redirect and the certificate check it always meets, and nothing of the machine
changes. The package offered is the one the build job made, with a version
above every release and the former names the release publishes beside it.

Verdict, for each published release:

1. its updater found, downloaded and installed the new package;
2. the previous installation is kept as a backup;
3. the new daemon was started by that updater, reports the new version and
   loads its modules from the package prepared for a fast start;
4. a personal file of the previous version is still where the new one reads it.

Usage:
    linux_update_proof.py run <linux package> <output>
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib" / "_generated"))
from local_github import HOSTS, NEW_TAG, NEW_VERSION, command, prepare_github, serve  # noqa: E402
from repo_paths import rel, repo_root  # noqa: E402  (the generated path projection)

sys.path.append(str(repo_root()))
from tools.lib.git_bash import bash_executable  # noqa: E402

STAMP = "_shared/build_stamp.txt"
SYSTEM_CERTIFICATES = Path("/etc/ssl/certs/ca-certificates.crt")
# What a user wrote, in the configuration folder.
PERSONAL_FILE = "personal_hotstrings.toml"
PERSONAL_TEXT = '# update proof\n[[hotstrings]]\ntrigger = "zzproof"\nreplacement = "kept"\n'
UPDATE_SECONDS = 420
START_SECONDS = 40
# What a refused update prints of the daemon's own log.
LOG_LINES = 60


# ==========================================
# ======= 1/ What GitHub would serve =======
# ==========================================


def linux_archives(package_name):
    """Return the names a release publishes its Linux package under, the current one first."""
    aliases = repo_root() / rel("tools.build", "linux-release-aliases.cjs")
    return (package_name, command("node", str(aliases), "names", package_name).split()[0])


def stamp_version(stamp):
    """Return a package's build stamp with the version of the proof."""
    lines = [line for line in stamp.splitlines() if not line.startswith("version=")]
    return "\n".join([*lines, "version=" + NEW_VERSION]) + "\n"


def make_offered_package(package, directory):
    """Write the package offered to the updaters, and its former names, as a release does.

    Args:
        package: The package the build job made.
        directory: The new folder the local server reads.
    """
    tree = directory.parent / "package"
    tree.mkdir()
    directory.mkdir()
    with tarfile.open(package) as archive:
        archive.extractall(tree, filter="tar")
        entries = sorted({Path(name).parts[0] for name in archive.getnames() if name != "."})
    stamp = tree / STAMP
    stamp.write_text(stamp_version(stamp.read_text(encoding="utf-8")), encoding="utf-8")
    offered = directory / package.name
    command("tar", "-czf", str(offered), "-C", str(tree), *entries)
    shutil.rmtree(tree)
    digest = hashlib.sha256(offered.read_bytes()).hexdigest()
    (directory / f"{package.name}.sha256").write_text(f"{digest}  {package.name}\n")
    aliases = repo_root() / rel("tools.build", "linux-release-aliases.cjs")
    command("node", str(aliases), "make", str(directory), package.name)


# ==========================================
# ======= 2/ One published release =========
# ==========================================


def user_environment(home):
    """Return the environment of the user the published application belongs to."""
    return {
        "HOME": str(home),
        "USER": home.owner(),
        "LOGNAME": home.owner(),
        "LANG": "C.UTF-8",
        "PATH": "/usr/local/bin:/usr/bin:/bin",
        "XDG_CONFIG_HOME": str(home / ".config"),
        "XDG_DATA_HOME": str(home / ".local/share"),
        "XDG_CACHE_HOME": str(home / ".cache"),
        "XDG_STATE_HOME": str(home / ".local/state"),
        "XDG_RUNTIME_DIR": str(home / "runtime"),
    }


# The installed launcher's own environment, then the published interpreter.
RUN_IN_INSTALLATION = """
set -euo pipefail
root="$1"; shift
source "$root/linux/network-runtime-env.sh" "$root/linux/runtime" "$root/linux"
runtime="$ERGOPTI_RUNTIME_PREFIX/share/lua/5.1"
export LUA_PATH="$root/linux/?.lua;$root/linux/?/init.lua;$root/_shared/?.lua;$root/_shared/?/init.lua;$runtime/?.lua;$runtime/?/init.lua;;"
exec "$ERGOPTI_RUNTIME_PREFIX/bin/luajit" "$@"
"""


def judge(observed):
    """Return every reason one update is refused, none when it is accepted."""
    reasons = []
    if not observed["installed"]:
        reasons.append("the published updater did not install the new package")
    if observed["version"] != NEW_VERSION:
        reasons.append(f"the installation carries version {observed['version']}")
    if not observed["backup"]:
        reasons.append("the previous installation was not kept as a backup")
    if not observed["started"]:
        reasons.append("the published updater did not start the new daemon")
    elif not observed["fast_start"]:
        reasons.append("the new daemon does not load the modules prepared at installation")
    if not observed["personal_file"]:
        reasons.append("the user's personal file is not where the new version reads it")
    return reasons


def config_folder(environment, root):
    """Return the configuration folder one installation names in its own registry."""
    logs = command(
        bash_executable(), "-c", RUN_IN_INSTALLATION, "proof", str(root), "-e",
        'io.write(require("core.fs.engine.app_dirs").linux.relative)', env=environment,
    )  # fmt: skip
    return Path(environment["XDG_CONFIG_HOME"]) / Path(logs).parts[0]


def read_logs(environment):
    """Return everything the daemon logged for this user."""
    logs = Path(environment["XDG_STATE_HOME"]).rglob("*.log")
    return "\n".join(log.read_text(encoding="utf-8", errors="replace") for log in logs)


def update(archive, home):
    """Install one published package, let it update itself, and return what a user is left with.

    Args:
        archive: The published package.
        home: The empty home folder of the current user.
    """
    environment = user_environment(home)
    unpacked = home / "unpacked"
    for folder in (unpacked, home / ".cache", home / "runtime"):
        folder.mkdir(mode=0o700)
    command("tar", "-xzf", str(archive), "-C", str(unpacked))
    command(
        bash_executable(), "install.sh", "--no-deps", "--no-service", cwd=unpacked, env=environment
    )  # fmt: skip
    root = home / ".local/lib/ergopti"
    personal = config_folder(environment, root) / PERSONAL_FILE
    personal.parent.mkdir(parents=True, exist_ok=True)
    personal.write_text(PERSONAL_TEXT, encoding="utf-8")

    result = home / "result"
    probe = Path(__file__).with_suffix(".lua")
    subprocess.run(
        [bash_executable(), "-c", RUN_IN_INSTALLATION, "proof", str(root), str(probe), str(root / "linux"), NEW_TAG, str(result)],
        env=environment, cwd=root / "linux", timeout=UPDATE_SECONDS, check=False,
    )  # fmt: skip
    marker = f"daemon starting (version {NEW_VERSION},"
    deadline = time.monotonic() + (START_SECONDS if result.exists() else 0)
    while marker not in read_logs(environment) and time.monotonic() < deadline:
        time.sleep(0.5)
    # The daemon stops by itself on a machine without a keyboard, a moment later.
    time.sleep(3)
    logs = read_logs(environment)
    version = re.search(r"^version=(.+)$", (root / STAMP).read_text(encoding="utf-8"), re.M)
    kept = config_folder(environment, root) / PERSONAL_FILE
    return {
        "installed": result.exists(),
        "version": version and version.group(1),
        "backup": (home / ".local/lib/ergopti.old" / STAMP).is_file(),
        "started": marker in logs,
        "fast_start": "load from the installed bytecode package" in logs,
        "personal_file": kept.is_file() and kept.read_text(encoding="utf-8") == PERSONAL_TEXT,
    }


# ==========================================
# ======= 3/ The run =======================
# ==========================================


def prepare(package, work):
    """Write the offered package and what the local GitHub needs."""
    make_offered_package(package, work / "offered")
    prepare_github(work, linux_archives(package.name))


def isolated(work, user):
    """Run every update as `user`, inside the namespaces `run` opened as root."""
    command("ip", "link", "set", "lo", "up")
    hosts = work / "hosts"
    hosts.write_text("127.0.0.1 localhost\n" + "".join(f"127.0.0.1 {host}\n" for host in HOSTS))
    certificates = work / "certificates.crt"
    authority = (work / "certificate/authority.pem").read_text(encoding="ascii")
    certificates.write_text(SYSTEM_CERTIFICATES.read_text(encoding="utf-8") + authority)
    for source, target in ((hosts, Path("/etc/hosts")), (certificates, SYSTEM_CERTIFICATES)):
        source.chmod(0o644)
        command("mount", "--bind", str(source), str(target.resolve()))
    serve(work)
    failures = 0
    for entry in json.loads((work / "chosen.json").read_text(encoding="utf-8")):
        print(f"{entry['tag']} ({entry['archive']})", flush=True)
        archive = work / "published" / entry["tag"] / entry["archive"]
        result = subprocess.run(
            ["runuser", "-u", user, "--", sys.executable, "-B", __file__, "one", str(archive), str(work / "homes" / entry["tag"])],
            check=False,
        )  # fmt: skip
        failures += result.returncode != 0
    return 1 if failures else 0


def one(archive, home):
    """Update one published release and print its verdict."""
    home.mkdir(mode=0o700)
    observed = update(archive, home)
    reasons = judge(observed)
    (home / "verdict.json").write_text(json.dumps(observed, indent=2) + "\n", encoding="utf-8")
    for reason in reasons:
        print(f"  FAIL {reason}", flush=True)
    if reasons:
        print("\n".join(read_logs(user_environment(home)).splitlines()[-LOG_LINES:]), flush=True)
    if not reasons:
        print(f"  ok   updated to {NEW_VERSION} and restarted", flush=True)
    return 1 if reasons else 0


def run(package, output):
    """Prove every chosen published release against one built package."""
    work = output.resolve()
    work.mkdir(parents=True)
    (work / "homes").mkdir()
    prepare(package.resolve(), work)
    user = Path(work).owner()
    elevate = [] if os.geteuid() == 0 else ["sudo"]
    return subprocess.run(
        [*elevate, "unshare", "--net", "--mount", "--pid", "--fork", "--mount-proc", "--kill-child",
         sys.executable, "-B", __file__, "isolated", str(work), user],
        check=False,
    ).returncode  # fmt: skip


def main():
    """Read the command line and run one step."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    steps = parser.add_subparsers(dest="step", required=True)
    step = steps.add_parser("run")
    step.add_argument("package", type=Path)
    step.add_argument("output", type=Path)
    # The two steps `run` starts itself, as root then as the user.
    step = steps.add_parser("isolated")
    step.add_argument("work", type=Path)
    step.add_argument("user")
    step = steps.add_parser("one")
    step.add_argument("archive", type=Path)
    step.add_argument("home", type=Path)
    arguments = parser.parse_args()
    if arguments.step == "run":
        return run(arguments.package, arguments.output)
    if arguments.step == "isolated":
        return isolated(arguments.work, arguments.user)
    return one(arguments.archive, arguments.home)


if __name__ == "__main__":
    sys.exit(main())
