# tools/diagnostics/macos/hammerspoon/tests/hs_script_scope_probe_summary_mutation_test.py
"""Hold the Script summary to the process identity it admits."""

import unittest

from hs_script_scope_probe_mutation_test import Case, identity, summary
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import hs_script_scope_probe as probe


class SummaryIdentity(Case):
    def test_a_foreign_process_identity_is_refused_even_with_a_good_measurement(self):
        for field, value in (
            ("schema_version", 2),
            ("contract", "other"),
            ("bundle_id", "foreign"),
            ("version", "0.0.0"),
        ):
            observed = identity("boot", phase="ready")
            observed[field] = value
            with self.subTest(field=field):
                self.refused(
                    f"The native script identity differs: {field}$",
                    lambda item=observed: probe.require_summary(
                        summary(identity=item), "/opt/native/engine", "native.bundle", "boot", "q"
                    ),
                )


if __name__ == "__main__":
    unittest.main()
