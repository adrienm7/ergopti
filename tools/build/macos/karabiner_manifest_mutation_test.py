"""Each refusal of the Karabiner package identity, on literal manifests."""

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import HERE

SPEC = importlib.util.spec_from_file_location("karabiner", HERE / "macos/karabiner_manifest.py")
KARABINER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(KARABINER)

VALID = {
    "version": "15.3.0",
    "file_name": "Karabiner-Elements-15.3.0.dmg",
    "sha256": "0f" * 32,
    "source_url": "https://example.org/v/Karabiner-Elements-15.3.0.dmg",
    "bytes": 1,
}
FIELDS = "Invalid Karabiner package manifest fields"
URL = "Invalid Karabiner package URL"


class Manifest(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.path = Path(owner.name) / "manifest.json"

    def read(self, data):
        self.path.write_text(json.dumps(data))
        return KARABINER.read_manifest(self.path)

    def refused(self, reason, **changes):
        self.refused_document(reason, {**VALID, **changes})

    def refused_document(self, reason, data):
        with self.assertRaises(ValueError) as caught:
            self.read(data)
        self.assertEqual(str(caught.exception), reason)

    def test_valid_manifests(self):
        self.assertEqual(self.read(VALID), VALID)
        for version in ("1.2.3-beta.1", "1.2.3+b"):
            self.assertEqual(self.read({**VALID, "version": version})["version"], version)

    def test_shape_and_fields(self):
        self.refused_document(FIELDS, list(VALID))
        self.refused_document(FIELDS, {**VALID, "extra": "x"})
        self.refused_document(FIELDS, {k: v for k, v in VALID.items() if k != "sha256"})
        for size in (0, -1, True, "1", 1.5):
            with self.subTest(size=size):
                self.refused(FIELDS, bytes=size)
        for key in ("version", "file_name", "sha256", "source_url"):
            for value in (1, "", VALID[key] + " ", None):
                with self.subTest(key=key, value=value):
                    self.refused(FIELDS, **{key: value})

    def test_value_formats(self):
        for version in ("1.2", "v1.2.3", "1.2.3-"):
            self.refused("Invalid Karabiner package version", version=version)
        for name in ("a.zip", ".a.dmg", "a/b.dmg"):
            self.refused("Invalid Karabiner package filename", file_name=name)
        for digest in ("0f" * 31, "0F" * 32):
            self.refused("Invalid Karabiner package checksum", sha256=digest)

    def test_url(self):
        name = VALID["file_name"]
        for url in (
            f"http://example.org/{name}",
            f"https:///{name}",
            f"https://user@example.org/{name}",
            f"https://:secret@example.org/{name}",
            f"https://example.org/{name}#part",
            "https://example.org/other.dmg",
            f"https://example.org/{name}/other.dmg",
        ):
            with self.subTest(url=url):
                self.refused(URL, source_url=url)


if __name__ == "__main__":
    unittest.main()
