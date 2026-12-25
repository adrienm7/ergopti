# tools/diagnostics/apple_shortcuts_installed_target/run_controls_mutation_test.py
"""Run the group runner on synthetic candidate modules; no collector is executed."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import textwrap
import unittest

HERE = Path(__file__).resolve().parent
READER = "test_installed_target_reader"
LOADER = "test_collector_source_binding"
PASSING = """
import unittest

class A(unittest.TestCase):
    def test_a(self):
        pass

    def test_b(self):
        pass
"""


class GroupRunner(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        (self.root / "candidate").mkdir()

    def run_group(self, source, names, group="reader", module=READER, omit=None):
        """Run one group and return the process and the published packet, if any."""
        (self.root / "candidate" / (module + ".py")).write_text(textwrap.dedent(source))
        plan = self.root / "plan.json"
        plan.write_text(json.dumps({"groups": {group: names}}))
        result = self.root / "result.json"
        options = {
            "--worker": str(self.root),
            "--plan": str(plan),
            "--group": group,
            "--result": str(result),
        }
        arguments = [item for key, value in options.items() if key != omit for item in (key, value)]
        process = subprocess.run(
            [sys.executable, "-B", str(HERE / "run_controls.py"), *arguments],
            capture_output=True,
            text=True,
            cwd=self.root,
            timeout=30,
        )
        packet = result.read_text() if result.exists() else None
        return process, packet

    def names(self, *methods, module=READER, case="A"):
        return [f"{module}.{case}.{method}" for method in methods]

    def test_import_runs_nothing(self):
        process = subprocess.run(
            [sys.executable, "-B", "-c", "import run_controls"],
            capture_output=True,
            text=True,
            cwd=HERE,
            timeout=30,
        )
        self.assertEqual((process.returncode, process.stderr), (0, ""))

    def test_passing_group_publishes_the_exact_packet(self):
        names = self.names("test_a", "test_b")
        process, raw = self.run_group(PASSING, names)
        self.assertEqual(process.returncode, 0, process.stderr)
        expected = {
            "schema": 1,
            "group": "reader",
            "tests": 2,
            "seen": names,
            "successes": names,
            "failures": [],
            "errors": [],
            "skipped": [],
            "expected_failures": [],
            "unexpected_successes": [],
            "census_valid": True,
            "native_observation": False,
        }
        self.assertEqual(raw, json.dumps(expected, indent="\t") + "\n")
        # Verbose unittest output names each executed test.
        self.assertIn("test_b", process.stderr)
        self.assertIn("... ok", process.stderr)

    def test_loader_output_group_selects_the_loader_module(self):
        names = self.names("test_a", "test_b", module=LOADER)
        process, raw = self.run_group(PASSING, names, group="loader_output", module=LOADER)
        self.assertEqual(process.returncode, 0, process.stderr)
        self.assertEqual(json.loads(raw)["seen"], names)

    def test_every_outcome_is_recorded_and_refuses_success(self):
        source = """
        import unittest

        class A(unittest.TestCase):
            def test_error(self):
                raise KeyError()

            def test_expected(self):
                self.fail()
            test_expected = unittest.expectedFailure(test_expected)

            def test_fail(self):
                self.fail()

            def test_skip(self):
                self.skipTest("x")

            @unittest.expectedFailure
            def test_unexpected(self):
                pass
        """
        names = self.names(
            "test_error", "test_expected", "test_fail", "test_skip", "test_unexpected"
        )
        process, raw = self.run_group(source, names)
        packet = json.loads(raw)
        self.assertEqual(process.returncode, 1)
        for key, method in (
            ("errors", "test_error"),
            ("expected_failures", "test_expected"),
            ("failures", "test_fail"),
            ("skipped", "test_skip"),
            ("unexpected_successes", "test_unexpected"),
        ):
            self.assertEqual(packet[key], self.names(method))
        self.assertEqual(packet["successes"], [])
        self.assertIs(packet["census_valid"], True)

    def test_each_refusing_outcome_alone_fails_the_group(self):
        for body in ("self.fail()", "self.skipTest('x')"):
            with self.subTest(body=body):
                source = f"""
                import unittest

                class A(unittest.TestCase):
                    def test_a(self):
                        {body}
                """
                process, raw = self.run_group(source, self.names("test_a"))
                self.assertEqual(process.returncode, 1)
                self.assertIs(json.loads(raw)["census_valid"], True)

    def test_unstarted_tests_invalidate_the_census(self):
        source = """
        import unittest

        class A(unittest.TestCase):
            @classmethod
            def setUpClass(cls):
                raise KeyError()

            def test_a(self):
                pass
        """
        process, raw = self.run_group(source, self.names("test_a"))
        self.assertEqual(process.returncode, 1)
        packet = json.loads(raw)
        self.assertIs(packet["census_valid"], False)
        self.assertEqual((packet["seen"], packet["tests"]), ([], 0))

    def test_census_is_invalid_even_when_the_run_succeeds(self):
        # A nested start without a count leaves the observed order unequal to the plan.
        source = """
        import unittest

        class A(unittest.TestCase):
            def test_a(self):
                pass

            def run(self, result=None):
                result.seen.append("foreign")
                return super().run(result)
        """
        process, raw = self.run_group(source, self.names("test_a"))
        self.assertEqual(process.returncode, 1)
        self.assertIs(json.loads(raw)["census_valid"], False)

    def test_count_alone_invalidates_the_census(self):
        source = """
        import unittest

        class A(unittest.TestCase):
            def test_a(self):
                pass

            def run(self, result=None):
                super().run(result)
                result.testsRun += 1
        """
        process, raw = self.run_group(source, self.names("test_a"))
        self.assertEqual(process.returncode, 1)
        self.assertIs(json.loads(raw)["census_valid"], False)

    def assert_refused(self, names, source=PASSING):
        process, raw = self.run_group(source, names)
        self.assertEqual(process.returncode, 1)
        self.assertIn("RuntimeError: selection_refused\n", process.stderr)
        self.assertIsNone(raw)
        self.assertNotIn("... ok", process.stderr)

    def test_empty_duplicated_or_different_selection_is_refused_before_running(self):
        for names in (
            [],
            self.names("test_a", "test_a"),
            self.names("test_b", "test_a"),
            self.names("test_a"),
        ):
            with self.subTest(names=names):
                self.assert_refused(names)

    def test_empty_selection_is_refused_even_for_an_empty_module(self):
        self.assert_refused([], source="")

    def test_duplicates_are_refused_even_when_the_loader_repeats_them(self):
        source = """
        import unittest

        class A(unittest.TestCase):
            def test_a(self):
                pass

        def load_tests(loader, tests, pattern):
            return unittest.TestSuite([A("test_a"), A("test_a")])
        """
        self.assert_refused(self.names("test_a", "test_a"), source=source)

    def test_foreign_module_test_is_refused(self):
        source = """
        import unittest

        class A(unittest.TestCase):
            def test_a(self):
                pass

        A.__module__ = "elsewhere"
        """
        self.assert_refused(["elsewhere.A.test_a"], source=source)

    def test_every_argument_is_required_and_group_is_closed(self):
        for omit in ("--worker", "--plan", "--group", "--result"):
            with self.subTest(omit=omit):
                process, raw = self.run_group(PASSING, self.names("test_a"), omit=omit)
                self.assertEqual(process.returncode, 2)
                self.assertIn(omit, process.stderr)
                self.assertIsNone(raw)
        process, _raw = self.run_group(PASSING, self.names("test_a"), group="other")
        self.assertEqual(process.returncode, 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
