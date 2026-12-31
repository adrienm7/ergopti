"""Pin every admission bound of the isolated Script participant receipts."""

import copy
import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs_delayed_timer_probe as timer
import hs_script_scope_probe as probe

NONCE = "0123456789abcdef" * 2
EXECUTABLE = "/opt/native/engine"
BUNDLE = "native.bundle"
VERSION = timer.CONTRACT["runtime_version"]
FLAGS = (
    "sdk_void_set",
    "sdk_readback",
    "sdk_clear",
    "participant_applied",
    "participant_reverted",
    "source_restored",
    "native_aliases_restored",
    "runtime_restored",
    "complete",
)
PREFIX = f"ergopti.scope_probe.{NONCE}."


def identity(contract="script.scope-native", **changes):
    value = {
        "schema_version": 1,
        "contract": contract,
        "nonce": NONCE,
        "pid": 7,
        "executable": EXECUTABLE,
        "bundle_id": BUNDLE,
        "version": VERSION,
    }
    value.update(changes)
    return value


def view():
    return {
        "locale": "fr",
        "locale_backend": "fr",
        "log_level": 2,
        "error_dialog": True,
        "reading_font": "font",
        "reading_spacing": "wide",
        "confirm_quit": False,
        "dock_icon_with_windows": False,
    }


def alias(index=1, path="script.locale", value=""):
    name = f"scope_probe.{NONCE}.alias_{index}"
    return {
        "path": path,
        "alias": name,
        "key": "ergopti." + name,
        "publication": {"present": True, "value": value},
    }


def measurement(**changes):
    value = identity()
    value.update(dict.fromkeys(FLAGS, True))
    value.update(
        errors=[],
        aliases=[alias()],
        runtime_views={name: view() for name in ("before", "applied", "restored")},
    )
    value.update(changes)
    return value


class Case(unittest.TestCase):
    def refused(self, message, call, kind=ValueError):
        with self.assertRaisesRegex(kind, "^" + message):
            call()


class ScalarMutationTests(Case):
    def test_scalars(self):
        for value in (True, False, "a", "a" * 128):
            self.assertTrue(probe.scalar(value), value)
        for value in (1, "", "a" * 129, "a\0"):
            self.assertFalse(probe.scalar(value), value)

    def test_neutral_value_is_confined_to_the_locale(self):
        self.assertIs(probe.stored_scalar(""), True)
        self.assertIs(probe.stored_scalar("", "script.locale"), True)
        self.assertIs(probe.stored_scalar("", "script.other"), False)
        self.assertIs(probe.stored_scalar("x", "script.other"), True)
        self.assertIs(probe.stored_scalar(1), False)


class IdentityMutationTests(Case):
    def check(self, value, nonce=NONCE, pid=7):
        probe.identity(value, "c", nonce, pid, EXECUTABLE, BUNDLE)

    def test_identity(self):
        self.check(identity("c"))
        self.check(identity("c", pid=1), pid=1)
        self.refused("The native script receipt is not an object$", lambda: self.check([]))
        for key in identity("c"):
            changed = identity("c")
            changed[key] = None
            with self.subTest(key):
                self.refused(
                    "The native script identity differs: " + key + "$",
                    lambda: self.check(changed),
                )
        invalid = "The native script admission identity is invalid$"
        for nonce in ("a" * 31, "a" * 33, "G" * 32):
            self.refused(invalid, lambda: self.check(identity("c", nonce=nonce), nonce=nonce))
        for pid in (0, True):
            self.refused(invalid, lambda: self.check(identity("c", pid=pid), pid=pid))
        self.refused(invalid, lambda: self.check(identity("c", nonce=5), nonce=5))


class ViewMutationTests(Case):
    def test_view(self):
        probe.view(view())
        probe.view(dict(view(), log_level=0.5))
        for value in (sorted(view()), dict(view(), extra=1)):
            self.refused("The native script runtime view is incomplete$", lambda: probe.view(value))
        for changes in ({"locale": "en"}, {"locale": "", "locale_backend": ""}):
            self.refused(
                "The actual locale consumer differs from its backend$",
                lambda: probe.view(dict(view(), **changes)),
            )
        self.refused(
            "The actual locale consumer differs",
            lambda: probe.view(dict(view(), locale=True, locale_backend=True)),
        )
        for changes in (
            {"log_level": True},
            {"log_level": "2"},
            {"log_level": float("inf")},
            {"error_dialog": 1},
            {"confirm_quit": 0},
            {"dock_icon_with_windows": 0},
        ):
            with self.subTest(changes):
                self.refused(
                    "The actual native scalar consumer view is invalid$",
                    lambda: probe.view(dict(view(), **changes)),
                )
        for key in ("reading_font", "reading_spacing"):
            for value in (True, ""):
                self.refused(
                    "The actual native reading consumer view is invalid$",
                    lambda: probe.view(dict(view(), **{key: value})),
                )


class ReceiptMutationTests(Case):
    def judge(self, value):
        return probe.validate_receipt(value, NONCE, 7, EXECUTABLE, BUNDLE)

    def test_verdict(self):
        self.assertEqual(
            self.judge(measurement()),
            {
                "contract": "script.scope-native",
                "runtime": "native Hammerspoon",
                "publication_scope": "private-file-and-nonce-settings-only",
                "alias_count": 1,
                "sdk_void_set": True,
                "sdk_clear": True,
                "participant_inverse": True,
                "nonce": NONCE,
                "pid": 7,
                "executable": EXECUTABLE,
            },
        )

    def test_shape_and_flags(self):
        self.refused(
            "The native script measurement has unknown or missing fields$",
            lambda: self.judge(measurement(extra=1)),
        )
        settled = "The native script SDK or participant did not settle$"
        for flag in FLAGS:
            self.refused(settled, lambda: self.judge(measurement(**{flag: 1})))
        self.refused(settled, lambda: self.judge(measurement(errors=["x"])))

    def test_alias_bounds(self):
        rows = [alias(n, f"script.a{n}", "v") for n in range(1, 17)]
        self.assertEqual(self.judge(measurement(aliases=rows))["alias_count"], 16)
        message = "The native script alias cohort is not bounded and nonempty$"
        for value in ([], rows + [alias(17, "script.b", "v")], tuple(rows)):
            self.refused(message, lambda: self.judge(measurement(aliases=value)))

    def test_alias_declaration(self):
        declared = "The native script alias is not its exact private declaration$"
        for row in (
            1,
            dict(alias(), extra=1),
            dict(alias(), alias="x"),
            dict(alias(), key="x"),
        ):
            self.refused(declared, lambda: self.judge(measurement(aliases=[row])))
        repeated = "The native script alias repeats or changes its declared path$"
        for rows in (
            [dict(alias(), path=5)],
            [alias(path="other.locale", value="v")],
            [alias(path="script.9", value="v")],
            [alias(1), alias(2)],
        ):
            self.refused(repeated, lambda: self.judge(measurement(aliases=rows)))
        planned = "The native script planned scalar is invalid$"
        for cell in (
            1,
            {"present": True},
            {"present": 1, "value": "v"},
            {"present": True, "value": 3},
        ):
            row = dict(alias(), publication=cell)
            self.refused(planned, lambda: self.judge(measurement(aliases=[row])))
        self.refused(planned, lambda: self.judge(measurement(aliases=[alias(path="script.other")])))

    def test_runtime_views(self):
        message = "The native script inverse has no complete runtime witnesses$"
        views = measurement()["runtime_views"]
        for value in (sorted(views), {"before": view(), "applied": view()}):
            self.refused(message, lambda: self.judge(measurement(runtime_views=value)))
        changed = copy.deepcopy(views)
        changed["applied"]["log_level"] = "x"
        self.refused(
            "The actual native scalar", lambda: self.judge(measurement(runtime_views=changed))
        )
        restored = "The native script participant did not restore its exact consumers$"
        for value in (3, 2.0):
            changed = copy.deepcopy(views)
            changed["restored"]["log_level"] = value
            self.refused(restored, lambda: self.judge(measurement(runtime_views=changed)))


def claim_row(suffix="sdk_primitive", value=NONCE, **changes):
    row = {"key": PREFIX + suffix, "before": {"present": False}, "allowed_values": [value]}
    row.update(changes)
    return row


def claim(*rows, **changes):
    value = identity("script.scope-claim", entries=list(rows))
    value.update(changes)
    return value


class ClaimMutationTests(Case):
    def judge(self, value):
        return probe.validate_claim(value, NONCE, 7, EXECUTABLE, BUNDLE)

    def test_dense_cohort(self):
        rows = [claim_row()] + [claim_row(f"alias_{n}", "") for n in range(1, 17)]
        self.assertEqual(self.judge(claim(*rows)), rows)
        self.assertEqual(self.judge(claim(*rows[:2])), rows[:2])
        incomplete = "The private native settings claim is incomplete$"
        for value in (
            claim(rows[0]),
            claim(*rows, claim_row("alias_17", "v")),
            claim(*rows[:2], extra=1),
            claim(entries=tuple(rows[:2])),
        ):
            self.refused(incomplete, lambda: self.judge(value))
        self.refused(
            "The private native settings claim is not its dense exact cohort$",
            lambda: self.judge(claim(rows[0], claim_row("alias_2", "v"))),
        )

    def test_rows(self):
        other = claim_row("alias_1", "v")
        foreign = "The private native settings claim contains a foreign key$"
        repeats = "The private native settings claim repeats or changes a key$"
        absent = "The private native settings claim was not initially absent$"
        offered = "The private native settings claim has no exact offered scalar$"
        for message, row in (
            (foreign, 1),
            (foreign, dict(claim_row(), extra=1)),
            (foreign, claim_row(key=5)),
            (foreign, claim_row(key="ergopti.other")),
            (repeats, claim_row("alias_0")),
            (repeats, claim_row("other")),
            (repeats, other),
            (absent, claim_row(before={"present": True})),
            (absent, claim_row(before={"present": 0})),
            (offered, claim_row(allowed_values=(NONCE,))),
            (offered, claim_row(allowed_values=[NONCE, NONCE])),
            (offered, claim_row(value=3)),
            ("The private SDK primitive has a foreign offered value$", claim_row(value="v")),
        ):
            with self.subTest(row=row):
                self.refused(message, lambda: self.judge(claim(other, row)))


class Reader:
    def __init__(self, values):
        self.values = values

    def read_domain(self):
        return dict(self.values)


class RecoveryMutationTests(Case):
    def recover(self, values, rows, code=0, effective=True):
        self.commands = []
        reader = Reader(values)

        def runner(command, **options):
            self.commands.append((command, options))
            if effective:
                del reader.values[command[3]]
            return type("R", (), {"returncode": code})()

        probe.recover_claim(rows, "d", reader, runner, 4)

    def test_only_offered_values_are_deleted(self):
        rows = [claim_row(), claim_row("alias_1", "v")]
        self.recover({rows[1]["key"]: "v", "keep": 1}, rows)
        self.assertEqual(
            self.commands,
            [
                (
                    ["/usr/bin/defaults", "delete", "d", rows[1]["key"]],
                    {"capture_output": True, "timeout": 4},
                )
            ],
        )

    def test_foreign_values_refuse(self):
        message = "A foreign private settings value refuses conditional cleanup$"
        for offered, current in (("v", "w"), (True, 1)):
            row = claim_row("alias_1", offered)
            self.refused(message, lambda: self.recover({row["key"]: current}, [row]), RuntimeError)
            self.assertEqual(self.commands, [])

    def test_unacknowledged_cleanup(self):
        row = claim_row()
        message = "The exact private settings cleanup was not acknowledged$"
        for options in ({"code": 1}, {"effective": False}):
            self.refused(
                message,
                lambda: self.recover({row["key"]: NONCE}, [row], **options),
                RuntimeError,
            )

    def test_late_writer(self):
        row = claim_row()

        class Late:
            reads = 0

            def read_domain(self):
                self.reads += 1
                return {row["key"]: NONCE} if self.reads > 1 else {}

        self.refused(
            "The private settings cohort did not settle$",
            lambda: probe.recover_claim([row], "d", Late(), None, 1),
            RuntimeError,
        )


def product(**changes):
    value = {
        "executable": EXECUTABLE,
        "bundle_id": BUNDLE,
        "version": VERSION,
        "codesign_verified": True,
        "module_tree_sha256": "ab" * 32,
    }
    value.update(changes)
    return value


def summary(**changes):
    observed = identity("boot", phase="ready")
    measured = probe.validate_receipt(measurement(), NONCE, 7, EXECUTABLE, BUNDLE)
    value = {
        "schema_version": 1,
        "contract": "boot",
        "feature": "script_scope",
        "qualification": "q",
        "admission": "owned startup file",
        "identity": observed,
        "measurement": measured,
        "installed_product": product(),
        "cleanup_acknowledged": True,
        "process_retired": True,
        "preference_restored": True,
    }
    value.update(changes)
    return value


class ProductMutationTests(Case):
    def test_product(self):
        value = product()
        self.assertIs(probe.validate_installed_product(value, EXECUTABLE, BUNDLE), value)
        check = lambda item: probe.validate_installed_product(item, EXECUTABLE, BUNDLE)
        for item in (sorted(product()), product(extra=1)):
            self.refused("The installed native product receipt is incomplete$", lambda: check(item))
        for changes in (
            {"executable": "x"},
            {"bundle_id": "x"},
            {"version": "x"},
            {"codesign_verified": 1},
        ):
            self.refused(
                "The installed native product identity differs$",
                lambda: check(product(**changes)),
            )
        for digest in (5, "a" * 63, "a" * 65, "A" * 64):
            self.refused(
                "The installed native module tree digest is invalid$",
                lambda: check(product(module_tree_sha256=digest)),
            )


class SummaryMutationTests(Case):
    def judge(self, value):
        return probe.require_summary(value, EXECUTABLE, BUNDLE, "boot", "q")

    def test_accepted(self):
        value = summary()
        self.assertIs(self.judge(value), value)
        counted = summary()
        counted["measurement"]["alias_count"] = 16
        self.judge(counted)

    def test_top_level(self):
        for value in (sorted(summary()), summary(extra=1)):
            self.refused(
                "The required native Script summary is incomplete$", lambda: self.judge(value)
            )
        for changes in (
            {"schema_version": True},
            {"schema_version": 2},
            {"contract": "x"},
            {"feature": "x"},
            {"qualification": "x"},
            {"admission": "x"},
        ):
            self.refused(
                "The required native Script summary has a foreign contract$",
                lambda: self.judge(summary(**changes)),
            )
        for key in ("cleanup_acknowledged", "process_retired", "preference_restored"):
            self.refused(
                "The required native Script summary has cleanup debt$",
                lambda: self.judge(summary(**{key: 1})),
            )

    def test_process_identity(self):
        message = "The required native Script process identity is incomplete$"
        for value in (
            sorted(identity("boot", phase="ready")),
            identity("boot"),
            identity("boot", phase="done"),
        ):
            self.refused(message, lambda: self.judge(summary(identity=value)))

    def test_measurement(self):
        good = summary()["measurement"]

        def measured(**changes):
            return lambda: self.judge(summary(measurement=dict(good, **changes)))

        incomplete = "The required native Script measurement is incomplete$"
        for value in (sorted(good), dict(good, extra=1)):
            self.refused(incomplete, lambda: self.judge(summary(measurement=value)))
        for key in ("contract", "runtime", "publication_scope", "nonce", "pid", "executable"):
            with self.subTest(key):
                self.refused(
                    "The required native Script measurement identity differs$",
                    measured(**{key: None}),
                )
        unqualified = "The required native Script SDK or inverse did not qualify$"
        for changes in (
            {"alias_count": True},
            {"alias_count": 0},
            {"alias_count": 17},
            {"sdk_void_set": 1},
            {"sdk_clear": 1},
            {"participant_inverse": 1},
        ):
            self.refused(unqualified, measured(**changes))


if __name__ == "__main__":
    unittest.main()
