# tools/build/remap-runtime/tests/build/remap_runtime_build_compile_mutation_support.py
"""A compile owner whose Apple tools and source factory are stand-ins.

The phases write what a generator, a compiler and lipo would leave behind, so
a test can alter a tool, an input or a product between two real checks.
"""

import contextlib
import io
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put, sha

LABELS = tuple(label for label, _, _ in BUILD.TARGETS)


def passed(name):
    return {
        "schema": 1,
        "phase": name,
        "status": "passed",
        "exit_status": 0,
        "elapsed_seconds": 0.5,
    }


class CompileCase(OwnedCase):
    def setUp(self):
        super().setUp()
        self.repository = self.base / "repository"
        self.repository.mkdir()
        self.stage = self.owner / "stage"
        self.tools = {
            name: self.base / "bin" / name for name in ("git", "xcodebuild", "xcrun", "xcodegen")
        }
        for path in self.tools.values():
            put(path, b"tool", 0o755)
        self.events, self.commands, self.begun, self.plists = [], {}, [], []
        self.hooks = {}
        self.ready = False
        self.project_recipe = lambda label: "name: Model_%s\n" % label
        self.lipo = {}
        self.sinks = []
        self.missing = None
        self.projection = SimpleNamespace(
            pins={
                "upstream": BUILD.BASE.UPSTREAM,
                "cpm": BUILD.BASE.CPM,
                "vhd": BUILD.BASE.VIRTUAL_HID,
            },
            inventory=(0,) * 7,
            replacements=(0,) * 3,
            repository=self.repository,
        )
        self.factory.answers["prepare_owned_source"] = self.projection
        self.factory.answers["prepare_sdk_owned_source"] = self.projection
        for item in (
            patch.object(BUILD.sys, "platform", "darwin"),
            patch.object(BUILD.shutil, "which", self.which),
            patch.object(BUILD, "_source_factory", lambda: self.factory),
            patch.object(BUILD, "_RUN_PHASE", self.phase),
            patch.object(BUILD, "_BEGIN_PHASE", self.begin),
            patch.object(BUILD, "_FINISH_PHASE", self.finish),
            patch.object(BUILD, "_PHASE_READY", lambda owner: self.ready),
            patch.object(BUILD.BASE, "acquire_xcodegen", self.acquire),
            patch.object(BUILD.BASE, "_take_tool_metadata_token", lambda: None),
            patch.object(BUILD, "materialize_owned_source", self.materialize),
            patch.object(BUILD, "capture_generated_inputs", self.generated),
            patch.object(BUILD, "_acquire_pristine", self.pristine),
            patch.object(BUILD, "validate_plist", self.plist),
            patch.object(BUILD, "validate_current_owned_record", self.validate),
        ):
            item.start()
            self.addCleanup(item.stop)

    def run_hook(self, name):
        if name in self.hooks:
            self.hooks[name]()

    def which(self, name):
        return None if name == self.missing else str(self.tools[name])

    def acquire(self, owner, deadline, **options):
        self.events.append("xcodegen_acquisition")
        return self.tools["xcodegen"], {
            "schema": 1,
            "phase": "xcodegen_acquisition",
            "status": "passed",
            "elapsed_seconds": 0,
            "operation": "verified-HTTPS-download-and-ordinary-extraction",
            "child_process_executed": False,
        }

    def pristine(self, owner, tools, deadline, phases, **options):
        self.events.append("pristine")
        return owner / "pristine"

    def plist(self, data, label, **options):
        self.plists.append((label, data, options))
        self.run_hook("plist_" + label)

    def validate(self, record):
        self.run_hook("validate")

    def write_stage(self):
        self.stage.mkdir(mode=0o700)
        expected = {}
        for label, recipe, _ in BUILD.TARGETS:
            path = self.stage / recipe / "project.yml"
            put(path, self.project_recipe(label).encode(), 0o644)
            expected[path.relative_to(self.stage).as_posix()] = sha(path.read_bytes())
        return expected

    def materialize(self, projection, owner, deadline):
        self.expected = self.write_stage()
        snapshot = BUILD.snapshot_inputs(self.stage, self.expected, deadline)
        self.image = SimpleNamespace(
            root=self.stage,
            root_identity=snapshot.root_identity,
            files=snapshot.files,
            links=(0,) * 2,
            projection=projection,
        )
        return self.image

    def generated(self, image, deadline):
        self.deadline = deadline
        expected = dict(self.expected)
        for number in range(12):
            name = "generated-%02d" % number
            put(self.stage / name, b"version\n", 0o644)
            expected[name] = sha(b"version\n")
        self.inputs = BUILD.snapshot_inputs(self.stage, expected, deadline)
        return self.inputs

    def product(self, label):
        recipe, relative = next(row[1:] for row in BUILD.TARGETS if row[0] == label)
        return self.stage / recipe / relative

    def act(self, name, command, cwd):
        self.events.append(name)
        self.commands[name] = (command, cwd)
        label, _, step = name.partition("_")
        if step == "generate":
            names = [
                line[6:].strip()
                for line in (Path(cwd) / "project.yml").read_text().splitlines()
                if line.startswith("name: ")
            ]
            project = Path(cwd) / ((names[0] if names else "none") + ".xcodeproj")
            put(project / "project.pbxproj", ("project " + label).encode(), 0o644)
        if step == "build":
            put(self.product(label), ("product " + label).encode(), 0o755)
            if label in ("core", "console"):
                put(self.product(label).parents[1] / "Info.plist", label.encode(), 0o644)

    def phase(self, name, command, cwd, owner, deadline):
        self.act(name, command, cwd)
        if name.endswith("_architectures"):
            label = name.split("_")[0]
            out = self.lipo.get(label, b"arm64 x86_64\n")
            put(owner / (name + ".stdout"), out, 0o600)
        self.run_hook(name)
        return passed(name)

    def begin(self, name, command, cwd, owner, deadline, register):
        operation = SimpleNamespace(name=name, command=command, cwd=cwd)
        register(operation)
        self.begun.append(operation)
        self.run_hook("begin_" + name)
        return operation

    def finish(self, operation):
        self.act(operation.name, operation.command, operation.cwd)
        self.run_hook(operation.name)
        return passed(operation.name)

    def compile(self, seconds=300, upstream=None, **options):
        with contextlib.redirect_stderr(io.StringIO()) as screen:
            try:
                return BUILD._compile_owned(
                    str(self.repository), self.owner, seconds, upstream, **options
                )
            finally:
                self.screen = screen.getvalue()

    @property
    def receipt(self):
        return self.owner / "owned-native-build-result.json"
