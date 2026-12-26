#!/usr/bin/env python3
# tools/diagnostics/updates/local_github.py
"""Offer a release to a published updater as GitHub would, from this machine.

An update proof runs a published updater unmodified, so what it asks must be
answered under GitHub's own names: the release list, the download, the redirect
GitHub answers and the file it leads to, behind a certificate the machine
trusts for the length of the proof. The caller points the names here
(/etc/hosts in a namespace, the hosts file of a disposable Windows runner).
"""

import datetime
import hashlib
import http.server
import json
import os
import ssl
import subprocess
import threading
import urllib.parse
from pathlib import Path

from published_releases import choose_releases, published_releases

# Above any release, so every published updater takes it for an update.
NEW_VERSION = "99.0.0"
NEW_TAG = "v" + NEW_VERSION
# The names an updater reaches: the release list, the download and its redirect.
API_HOST, DOWNLOAD_HOST = "api.github.com", "github.com"
STORAGE_HOST = "release-assets.githubusercontent.com"
HOSTS = (API_HOST, DOWNLOAD_HOST, STORAGE_HOST)
# Windows refuses a certificate whose revocation list it cannot read.
REVOCATION_LIST = "/proof.crl"
# Windows itself holds port 80.
REVOCATION_PORT = 8097


def command(*arguments, **options):
    """Run one tool and return its output; a failure names the tool and its error."""
    result = subprocess.run(
        arguments, capture_output=True, encoding="utf-8", errors="replace", check=False, **options
    )
    if result.returncode != 0:
        raise RuntimeError(f"{arguments[0]} failed ({result.returncode}): {result.stderr.strip()}")
    return result.stdout


def describe_new_release(published, directory):
    """Return the new release as GitHub's API would list it.

    Args:
        published: The API's description of a published release, whose fields it keeps.
        directory: The folder holding the new release's files.
    """
    template = published["assets"][0]
    prefix = template["browser_download_url"].rsplit("/", 2)[0]
    assets = []
    for file in sorted(directory.iterdir()):
        digest = hashlib.sha256(file.read_bytes()).hexdigest()
        assets.append(
            {
                **template,
                "name": file.name,
                "size": file.stat().st_size,
                "digest": f"sha256:{digest}",
                "browser_download_url": f"{prefix}/{NEW_TAG}/{file.name}",
            }
        )
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    return {
        **published,
        "tag_name": NEW_TAG,
        "name": NEW_TAG,
        "draft": False,
        "prerelease": False,
        "created_at": now,
        "published_at": now,
        "assets": assets,
    }


def create_certificate(directory):
    """Create a throwaway authority and the certificate it gives the local server."""
    directory.mkdir()
    names = ",".join("DNS:" + host for host in HOSTS)
    authority, server = directory / "authority", directory / "server"
    command(
        "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2",
        "-subj", "/CN=Update proof (throwaway)", "-addext", "keyUsage=critical,keyCertSign,cRLSign",
        "-keyout", f"{authority}.key", "-out", f"{authority}.pem",
    )  # fmt: skip
    command(
        "openssl", "req", "-newkey", "rsa:2048", "-nodes", "-subj", "/CN=" + DOWNLOAD_HOST,
        "-keyout", f"{server}.key", "-out", f"{server}.csr",
    )  # fmt: skip
    extensions = directory / "extensions"
    extensions.write_text(
        f"subjectAltName={names}\nextendedKeyUsage=serverAuth\n"
        f"crlDistributionPoints=URI:http://{DOWNLOAD_HOST}:{REVOCATION_PORT}{REVOCATION_LIST}\n"
    )
    command(
        "openssl", "x509", "-req", "-days", "2", "-in", f"{server}.csr", "-CA", f"{authority}.pem",
        "-CAkey", f"{authority}.key", "-CAcreateserial", "-extfile", str(extensions),
        "-out", f"{server}.pem",
    )  # fmt: skip
    (directory / "index").write_text("")
    configuration = directory / "authority.cnf"
    configuration.write_text(
        f"[ca]\ndefault_ca=proof\n[proof]\ndatabase={(directory / 'index').as_posix()}\n"
        "default_md=sha256\ndefault_crl_days=2\n"
    )
    command(
        "openssl", "ca", "-gencrl", "-config", str(configuration), "-cert", f"{authority}.pem",
        "-keyfile", f"{authority}.key", "-out", f"{authority}.crl.pem",
    )  # fmt: skip
    command(
        "openssl", "crl", "-in", f"{authority}.crl.pem", "-outform", "DER",
        "-out", f"{authority}.crl",
    )  # fmt: skip


def release_page(releases, query):
    """Return the page of releases a request asks for, as GitHub cuts the list."""
    asked = dict(urllib.parse.parse_qsl(query))
    size, page = int(asked.get("per_page", 30)), int(asked.get("page", 1))
    return releases[(page - 1) * size : page * size]


def make_handler(releases, files):
    """Return the request handler of the local GitHub.

    Args:
        releases: The releases the API lists, newest first.
        files: The folder holding the new release's files.
    """

    class Handler(http.server.BaseHTTPRequestHandler):
        """The release list, a download's redirect, and the file it leads to."""

        def do_GET(self):
            host = self.headers.get("Host", "").split(":")[0]
            address = urllib.parse.urlsplit(self.path)
            route, name = address.path, Path(address.path).name
            if host == API_HOST and route.endswith("/releases"):
                listing = json.dumps(release_page(releases, address.query)).encode("utf-8")
                self.answer(200, listing, "application/json; charset=utf-8")
            elif host == DOWNLOAD_HOST and f"/releases/download/{NEW_TAG}/" in route:
                self.send_response(302)
                self.send_header("Location", f"https://{STORAGE_HOST}/proof/{name}")
                self.send_header("Content-Length", "0")
                self.end_headers()
            elif host == STORAGE_HOST and (files / name).is_file():
                self.answer(200, (files / name).read_bytes(), "application/octet-stream")
            else:
                self.answer(404, b'{"message":"Not Found"}', "application/json; charset=utf-8")

        def answer(self, status, body, kind):
            self.send_response(status)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, template, *arguments):
            print(f"  [github] {self.headers.get('Host')} {template % arguments}", flush=True)

    return Handler


def download(asset, target):
    """Write one published file, as long and as intact as the API describes it."""
    address = f"repos/{os.environ['GITHUB_REPOSITORY']}/releases/assets/{asset['id']}"
    with target.open("wb") as file:
        subprocess.run(
            ["gh", "api", "-H", "Accept: application/octet-stream", address],
            stdout=file,
            check=True,
        )
    if "sha256:" + hashlib.sha256(target.read_bytes()).hexdigest() != asset["digest"]:
        raise RuntimeError(f"{asset['name']} is not the published file")


def prepare_github(work, archives):
    """Download the published packages to start from and write what `serve` answers with.

    Args:
        work: The proof's folder, whose `offered` folder holds the new release's files.
        archives: The names a release publishes the package under, the current one first.
    """
    releases = published_releases()
    chosen = choose_releases(releases, archives)
    create_certificate(work / "certificate")
    for entry in chosen:
        folder = work / "published" / entry["tag"]
        folder.mkdir(parents=True)
        release = next(item for item in releases if item["tag_name"] == entry["tag"])
        asset = next(item for item in release["assets"] if item["name"] == entry["archive"])
        download(asset, folder / entry["archive"])
    listed = [release for release in releases if not release["draft"]]
    offered = describe_new_release(listed[0], work / "offered")
    (work / "releases.json").write_text(json.dumps([offered, *listed]), encoding="utf-8")
    (work / "chosen.json").write_text(json.dumps(chosen), encoding="utf-8")


def make_list_handler(revocation_list):
    """Return the plain handler that serves the authority's revocation list."""

    class Handler(http.server.BaseHTTPRequestHandler):
        """One file, whatever the request."""

        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Type", "application/pkix-crl")
            self.send_header("Content-Length", str(len(revocation_list)))
            self.end_headers()
            self.wfile.write(revocation_list)

        def log_message(self, template, *arguments):
            print(f"  [revocation list] {template % arguments}", flush=True)

    return Handler


def serve(work):
    """Answer as GitHub on this machine's own ports until the process ends."""
    releases = json.loads((work / "releases.json").read_text(encoding="utf-8"))
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", 443), make_handler(releases, work / "offered")
    )
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(work / "certificate/server.pem", work / "certificate/server.key")
    server.socket = context.wrap_socket(server.socket, server_side=True)
    lists = http.server.ThreadingHTTPServer(
        ("127.0.0.1", REVOCATION_PORT),
        make_list_handler((work / "certificate/authority.crl").read_bytes()),
    )
    for listener in (server, lists):
        threading.Thread(target=listener.serve_forever, daemon=True).start()
