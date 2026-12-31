# tools/build/remap-runtime/artifact/tests/remap_runtime_publish_normalisation_mutation_test.py
"""Owned runtime packager: nothing around it can leak into what it publishes."""

import importlib.util
import io
from pathlib import Path
import sys
import tarfile
import unittest
from unittest.mock import patch

from remap_runtime_publish_mutation_test import APP, SLUG, SUBJECT, Base, make_tree

SCRIPT = Path(__file__).parents[1] / "remap_runtime_publish.py"
PLAIN_MEMBER = tarfile.TarInfo


class BuilderMember(PLAIN_MEMBER):
    """A member an archive library would have filled from the building account."""

    def __init__(self, name=""):
        super().__init__(name)
        self.uid = self.gid = 501
        self.uname = "builder"
        self.gname = "staff"
        self.mtime = 1_700_000_000


class Identity(Base):
    def test_no_builder_identity_is_published_whatever_the_member_starts_with(self):
        tree = make_tree(self.base)
        with patch.object(SUBJECT.tarfile, "TarInfo", BuilderMember):
            data = SUBJECT.archive_bytes(tree)
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
            members = archive.getmembers()
        self.assertTrue(members)
        for member in members:
            with self.subTest(member=member.name):
                self.assertEqual(
                    (member.uid, member.gid, member.uname, member.gname, member.mtime),
                    (0, 0, "", "", 0),
                )


class Declarations(Base):
    def test_the_repository_projection_wins_over_a_namesake_beside_the_caller(self):
        decoy = self.base / "decoy"
        decoy.mkdir()
        (decoy / "repo_paths.py").write_text(
            'PRODUCTS = {"app.slug": "decoy", "app.file_stem": "Decoy"}\n', encoding="utf-8"
        )
        spec = importlib.util.spec_from_file_location("remap_runtime_publish_decoy", SCRIPT)
        module = importlib.util.module_from_spec(spec)
        with patch.dict(sys.modules), patch.object(sys, "path", [str(decoy), *sys.path]):
            sys.modules.pop("repo_paths", None)
            spec.loader.exec_module(module)
        self.assertEqual(
            (module.RUNTIME_VERSION, module.FILE_PREFIX),
            (SUBJECT.RUNTIME_VERSION, APP + "-Remap-Runtime-"),
        )
        self.assertIn("-" + SLUG + ".", module.RUNTIME_VERSION)


if __name__ == "__main__":
    unittest.main()
