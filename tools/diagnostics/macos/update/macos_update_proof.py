#!/usr/bin/env python3
# tools/diagnostics/macos/update/macos_update_proof.py
"""Update a published macOS application to the one this checkout builds, for real.

An installed copy updates through the launcher and the Sparkle it already has,
which nothing in a new build can change: only running the published application
shows that it accepts the new one. Each run takes one published release, lets
its own launcher check, download, install and relaunch through its own update
windows, and then judges what a user is left with.

The published application carries the public update key and feed address of the
real releases. The matching private key never reaches a test, so `run` puts a
throwaway key and a local feed in the application's Info.plist and signs that
one bundle again. The new application is built with the same throwaway key and
certificate. All code of the published launcher and of its Sparkle stays as
published. That the real releases share one key and one certificate is a
separate check (macos-update-identity.cjs).

Verdict, for each published release:

1. its launcher installed the new build after its own one or two confirmations;
2. one application remains, under the current name, with an intact signature;
3. the launcher and its engine of the new build run from there;
4. a preference of the former application is still there;
5. an older `.previous` copy left beside the application went to the Trash;
6. the new application kept the Accessibility permission or asks for it: a
   hosted Mac grants none, and a silent application would look broken.

Usage:
    macos_update_proof.py releases [--except <tag>]
    macos_update_proof.py build <new directory>
    macos_update_proof.py run <published.zip> <new-app> <identity-dir> <sign_update> <output>
"""

import argparse
import base64
import hashlib
import http.server
import json
import os
import plistlib
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "launch"))
import macos_engine

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "updates"))
from published_releases import choose_releases, published_releases
from repo_paths import rel, repo_root

IDENTIFIERS = json.loads(
    (repo_root() / rel("ergoptia.shared", "core/text/data/identifiers.json")).read_text(
        encoding="utf-8"
    )
)
CURRENT_BUNDLE = IDENTIFIERS["app"]["bundle"]
FORMER = IDENTIFIERS["macos_former"]
FORMER_BUNDLE = FORMER["bundle"]
APPLICATIONS = Path("/Applications")
CURRENT_APP = APPLICATIONS / CURRENT_BUNDLE
PREVIOUS_SUFFIX = ".previous"

# The two names a release publishes its application under, the current one first.
ARCHIVES = (CURRENT_BUNDLE + ".zip", FORMER_BUNDLE + ".zip")
# The menu's update command, under the URL scheme the published bundle declares.
UPDATE_COMMAND = "{scheme}://updater/check"
# A version before 1.2.1-dev.7 asks to install, then to restart; later ones ask once.
CONFIRMATIONS = (1, 2)
# Above any release, so every published application takes it for an update.
NEW_VERSION = "99.0.0"
NEW_BUILD = "999999"
PREFERENCE_KEY = "ergopti.update_proof"
CERTIFICATE_NAME = IDENTIFIERS["app"]["name"] + " update proof (throwaway)"

# Two downloads and starts on a loaded runner; the start waits on the engine.
UPDATE_SECONDS = 300
# The launcher waits previous_copy_retire_delay_ms (60 s) before it looks, then
# reads the whole copy's signature.
RETIREMENT_SECONDS = 150
POLL_SECONDS = 1

# What the new application writes in its log about the Accessibility permission.
PERMISSION_GRANTED = "The accessibility permission reads granted."
# The setup assistant holds the permission page; a configured user gets the steps.
PERMISSION_ASKED = (
    "Onboarding wizard opened.",
    "Waiting for the Accessibility permission",
)
PERMISSION_SECONDS = 60


# ==========================================
# ======= 1/ Throwaway identity ============
# ==========================================


def command(*arguments, environment=None):
    """Run one tool and return its output; a failure names the tool and its error."""
    result = subprocess.run(arguments, capture_output=True, text=True, env=environment, check=False)
    if result.returncode != 0:
        raise RuntimeError(f"{arguments[0]} failed ({result.returncode}): {result.stderr.strip()}")
    return result.stdout


def create_identity(directory):
    """Create the update key and the certificate both applications are signed with.

    Args:
        directory: A new private folder.
    """
    directory.mkdir(mode=0o700, parents=True)
    keys = json.loads(
        command(
            "node",
            "-e",
            "const k=require('node:crypto').generateKeyPairSync('ed25519')"
            ".privateKey.export({format:'jwk'});"
            "const s=(v)=>Buffer.from(v,'base64url').toString('base64');"
            "console.log(JSON.stringify({seed:s(k.d),public:s(k.x)}))",
        )
    )
    (directory / "sparkle-private-key").write_text(keys["seed"], encoding="ascii")
    (directory / "sparkle-public-key").write_text(keys["public"], encoding="ascii")
    password = secrets.token_hex(16)
    (directory / "certificate-password").write_text(password, encoding="ascii")
    configuration = directory / "certificate.cnf"
    configuration.write_text(
        "[ req ]\ndistinguished_name = subject\nprompt = no\nx509_extensions = signing\n"
        f"[ subject ]\nCN = {CERTIFICATE_NAME}\n"
        "[ signing ]\nbasicConstraints = critical, CA:false\n"
        "keyUsage = critical, digitalSignature\nextendedKeyUsage = critical, codeSigning\n",
        encoding="ascii",
    )
    key, certificate = directory / "certificate.key", directory / "certificate.pem"
    environment = {**os.environ, "PROOF_PASSWORD": password}
    command(
        "openssl", "req", "-x509", "-newkey", "rsa:3072", "-sha256", "-days", "2",
        "-config", str(configuration), "-keyout", str(key), "-passout", "env:PROOF_PASSWORD",
        "-out", str(certificate), environment=environment,
    )  # fmt: skip
    # `security import` reads only this older form of the file. The options are
    # the ones macOS's own LibreSSL and every OpenSSL share.
    older_form = ["-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES", "-macalg", "sha1"]
    package = directory / "certificate.p12"
    command(
        "openssl", "pkcs12", "-export", *older_form, "-name", CERTIFICATE_NAME,
        "-inkey", str(key), "-passin", "env:PROOF_PASSWORD", "-in", str(certificate),
        "-passout", "env:PROOF_PASSWORD", "-out", str(package), environment=environment,
    )  # fmt: skip
    (directory / "certificate-base64").write_text(
        base64.b64encode(package.read_bytes()).decode("ascii"), encoding="ascii"
    )


def build_environment(identity, commit, inherited):
    """Return the environment of the application the published ones update to.

    Args:
        identity: The throwaway identity's folder.
        commit: The commit the application is built from.
        inherited: The environment to complete.
    """
    owner, name = inherited["GITHUB_REPOSITORY"].split("/")
    return {
        **inherited,
        "ERGOPTI_BUILD_COMMIT": commit,
        "ERGOPTI_VERSION": NEW_VERSION,
        "ERGOPTI_BUILD": NEW_BUILD,
        "ERGOPTI_CHANNEL": "main",
        "ERGOPTI_RELEASE": "false",
        "GH_OWNER": owner,
        "GH_REPO": name,
        "SPARKLE_PUBLIC_KEY": (identity / "sparkle-public-key").read_text(encoding="ascii"),
        "MACOS_SIGNING_CERTIFICATE_BASE64": (identity / "certificate-base64").read_text(
            encoding="ascii"
        ),
        "MACOS_SIGNING_CERTIFICATE_PASSWORD": (identity / "certificate-password").read_text(
            encoding="ascii"
        ),
    }


def build_new_application(directory):
    """Build this checkout's application with a throwaway identity, beside that identity.

    Args:
        directory: The new folder the update jobs receive.
    """
    root = repo_root()
    identity = directory / "identity"
    create_identity(identity)
    commit = command("git", "-C", str(root), "rev-parse", "HEAD").strip()
    subprocess.run(
        ["/bin/bash", str(root / rel("tools.build", "macos/build_macos_app.sh"))],
        cwd=root,
        env=build_environment(identity, commit, os.environ),
        check=True,
    )
    built = root / "build/macos" / CURRENT_BUNDLE
    command("ditto", "-c", "-k", "--keepParent", str(built), str(directory / ARCHIVES[0]))


class SigningKeychain:
    """The throwaway certificate, in a keychain that exists only while this is open."""

    def __init__(self, identity):
        self.identity = identity
        self.folder = Path(tempfile.mkdtemp(prefix="ergopti-update-proof-"))
        self.path = self.folder / "signing.keychain-db"

    def __enter__(self):
        password = secrets.token_hex(16)
        path = str(self.path)
        command("security", "create-keychain", "-p", password, path)
        command("security", "set-keychain-settings", "-lut", "3600", path)
        command("security", "unlock-keychain", "-p", password, path)
        self.searched = re.findall(
            r'"([^"]+)"', command("security", "list-keychains", "-d", "user")
        )
        command("security", "list-keychains", "-d", "user", "-s", path, *self.searched)
        command(
            "security", "import", str(self.identity / "certificate.p12"), "-k", path,
            "-f", "pkcs12", "-P", (self.identity / "certificate-password").read_text(),
            "-T", "/usr/bin/codesign",
        )  # fmt: skip
        command(
            "security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s",
            "-k", password, path,
        )  # fmt: skip
        found = command("security", "find-identity", "-p", "codesigning", path)
        self.certificate = re.search(r"\b[0-9A-F]{40}\b", found).group(0)
        return self

    def __exit__(self, *_):
        command("security", "list-keychains", "-d", "user", "-s", *self.searched)
        command("security", "delete-keychain", str(self.path))
        shutil.rmtree(self.folder)

    def seal(self, app):
        """Sign one application's outer bundle again; the code inside keeps its signature."""
        command(
            "codesign", "--force", "--sign", self.certificate, "--keychain", str(self.path),
            "--timestamp=none", "--preserve-metadata=identifier,entitlements", str(app),
        )  # fmt: skip


# ==========================================
# ======= 2/ Published app and feed ========
# ==========================================


def read_info(app):
    """Read an application's Info.plist."""
    with (app / "Contents/Info.plist").open("rb") as handle:
        return plistlib.load(handle)


def point_to_local_feed(info, public_key, feed):
    """Return an Info.plist that differs only by the key, the feed and local access.

    Args:
        info: The published Info.plist.
        public_key: The throwaway Sparkle public key.
        feed: The local feed address.
    """
    # App Transport Security refuses plain HTTP, even to this machine, without it.
    return {
        **info,
        "SUPublicEDKey": public_key,
        "SUFeedURL": feed,
        "NSAppTransportSecurity": {"NSAllowsLocalNetworking": True},
    }


def local_feed(feed, address):
    """Point a generated feed's download at the local server.

    Args:
        feed: The feed the release build writes.
        address: The local server's address.
    """
    rewritten, count = re.subn(r'url="https://[^"]+/([^/"]+)"', rf'url="{address}/\1"', feed)
    if count != 1:
        raise RuntimeError(f"The feed names {count} downloads instead of one.")
    return rewritten


def build_feed(new_app, identity, sign_update, folder):
    """Archive, sign and describe the new application with the release's own tools.

    Args:
        new_app: The application this checkout built.
        identity: The throwaway identity's folder.
        sign_update: Sparkle's signing tool.
        folder: The new folder the server publishes.

    Returns:
        The feed's text, with its public download address.
    """
    tool = str(repo_root() / rel("tools.build", "macos/release/macos-release-aliases.cjs"))
    command("node", tool, "archive", str(new_app), str(folder))
    command(
        "node", tool, "sign", str(folder), str(sign_update), str(identity / "sparkle-private-key")
    )
    info = read_info(new_app)
    feed = folder / "appcast.xml"
    owner, name = os.environ["GITHUB_REPOSITORY"].split("/")
    command(
        "node", tool, "appcast",
        environment={
            **os.environ,
            "ERGOPTI_VERSION": info["CFBundleShortVersionString"],
            "ERGOPTI_BUILD": info["CFBundleVersion"],
            "ERGOPTI_CHANNEL": "main",
            "ARCHIVE_DIR": str(folder),
            "GH_OWNER": owner,
            "GH_REPO": name,
            "OUTPUT_PATH": str(feed),
        },
    )  # fmt: skip
    return feed.read_text(encoding="utf-8")


def serve(folder):
    """Publish a folder to this machine only.

    Returns:
        The server and the list of paths it was asked for.
    """
    asked = []

    class Handler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *arguments):
            super().__init__(*arguments, directory=str(folder))

        def log_message(self, *_):
            asked.append(self.path)

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, asked


# ==========================================
# ======= 3/ Observation and verdict =======
# ==========================================


def running(executable):
    """Return the ids of the processes that run exactly this executable."""
    result = subprocess.run(
        ["ps", "-axo", "pid=,comm="], capture_output=True, text=True, check=False
    )
    rows = (line.strip().split(None, 1) for line in result.stdout.splitlines())
    return [int(row[0]) for row in rows if len(row) == 2 and row[1] == str(executable)]


def certificate_of(app, folder):
    """Return the SHA-1 of the certificate that signs an application."""
    prefix = folder / "leaf"
    command("codesign", "-d", f"--extract-certificates={prefix}", str(app))
    return hashlib.sha1(Path(f"{prefix}0").read_bytes()).hexdigest().upper()


def judge(facts):
    """Say what a user would be left with that they should not be.

    Args:
        facts: What the run observed.

    Returns:
        One line per failure, empty when the update succeeded.
    """
    failures = []
    if len(facts["pressed"]) not in CONFIRMATIONS:
        failures.append(f"the published launcher asked {len(facts['pressed'])} times")
    if facts["installed_build"] != facts["expected_build"]:
        failures.append(
            f"the installed build is {facts['installed_build']}, not {facts['expected_build']}"
        )
    if facts["applications"] != [CURRENT_BUNDLE]:
        failures.append(f"these copies remain in {APPLICATIONS}: {facts['applications']}")
    if facts["signature"] != "intact":
        failures.append(f"the installed signature is not intact: {facts['signature']}")
    if facts["certificate"] != facts["expected_certificate"]:
        failures.append("the installed application is signed by another certificate")
    if not facts["launcher_runs"]:
        failures.append("the new launcher does not run")
    if not facts["engine_runs"]:
        failures.append("the new engine does not run")
    if facts["preference"] != facts["expected_preference"]:
        failures.append("a preference of the former application was lost")
    if facts["permission"] == "silent":
        failures.append("the new application neither has the Accessibility permission nor asks")
    if not facts["previous_retired"]:
        failures.append("the older copy left beside the application did not go to the Trash")
    return failures


def wait_for(condition, seconds):
    """Wait until a condition holds; return whether it did."""
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if condition():
            return True
        time.sleep(POLL_SECONDS)
    return bool(condition())


def launcher_logs():
    """Return every launcher log of the published and of the new application."""
    return sorted((Path.home() / "Library/Logs").glob("Ergopt*/launcher*.log"))


def log_text():
    """Return the text of every launcher log."""
    return "\n".join(path.read_text(encoding="utf-8", errors="replace") for path in launcher_logs())


def permission_state(log):
    """Say what the new application did about the Accessibility permission.

    Args:
        log: Its driver log.

    Returns:
        "granted", "asked", or "silent".
    """
    if PERMISSION_GRANTED in log:
        return "granted"
    return "asked" if any(line in log for line in PERMISSION_ASKED) else "silent"


def lines_since(log, started):
    """Keep the driver log lines written at or after a time.

    Args:
        log: The driver log; each line starts with its local date and time.
        started: The time, spelled `YYYY-MM-DD HH:MM:SS`.
    """
    return "\n".join(line for line in log.splitlines() if line[: len(started)] >= started)


def new_driver_log(engine):
    """Return what the new application's running engine wrote in the driver log.

    A published application of the current name writes in the same file, so only
    the lines since this engine started are its own.
    """
    processes = running(engine)
    if not processes:
        return ""
    began = command(
        "ps", "-o", "lstart=", "-p", str(processes[0]), environment={**os.environ, "LC_ALL": "C"}
    )
    started = time.strftime("%Y-%m-%d %H:%M:%S", time.strptime(began.strip()))
    name = IDENTIFIERS["app"]["name"]
    logs = sorted((Path.home() / "Library/Logs" / name).glob(f"{name}_[0-9]*.log"))
    text = "\n".join(path.read_text(encoding="utf-8", errors="replace") for path in logs)
    return lines_since(text, started)


def build_button_library(folder):
    """Compile the library that presses the update windows' default button."""
    library = folder / "buttons.dylib"
    source = Path(__file__).with_name("macos_update_proof_buttons.m")
    command(
        "xcrun", "clang", "-dynamiclib", "-fobjc-arc", "-arch", "arm64", "-arch", "x86_64",
        "-framework", "AppKit", "-Wall", "-Werror", "-o", str(library), str(source),
    )  # fmt: skip
    return library


def install_published(archive, public_key, address, keychain):
    """Install a published application, pointed at the local feed.

    Returns:
        The installed application.
    """
    present = [name for name in (CURRENT_BUNDLE, FORMER_BUNDLE) if (APPLICATIONS / name).exists()]
    if present:
        raise RuntimeError(f"The proof needs a fresh machine: {present} already installed.")
    with tempfile.TemporaryDirectory() as unpacked:
        command("ditto", "-x", "-k", str(archive), unpacked)
        bundles = list(Path(unpacked).glob("*.app"))
        if len(bundles) != 1:
            raise RuntimeError(f"{archive} holds {len(bundles)} applications.")
        app = APPLICATIONS / bundles[0].name
        command("ditto", str(bundles[0]), str(app))
    info = point_to_local_feed(read_info(app), public_key, address + "/appcast.xml")
    with (app / "Contents/Info.plist").open("wb") as handle:
        plistlib.dump(info, handle)
    keychain.seal(app)
    return app


def update(archive, new_app, identity, sign_update, output):
    """Update one published application and judge the result.

    Args:
        archive: The published archive.
        new_app: The application this checkout built.
        identity: The throwaway identity's folder.
        sign_update: Sparkle's signing tool.
        output: The new folder for the evidence.

    Returns:
        The report.
    """
    output.mkdir(parents=True)
    work = Path(tempfile.mkdtemp(prefix="ergopti-update-proof-run-"))
    feed = build_feed(new_app, identity, sign_update, work / "feed")
    server, asked = serve(work / "feed")
    address = f"http://127.0.0.1:{server.server_port}"
    (work / "feed/appcast.xml").write_text(local_feed(feed, address), encoding="utf-8")
    public_key = (identity / "sparkle-public-key").read_text(encoding="ascii")
    with SigningKeychain(identity) as keychain:
        app = install_published(archive, public_key, address, keychain)
        certificate = keychain.certificate
    published = read_info(app)
    previous = app.with_name(app.name + PREVIOUS_SUFFIX)
    command("ditto", str(app), str(previous))
    preference = secrets.token_hex(8)
    former_engine = published["CFBundleIdentifier"] + ".hammerspoon"
    command("defaults", "write", former_engine, PREFERENCE_KEY, "-string", preference)

    scheme = published["CFBundleURLTypes"][0]["CFBundleURLSchemes"][0]
    launcher = app / "Contents/MacOS" / published["CFBundleExecutable"]
    expected = read_info(new_app)
    new_launcher = CURRENT_APP / "Contents/MacOS" / expected["CFBundleExecutable"]
    new_engine = macos_engine.engine_executable(CURRENT_APP)
    environment = {
        **os.environ,
        "DYLD_INSERT_LIBRARIES": str(build_button_library(work)),
        "ERGOPTI_UPDATE_PROOF_DIRECTORY": str(output),
        "ERGOPTI_UPDATE_PROOF_COMMAND": UPDATE_COMMAND.format(scheme=scheme),
    }

    def updated():
        return (
            CURRENT_APP.exists()
            and read_info(CURRENT_APP)["CFBundleVersion"] == expected["CFBundleVersion"]
            and bool(running(new_launcher))
            and bool(running(new_engine))
        )

    with (output / "published-launcher.log").open("wb") as console:
        started = subprocess.Popen(
            [str(launcher)], env=environment, stdout=console, stderr=subprocess.STDOUT
        )
        wait_for(updated, UPDATE_SECONDS)
        retired = f"moved {previous} to the Trash"
        wait_for(lambda: retired in log_text(), RETIREMENT_SECONDS if updated() else 0)
    wait_for(
        lambda: permission_state(new_driver_log(new_engine)) != "silent",
        PERMISSION_SECONDS if updated() else 0,
    )
    buttons = output / "buttons.log"
    lines = buttons.read_text(encoding="utf-8").splitlines() if buttons.exists() else []
    checked = subprocess.run(
        ["codesign", "--verify", "--deep", "--strict", str(CURRENT_APP)],
        capture_output=True,
        check=False,
        text=True,
    )
    present = CURRENT_APP.exists()
    kept = subprocess.run(
        ["defaults", "read", expected["CFBundleIdentifier"] + ".hammerspoon", PREFERENCE_KEY],
        capture_output=True,
        check=False,
        text=True,
    )
    facts = {
        "from": published["CFBundleShortVersionString"],
        "installed_as": app.name,
        "asked_paths": asked,
        "pressed": [line for line in lines if line.startswith("pressed\t")],
        "published_launcher_exit": started.poll(),
        "expected_build": expected["CFBundleVersion"],
        "installed_build": read_info(CURRENT_APP)["CFBundleVersion"] if present else None,
        "applications": sorted(
            path.name
            for path in APPLICATIONS.iterdir()
            if path.name.startswith((CURRENT_BUNDLE, FORMER_BUNDLE))
        ),
        "signature": "intact" if checked.returncode == 0 else checked.stderr.strip(),
        "expected_certificate": certificate,
        "certificate": certificate_of(CURRENT_APP, work) if present else None,
        "launcher_runs": bool(running(new_launcher)),
        "engine_runs": bool(running(new_engine)),
        "expected_preference": preference,
        "preference": kept.stdout.strip(),
        "permission": permission_state(new_driver_log(new_engine)),
        "engine": macos_engine.BUNDLE_RELATIVE,
        "previous_retired": retired in log_text() and not previous.exists(),
    }
    server.shutdown()
    for path in launcher_logs():
        shutil.copy(path, output / f"{path.parent.name}-{path.name}")
    report = {"facts": facts, "failures": judge(facts)}
    (output / "report.json").write_text(json.dumps(report, indent="\t") + "\n", encoding="utf-8")
    return report


def main(argv=None):
    """Run one operation."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    operations = parser.add_subparsers(dest="operation", required=True)
    releases = operations.add_parser("releases")
    releases.add_argument("--except", dest="excluded")
    operations.add_parser("build").add_argument("directory", type=Path)
    proof = operations.add_parser("run")
    for name in ("archive", "new_app", "identity", "sign_update", "output"):
        proof.add_argument(name, type=Path)
    arguments = parser.parse_args(argv)
    if arguments.operation == "releases":
        print(json.dumps(choose_releases(published_releases(), ARCHIVES, arguments.excluded)))
        return 0
    if arguments.operation == "build":
        build_new_application(arguments.directory.resolve())
        return 0
    report = update(
        arguments.archive.resolve(),
        arguments.new_app.resolve(),
        arguments.identity.resolve(),
        arguments.sign_update.resolve(),
        arguments.output.resolve(),
    )
    print(json.dumps(report, indent=2))
    for failure in report["failures"]:
        print(f"::error title=Update from {report['facts']['from']}::{failure}")
    return 1 if report["failures"] else 0


if __name__ == "__main__":
    sys.exit(main())
