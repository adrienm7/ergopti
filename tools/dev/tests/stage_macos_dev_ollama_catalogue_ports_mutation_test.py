#!/usr/bin/env python3
# tools/dev/tests/stage_macos_dev_ollama_catalogue_ports_mutation_test.py
"""Commands and host ports of stage-macos-dev-ollama-catalogue.py, every command faked."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import ROOT
from stage_macos_dev_ollama_catalogue_mutation_test import MODULE, Refusal  # noqa: E402


class CommandTests(unittest.TestCase):
    def test_run_and_output_of(self) -> None:
        with mock.patch.object(MODULE.subprocess, "run") as run:
            run.return_value.stdout = "  out \n"
            MODULE.run(["a"], cwd="c")
            self.assertEqual(MODULE.output_of(["b"], {"E": "1"}), "out")
            MODULE.output_of(["c"])
        self.assertEqual(
            run.call_args_list,
            [
                mock.call(["a"], check=True, cwd="c"),
                mock.call(["b"], check=True, text=True, stdout=subprocess.PIPE, env={"E": "1"}),
                mock.call(["c"], check=True, text=True, stdout=subprocess.PIPE, env=None),
            ],
        )


class PortsTests(unittest.TestCase):
    def test_machine_download_and_bootstrap(self) -> None:
        ports = MODULE.HostPorts(root=Path("/r"))
        with mock.patch.object(MODULE.platform, "machine", return_value="arm64"):
            self.assertEqual(ports.machine(), "arm64")
            with mock.patch.object(MODULE.DEV_GO, "bootstrap", return_value="/g") as boot:
                self.assertEqual(ports.bootstrap_go("v"), "/g")
        boot.assert_called_once_with(Path("/r"), "v", "arm64", ports.download)
        with mock.patch.object(MODULE.DEV_GO, "download") as download:
            ports.download("u", "d")
        download.assert_called_once_with("u", "d")
        self.assertEqual(MODULE.HostPorts().root, MODULE.ROOT)
        self.assertIsNone(MODULE.HostPorts().go)

    def test_source_head(self) -> None:
        ports = MODULE.HostPorts()
        calls = []

        def answers(*values):
            queue = list(values)

            def output(arguments):
                calls.append(arguments)
                value = queue.pop(0)
                if isinstance(value, Exception):
                    raise value
                return value

            return mock.patch.object(MODULE, "output_of", output)

        with answers("h", ""):
            self.assertEqual(ports.source_head(Path("/s")), "h")
        self.assertEqual(
            calls,
            [
                ["git", "-C", "/s", "rev-parse", "HEAD"],
                ["git", "-C", "/s", "status", "--porcelain", "--untracked-files=all"],
            ],
        )
        with answers("h", "?? x"):
            self.assertIsNone(ports.source_head(Path("/s")))
        for error in (OSError(), subprocess.CalledProcessError(1, "g")):
            with answers(error):
                self.assertIsNone(ports.source_head(Path("/s")))

    def test_fetch_source(self) -> None:
        with mock.patch.object(MODULE, "run") as run:
            MODULE.HostPorts().fetch_source(Path("/s"), "u", "c")
        self.assertEqual(
            [c.args[0] for c in run.call_args_list],
            [
                ["git", "init", "--quiet", "/s"],
                ["git", "-C", "/s", "remote", "add", "origin", "u"],
                ["git", "-C", "/s", "fetch", "--depth=1", "--no-tags", "origin", "c"],
                ["git", "-C", "/s", "checkout", "--quiet", "--detach", "FETCH_HEAD"],
            ],
        )

    def pinned_go(self, ports, settings, downloaded="v", local="old", which="/w/go"):
        calls = []

        def output(arguments, environment=None):
            calls.append((arguments, dict(environment)))
            if arguments[0] == "/root/bin/go":
                return downloaded
            if arguments[2] == "-json":
                return json.dumps(settings)
            if arguments[2] == "GOROOT":
                return "/root"
            return local

        environment = {name: "x" for name in MODULE.CHECKSUM_BYPASS}
        with (
            mock.patch.object(MODULE, "output_of", output),
            mock.patch.object(MODULE.shutil, "which", return_value=which) as found,
            mock.patch.object(ports, "bootstrap_go", return_value="/private/go") as boot,
            mock.patch.dict(os.environ, environment),
        ):
            result = ports.pinned_go("v")
        return result, calls, found, boot

    def test_the_local_go_of_that_version(self) -> None:
        result, calls, found, boot = self.pinned_go(MODULE.HostPorts(), {}, local="v")
        self.assertEqual(result, Path("/w/go"))
        found.assert_called_once_with("go")
        boot.assert_not_called()
        self.assertEqual(calls[0][0], ["/w/go", "env", "GOVERSION"])
        self.assertEqual(calls[0][1]["GOTOOLCHAIN"], "local")
        result, _, _, _ = self.pinned_go(MODULE.HostPorts(go="/given"), {}, local="v")
        self.assertEqual(result, Path("/given"))
        result, _, _, boot = self.pinned_go(MODULE.HostPorts(), {}, local="v", which=None)
        self.assertEqual(result, Path("/private/go"))
        boot.assert_called_once_with("v")

    def test_a_downloaded_toolchain_is_checksum_verified(self) -> None:
        settings = {"GOSUMDB": "sum.golang.org", "GONOSUMDB": "", "GOINSECURE": ""}
        result, calls, _, _ = self.pinned_go(MODULE.HostPorts(), settings)
        self.assertEqual(result, Path("/root/bin/go"))
        self.assertEqual(
            [c[0] for c in calls],
            [
                ["/w/go", "env", "GOVERSION"],
                ["/w/go", "env", "-json", "GOSUMDB", "GONOSUMDB", "GOINSECURE", "GOPRIVATE"],
                ["/w/go", "env", "GOROOT"],
                ["/root/bin/go", "env", "GOVERSION"],
            ],
        )
        pinned = calls[2][1]
        self.assertEqual(pinned["GOTOOLCHAIN"], "v")
        for name in MODULE.CHECKSUM_BYPASS:
            self.assertNotIn(name, pinned)
        self.assertEqual(calls[3][1]["GOTOOLCHAIN"], "local")

    def test_a_download_without_the_checksum_database_is_refused(self) -> None:
        head = "Go would download v without the sum.golang.org checksum database"
        tail = " restore the default or install v yourself"
        for settings, detail in (
            ({"GOSUMDB": "off"}, "(GOSUMDB=off);"),
            (
                {"GOSUMDB": "sum.golang.org", "GOPRIVATE": "a", "GOINSECURE": "b"},
                "(GOSUMDB=sum.golang.org, GOINSECURE is set, GOPRIVATE is set);",
            ),
        ):
            with self.assertRaises(Refusal) as caught:
                self.pinned_go(MODULE.HostPorts(), settings)
            self.assertEqual(str(caught.exception), f"{head} {detail}{tail}")
        with self.assertRaises(Refusal) as caught:
            self.pinned_go(MODULE.HostPorts(), {"GOSUMDB": "sum.golang.org"}, downloaded="other")
        self.assertEqual(str(caught.exception), "the downloaded Go toolchain does not report v")

    def test_the_release_tool_commands(self) -> None:
        ports = MODULE.HostPorts()
        with mock.patch.object(MODULE, "run") as run:
            ports.produce(Path("/r"), "/s", "/o", "/g", "/out")
            ports.generate(Path("/r"), "/s", "/o", "/g", "/rc", "/a", "ch", "/out")
        common = ["--repository", "/r", "--source", "/s", "--official-archive", "/o"]
        self.assertEqual(
            run.call_args_list,
            [
                mock.call(
                    [
                        sys.executable,
                        "/r/" + MODULE.PRODUCER,
                        *common,
                        "--go",
                        "/g",
                        "--output",
                        "/out",
                    ]
                ),
                mock.call(
                    [
                        sys.executable,
                        "/r/" + MODULE.GENERATOR,
                        *common,
                        "--producer-receipt",
                        "/rc",
                        "--archive",
                        "/a",
                        "--go",
                        "/g",
                        "--release",
                        "false",
                        "--release-channel",
                        "ch",
                        "--output",
                        "/out",
                    ]
                ),
            ],
        )


if __name__ == "__main__":
    unittest.main()
