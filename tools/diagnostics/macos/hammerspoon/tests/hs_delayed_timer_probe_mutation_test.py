"""Pin the receipt bounds, redaction limits and preference commands."""

import math
import plistlib
from types import SimpleNamespace
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs_delayed_timer_probe as probe
from hs_delayed_timer_probe_test import DOMAIN, EXECUTABLE, NONCE, receipt

KEY = "HSAppleScriptEnabledKey"
MARKER = "\n[native diagnostic truncated]"


class Case(unittest.TestCase):
    def refused(self, message, call, kind=ValueError):
        with self.assertRaisesRegex(kind, "^" + message):
            call()


class TextMutationTests(Case):
    def test_locations_are_redacted(self):
        self.assertEqual(
            probe.bounded_diagnostic_text("a (x/y.lua:3) see https://h/p and /private/z) end"),
            "a (location redacted) see [path redacted] and [path redacted]) end",
        )
        self.assertEqual(
            probe.bounded_diagnostic_text("(plain) http://h"), "(plain) [path redacted]"
        )

    def test_limits_are_inclusive(self):
        for text in ("x" * 8192, "\n".join("l" * 128)):
            self.assertEqual(probe.bounded_diagnostic_text(text), text)

    def test_character_overflow(self):
        result = probe.bounded_diagnostic_text("x" * 8193)
        self.assertEqual(result, "x" * (8192 - len(MARKER)) + MARKER)

    def test_line_overflow(self):
        result = probe.bounded_diagnostic_text("\n".join(str(n) for n in range(129)))
        self.assertEqual(result, "\n".join(str(n) for n in range(127)) + MARKER)


class ReceiptMutationTests(Case):
    def judge(self, value, nonce=NONCE):
        return probe.validate_receipt(value, nonce, 42, EXECUTABLE, DOMAIN)

    def test_duplicate_fields(self):
        self.assertEqual(probe.unique_object([("a", 1)]), {"a": 1})
        self.refused(
            "Duplicate native receipt field: a$",
            lambda: probe.unique_object([("a", 1), ("a", 2)]),
        )

    def test_summary_content(self):
        checks = sum(
            len(probe.CONTRACT[name])
            for name in ("boolean_observations", "remaining_limits", "deliveries")
        )
        self.assertEqual(
            self.judge(receipt()),
            {
                "schema_version": 1,
                "contract": "hs.timer.delayed",
                "runtime": "native Hammerspoon",
                "version": "1.1.1",
                "complete": True,
                "checks": checks,
                "nonce": NONCE,
                "pid": 42,
                "executable": str(EXECUTABLE),
                "preference_restored": False,
            },
        )

    def test_shape_messages(self):
        unknown = "The native delayed-timer receipt is incomplete or has unknown fields$"
        for value in (sorted(receipt()), dict(receipt(), extra=1)):
            self.refused(unknown, lambda: self.judge(value))
        self.refused(
            "Native delayed-timer identity or completion differs: nonce$",
            lambda: self.judge(receipt(), "b" * 32),
        )
        self.refused(
            r"Native delayed-timer callbacks failed: \['boom'\]$",
            lambda: self.judge(dict(receipt(), errors=["boom"])),
        )
        inventory = "The native delayed-timer observation inventory is incomplete$"
        deliveries = "The native delayed-timer delivery inventory is incomplete$"
        observed = receipt()["observations"]
        for value in (sorted(observed), dict(observed, extra=1)):
            self.refused(inventory, lambda: self.judge(dict(receipt(), observations=value)))
        for value in (["rearm", "zero"], {"rearm": 2}):
            self.refused(deliveries, lambda: self.judge(dict(receipt(), deliveries=value)))

    def test_countdown_boundaries(self):
        limits = probe.CONTRACT["remaining_limits"]
        value = receipt()
        for name, maximum in limits.items():
            value["observations"][name] = maximum
        value["observations"]["override_remaining"] = 1e-9
        self.judge(value)
        for name, maximum in limits.items():
            above = receipt()
            above["observations"][name] = math.nextafter(maximum, math.inf)
            with self.subTest(name):
                self.refused(
                    "Native delayed-timer countdown differs: " + name, lambda: self.judge(above)
                )
        for greater, smaller in probe.CONTRACT["greater_than"]:
            equal = receipt()
            equal["observations"][greater] = equal["observations"][smaller] = 0.5
            self.refused(
                "The configured countdown did not replace its override",
                lambda: self.judge(equal),
            )

    def test_delivery_counts(self):
        for name in probe.CONTRACT["deliveries"]:
            value = receipt()
            value["deliveries"][name] += 1
            self.refused(
                "Native delayed-timer delivery count differs: " + name, lambda: self.judge(value)
            )
        value = receipt()
        value["observations"][next(iter(probe.CONTRACT["boolean_observations"]))] = None
        self.refused("Native delayed-timer observation differs: ", lambda: self.judge(value))


class SummaryMutationTests(Case):
    def summary(self, **changes):
        value = probe.validate_receipt(receipt(), NONCE, 42, EXECUTABLE, DOMAIN)
        value["preference_restored"] = True
        value.update(changes)
        return value

    def test_each_field(self):
        probe.validate_summary(self.summary(pid=1, nonce="0123456789abcdef" * 2))
        shape = "Missing or malformed native delayed-timer summary$"
        for value in (sorted(self.summary()), self.summary(extra=1)):
            self.refused(shape, lambda: probe.validate_summary(value))
        for key in ("schema_version", "contract", "runtime", "version", "complete", "checks"):
            self.refused(
                "Incomplete native delayed-timer summary: " + key,
                lambda: probe.validate_summary(self.summary(**{key: None})),
            )
        for nonce in (5, "a" * 31, "a" * 33, "g" * 32, "X" + "a" * 31):
            with self.subTest(nonce):
                self.refused(
                    "Invalid native delayed-timer nonce$",
                    lambda: probe.validate_summary(self.summary(nonce=nonce)),
                )
        for pid in (0, True):
            self.refused(
                "Invalid native delayed-timer process identity$",
                lambda: probe.validate_summary(self.summary(pid=pid)),
            )
        self.refused(
            "The delayed-timer probe observed a different installed executable$",
            lambda: probe.validate_summary(self.summary(executable="/x")),
        )


class Defaults:
    """An in-memory preference domain that records each native command."""

    def __init__(self, domain=None, failing=(), merge=False):
        self.domain = dict(domain or {})
        self.commands, self.options = [], []
        self.failing, self.merge = failing, merge

    def __call__(self, command, **options):
        self.commands.append(command)
        self.options.append(options)
        verb = command[1]
        code = 1 if verb in self.failing else 0
        if verb == "write":
            self.domain[command[3]] = True
        elif verb == "import":
            imported = plistlib.loads(options["input"])
            self.domain = {**self.domain, **imported} if self.merge else imported
        elif verb == "delete":
            self.domain.pop(command[3])
        return SimpleNamespace(returncode=code, stdout=plistlib.dumps(self.domain), stderr=b"")


class PreferenceMutationTests(Case):
    def test_enable_and_restore_commands(self):
        native = Defaults({"other": 1})
        preference = probe.AppleScriptPreference("d", native)
        preference.enable()
        preference.restore()
        tool = "/usr/bin/defaults"
        export = [tool, "export", "d", "-"]
        self.assertEqual(
            native.commands,
            [
                export,
                [tool, "write", "d", KEY, "-bool", "true"],
                export,
                export,
                [tool, "import", "d", "-"],
                export,
            ],
        )
        for command, options in zip(native.commands, native.options):
            expected = {"capture_output": True, "timeout": 10}
            if command[1] == "import":
                expected["input"] = plistlib.dumps({"other": 1})
            self.assertEqual(options, expected)
        self.assertEqual(native.domain, {"other": 1})

    def test_restore_without_enable_does_nothing(self):
        native = Defaults()
        probe.AppleScriptPreference("d", native).restore()
        self.assertEqual(native.commands, [])

    def test_merged_import_needs_an_acknowledged_delete(self):
        native = Defaults(merge=True)
        preference = probe.AppleScriptPreference("d", native)
        preference.enable()
        preference.restore()
        self.assertIn(["/usr/bin/defaults", "delete", "d", KEY], native.commands)
        self.assertEqual(native.options[-2], {"capture_output": True, "timeout": 10})
        for failing in ("delete", "import"):
            native = Defaults(merge=True, failing=(failing,))
            preference = probe.AppleScriptPreference("d", native)
            preference.enable()
            with self.subTest(failing):
                self.refused(
                    "The native scripting preference did not acknowledge restoration$",
                    preference.restore,
                    RuntimeError,
                )

    def test_original_value_is_restored(self):
        native = Defaults({KEY: False})
        preference = probe.AppleScriptPreference("d", native)
        preference.enable()
        preference.restore()
        self.assertEqual(native.domain, {KEY: False})

    def test_enable_needs_success_and_readback(self):
        message = "The native scripting preference did not acknowledge enable$"
        self.refused(
            message,
            probe.AppleScriptPreference("d", Defaults(failing=("write",))).enable,
            RuntimeError,
        )

    def test_read_refusals(self):
        def answer(code, stdout=b"", stderr=b""):
            result = SimpleNamespace(returncode=code, stdout=stdout, stderr=stderr)
            return probe.AppleScriptPreference("d", lambda *a, **k: result)

        self.assertEqual(answer(1, stderr=b"x\n  Domain d does not exist \n").read_domain(), {})
        self.refused(
            "The native scripting preference domain could not be read$",
            answer(1, stderr=b"Domain e does not exist").read_domain,
            RuntimeError,
        )
        self.refused(
            "The native scripting preference export is not a dictionary$",
            answer(0, plistlib.dumps([1])).read_domain,
        )


if __name__ == "__main__":
    unittest.main()
