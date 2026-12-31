# tools/build/remap-runtime/tests/build/remap_runtime_build_records_mutation_test.py
"""Closed receipts and baseline evidence: one value out of place refuses.

Covers: Json, Baseline, Plist, Profiles, Bounds.
"""

import plistlib
import unittest
from unittest.mock import patch

import remap_runtime_build_test as existing
from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import plist_for

COMPILED = (
    "PASS unsigned actual owned four-target compilation; signing and activation unqualified\n"
)
FIRST = (
    "PASS unsigned pinned Core-Service and CLI compilation; native capture and installation"
    " unexecuted"
)
LAST = "CANDIDATE none; actual diagnostic inputs compiled"
CLOSED = "Owned compilation metadata is not the closed actual contract"


class Json(OwnedCase):
    def test_strict_json_is_parsed(self):
        self.assertEqual(BUILD.parse_json('{"a": [1, {"b": null}]}'), {"a": [1, {"b": None}]})

    def test_what_is_refused_names_why(self):
        for data, code, message in (
            ('{"a":1,"\\u0061":2}', "duplicate_key", "Receipt repeats a JSON key"),
            ("[NaN]", "source_identity", "Receipt contains a nonfinite constant"),
            ("{", "source_identity", "Receipt is not strict JSON"),
            (b"\xff", "source_identity", "Receipt is not strict JSON"),
        ):
            with self.subTest(data=data):
                self.refused(code, lambda: BUILD.parse_json(data), message)

    def test_an_unfinished_invocation_has_no_receipt(self):
        self.refused(
            "owned_receipt_refused",
            lambda: BUILD.owned_output(1, COMPILED, ""),
            "The actual owned invocation did not finish cleanly",
        )


class Baseline(OwnedCase):
    def output(self, seconds="1.5", phase=None, lines=None):
        rows = ["PHASE %s seconds=%s" % (name, "0") for name in BUILD.BASELINE_PHASES]
        if phase is not None:
            rows[phase] = "PHASE %s seconds=%s" % (BUILD.BASELINE_PHASES[phase], seconds)
        rows = lines or rows
        return "\n".join([FIRST, *rows, LAST, ""])

    def check(self, stdout, status=0, stderr=""):
        BUILD.baseline_output(status, stdout, stderr)

    def test_elapsed_times_from_zero_to_the_deadline_are_admitted(self):
        for seconds in ("0", "300", "299.9"):
            self.check(self.output(seconds, 3))

    def test_an_unclean_process_is_refused(self):
        for options in ({"status": 1}, {"stderr": "x"}, {"status": False}):
            self.refused(
                "baseline_refused",
                lambda: self.check(self.output(), **options),
                "Baseline did not finish cleanly",
            )

    def test_another_shape_of_output_is_refused(self):
        for stdout in (
            self.output().replace(FIRST, "PASS"),
            self.output().replace(LAST, "CANDIDATE yes"),
            self.output() + "\n",
        ):
            self.refused(
                "baseline_refused",
                lambda: self.check(stdout),
                "Baseline output differs from the actual unchanged calibration",
            )

    def test_a_phase_under_another_name_is_refused(self):
        stdout = self.output().replace("PHASE sdk_path", "PHASE sdk_pat_")
        self.refused(
            "baseline_refused",
            lambda: self.check(stdout),
            "Baseline phases are not exactly ordered",
        )

    def test_a_time_that_is_no_number_or_outside_the_deadline_is_refused(self):
        self.refused(
            "baseline_refused",
            lambda: self.check(self.output("soon", 0)),
            "Baseline elapsed value is malformed",
        )
        for seconds in ("-0.1", "300.5", "301", "inf", "nan"):
            with self.subTest(seconds=seconds):
                self.refused(
                    "baseline_refused",
                    lambda: self.check(self.output(seconds, 18)),
                    "Baseline elapsed value is outside its actual fixed deadline",
                )


class Plist(OwnedCase):
    def check(self, data, target="core"):
        BUILD.validate_plist(data, target)

    def test_only_the_two_applications_have_a_plist(self):
        identifier = BUILD._identifiers()["cli"]
        data = plist_for(identifier, BUILD.TARGETS[3][2].rsplit("/", 1)[1])
        self.refused(
            "product_identity",
            lambda: self.check(data, "cli"),
            "CLI has source-only identity, not an app plist",
        )

    def test_a_malformed_plist_and_a_foreign_identity_are_named(self):
        self.refused(
            "product_identity",
            lambda: self.check(b"not a plist"),
            "Actual emitted app plist is malformed",
        )
        for data in (plistlib.dumps(["a"]), plist_for("org.example.other", "x")):
            self.refused(
                "product_identity",
                lambda: self.check(data),
                "Actual emitted app identity differs from reviewed source",
            )


class Records(OwnedCase):
    def record(self, profile="historical", fresh=True):
        record = existing.OwnedRecordControls("record").record(fresh)
        if profile == "historical":
            return record
        record["source_factory_sha256"] = BUILD.SOURCE_FACTORY_SHA256
        counts = (65, 4529)
        if profile == "current":
            record["schema"] = 2
            record["source_profile"] = BUILD.CURRENT_OWNED_SOURCE_PROFILE
            record["source_factory_sha256"] = BUILD.CURRENT_OWNED_SOURCE_FACTORY_SHA256
        else:
            record["schema"] = 3
            record["source_profile"] = BUILD.LIVE_OWNED_SOURCE_PROFILE
        if profile == "sdk":
            record["source_profile"] = BUILD.SDK_OWNED_SOURCE_PROFILE
            record["sdk_supplier_sha256"] = BUILD.SDK_SOURCE_SUPPLIER_SHA256
            counts = (101, 4557)
            self.production(record)
        record["owned_replacements"], record["staged_files"] = counts
        return record

    def production(self, record):
        at = [row["phase"] for row in record["phases"]].index("version")
        record["phases"].insert(
            at, dict(record["phases"][0], phase="production_core_idle_controls")
        )

    def admitted(self, record):
        BUILD.validate_owned_record(record)

    def valid(self, record):
        BUILD.validate_current_owned_record(record)

    def closed(self, record, check=None):
        self.refused("owned_receipt_refused", lambda: (check or self.valid)(record), CLOSED)


class Profiles(Records):
    def test_every_profile_admits_its_own_record(self):
        for fresh in (True, False):
            BUILD.validate_owned_record(self.record(fresh=fresh))
            for profile in ("current", "live", "sdk"):
                with self.subTest(profile=profile, fresh=fresh):
                    self.valid(self.record(profile, fresh))
            live = self.record("live", fresh)
            self.production(live)
            self.valid(live)

    def test_the_idle_control_phase_belongs_to_the_live_profiles(self):
        current = self.record("current")
        self.production(current)
        self.closed(current)
        sdk = self.record("sdk")
        sdk["phases"] = [r for r in sdk["phases"] if r["phase"] != "production_core_idle_controls"]
        self.closed(sdk)

    def test_each_profile_binds_its_source(self):
        for profile in ("current", "live", "sdk"):
            for key in ("source_profile", "source_factory_sha256"):
                for value in ("x", None):
                    with self.subTest(profile=profile, key=key, value=value):
                        record = self.record(profile)
                        record[key] = value
                        self.closed(record)
        record = self.record("sdk")
        record["sdk_supplier_sha256"] = "0" * 64
        self.closed(record)

    def test_an_unknown_profile_is_refused(self):
        record = self.record()
        self.closed(record, lambda r: BUILD._validate_owned_record(r, object()))

    def test_current_metadata_needs_the_fixed_factory(self):
        with patch.object(BUILD, "SOURCE_FACTORY_SHA256", "0" * 64):
            self.refused("source_identity", lambda: self.valid(self.record("live")))


class Bounds(Records):
    def refused_record(self, record):
        self.closed(record, self.admitted)

    def test_the_phase_list_is_a_list_of_rows(self):
        for change in (
            lambda r: r.update(phases=tuple(r["phases"])),
            lambda r: r["phases"].__setitem__(0, "xcode_version"),
        ):
            record = self.record()
            change(record)
            self.refused_record(record)

    def test_a_phase_may_take_no_time(self):
        record = self.record()
        record["phases"][0]["elapsed_seconds"] = 0
        self.admitted(record)

    def test_the_generated_rows_are_a_list_of_twelve(self):
        record = self.record()
        record["generated_inputs"] = tuple(record["generated_inputs"])
        self.refused_record(record)

    def test_a_generated_name_has_at_most_512_characters(self):
        for length, admitted in ((512, True), (513, False)):
            record = self.record()
            record["generated_inputs"][0]["path"] = "a" * length
            if admitted:
                self.admitted(record)
            else:
                self.refused_record(record)

    def test_a_generated_file_holds_one_byte_to_the_input_bound(self):
        for size, admitted in ((1, True), (2 * 1024 * 1024, True), (0, False), (2097153, False)):
            with self.subTest(size=size):
                record = self.record()
                record["generated_inputs"][0]["bytes"] = size
                if admitted:
                    self.admitted(record)
                else:
                    self.refused_record(record)

    def test_foreign_product_metadata_is_named(self):
        record = self.record()
        record["products"][0]["bytes"] = 0
        self.refused(
            "owned_receipt_refused",
            lambda: self.admitted(record),
            "Owned product metadata differs",
        )


if __name__ == "__main__":
    unittest.main()
