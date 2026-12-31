#!/usr/bin/env python3
# tools/diagnostics/updates/linux_update_proof_test.py
"""Check the decisions of linux_update_proof.py on any host, without an update."""

import hashlib
import http.client
import http.server
import json
import tarfile
import tempfile
import threading
import unittest
from pathlib import Path

import linux_update_proof as proof
import local_github as github
from repo_paths import PRODUCTS

PACKAGE = PRODUCTS["app.tarball_stem"] + "-linux.tar.gz"
GOOD = {
    "installed": True,
    "version": proof.NEW_VERSION,
    "backup": True,
    "started": True,
    "fast_start": True,
    "personal_file": True,
}
PUBLISHED = {
    "tag_name": "v1.2.0",
    "prerelease": False,
    "draft": False,
    "body": "notes",
    "assets": [
        {
            "name": PACKAGE,
            "state": "uploaded",
            "browser_download_url": f"https://github.com/o/r/releases/download/v1.2.0/{PACKAGE}",
        }
    ],
}


class OfferedRelease(unittest.TestCase):
    """What the local GitHub offers to the published updaters."""

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        stamp = self.folder / "stamp"
        stamp.write_text("version=1.2.1\ncommit=abc\n")
        self.package = self.folder / PACKAGE
        with tarfile.open(self.package, "w:gz") as archive:
            archive.add(stamp, proof.STAMP)
        self.offered = self.folder / "offered"
        proof.make_offered_package(self.package, self.offered)

    def test_the_package_differs_by_its_version_only(self):
        with tarfile.open(self.offered / PACKAGE) as archive:
            stamp = archive.extractfile(proof.STAMP).read().decode()
        self.assertEqual(stamp, f"commit=abc\nversion={proof.NEW_VERSION}\n")

    def test_the_package_is_offered_under_its_two_names_with_their_checksums(self):
        for name in proof.linux_archives(PACKAGE):
            digest = hashlib.sha256((self.offered / name).read_bytes()).hexdigest()
            record = (self.offered / f"{name}.sha256").read_text()
            self.assertEqual(record, f"{digest}  {name}\n")
        self.assertEqual(len(set(proof.linux_archives(PACKAGE))), 2)

    def test_the_release_lists_every_file_as_github_does(self):
        release = github.describe_new_release(PUBLISHED, self.offered)
        self.assertEqual(release["tag_name"], proof.NEW_TAG)
        self.assertEqual(release["body"], "notes")
        self.assertEqual(len(release["assets"]), 4)
        asset = next(item for item in release["assets"] if item["name"] == PACKAGE)
        self.assertTrue(asset["browser_download_url"].endswith(f"/{proof.NEW_TAG}/{PACKAGE}"))
        self.assertEqual(asset["state"], "uploaded")
        digest = hashlib.sha256((self.offered / PACKAGE).read_bytes()).hexdigest()
        self.assertEqual(asset["digest"], f"sha256:{digest}")

    def test_a_download_goes_through_the_redirect_github_answers(self):
        handler = github.make_handler([PUBLISHED], self.offered)
        handler.log_message = lambda *_: None
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        threading.Thread(target=server.serve_forever, daemon=True).start()

        def ask(host, path):
            client = http.client.HTTPConnection("127.0.0.1", server.server_port)
            client.request("GET", path, headers={"Host": host})
            answer = client.getresponse()
            body = answer.read()
            client.close()
            return answer.status, answer.getheader("Location"), body

        status, _, body = ask(github.API_HOST, "/repos/o/r/releases?per_page=20&page=1")
        self.assertEqual((status, json.loads(body)), (200, [PUBLISHED]))
        route = f"/o/r/releases/download/{proof.NEW_TAG}/{PACKAGE}"
        status, location, _ = ask(github.DOWNLOAD_HOST, route)
        self.assertEqual(
            (status, location), (302, f"https://{github.STORAGE_HOST}/proof/{PACKAGE}")
        )
        status, _, body = ask(github.STORAGE_HOST, f"/proof/{PACKAGE}")
        self.assertEqual((status, body), (200, (self.offered / PACKAGE).read_bytes()))
        self.assertEqual(ask(github.STORAGE_HOST, "/proof/unknown")[0], 404)


class ReleasePages(unittest.TestCase):
    """The published updaters refuse a page longer than they asked for."""

    def test_the_list_is_cut_as_asked(self):
        releases = list(range(45))
        self.assertEqual(github.release_page(releases, "per_page=20&page=1"), releases[:20])
        self.assertEqual(github.release_page(releases, "per_page=20&page=3"), releases[40:])
        self.assertEqual(github.release_page(releases, ""), releases[:30])


class Verdict(unittest.TestCase):
    """Each thing a user would miss turns the verdict red."""

    def test_a_complete_update_is_accepted(self):
        self.assertEqual(proof.judge(GOOD), [])

    def test_each_missing_part_is_named(self):
        for name in GOOD:
            with self.subTest(name):
                broken = "1.2.0" if name == "version" else False
                self.assertEqual(len(proof.judge({**GOOD, name: broken})), 1)


if __name__ == "__main__":
    unittest.main()
