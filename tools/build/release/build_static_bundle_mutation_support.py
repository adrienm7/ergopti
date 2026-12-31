"""A throwaway repository holding a bundle manifest, for the Windows bundle tests."""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tests"))
from mutation_support import BUILD, ROOT, TempCase, load

TOOL = ROOT / BUILD / "release/build_static_bundle.py"
BUNDLE = load(TOOL, "build_static_bundle_under_test")


def entry(source, dest=None, **extra):
    """One include or required entry, shipped at its own path by default."""
    return {"source": source, "dest": dest or source, **extra}


def manifest(**changes):
    """A small valid manifest; ``changes`` replaces whole keys."""
    base = {
        "schema_version": 1,
        "include": [entry("app")],
        "exclude": [],
        "not_shipped": [],
        "required": [],
    }
    base.update(changes)
    return base


class RepoCase(TempCase):
    """A case whose temporary folder is a repository the builder reads."""

    def file(self, relative, content=b"x"):
        path = self.tmp / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        return path

    def declare(self, data):
        return self.file(BUNDLE.MANIFEST_REL, json.dumps(data).encode("utf-8"))

    def loaded(self, data):
        return BUNDLE.load_manifest(self.declare(data))

    def resolved(self, data, **options):
        return BUNDLE.resolve(self.tmp, self.loaded(data), **options)

    def refusal(self, data, *words, **options):
        """Resolving must stop the build, naming every one of ``words``."""
        with self.assertRaises(BUNDLE.BundleError) as raised:
            self.resolved(data, **options)
        for word in words:
            self.assertIn(word, str(raised.exception))

    def arcnames(self, selection):
        return [arcname for _, arcname in selection.files]


def run_main(*arguments):
    """Runs the command line as CI does, returning (status, stdout, stderr)."""
    import contextlib
    import io
    from unittest import mock

    out, err = io.StringIO(), io.StringIO()
    with (
        mock.patch.object(sys, "argv", ["build_static_bundle.py", *map(str, arguments)]),
        contextlib.redirect_stdout(out),
        contextlib.redirect_stderr(err),
    ):
        try:
            status = BUNDLE.main()
        except SystemExit as stop:
            status = stop.code
    return status, out.getvalue(), err.getvalue()
