# tools/diagnostics/macos/processes/tests/macos_pty_process_group_native_swallowed_signal_test.py
"""A wrapper that signals a zombie-only group fails, even if it hides the refusal."""

import unittest

import macos_pty_process_group_native_mutation_test as base

ATTEMPT = """try:
    os.killpg(proc.pid, signal.SIGTERM)
except Exception:
    pass
code = proc.wait()"""


class SwallowedSignalTests(unittest.TestCase):
    def test_a_swallowed_signal_attempt_fails_the_zombie_row(self):
        rows = base.ReceivingRows()
        rows.setUp()
        self.addCleanup(rows.doCleanups)
        wrapper = base.ZOMBIE.replace("code = proc.wait()", ATTEMPT)
        self.assertNotEqual(wrapper, base.ZOMBIE)
        with self.assertRaisesRegex(RuntimeError, "required no real signal"):
            rows.receive("zombie", wrapper=wrapper)
        attempts = [
            event
            for event in rows.observations()["events"]
            if event["kind"] == "signal" and event["signal"] != 0
        ]
        # The evidence names the group and records that no system call was made.
        self.assertEqual(
            [(set(event), event["errno"]) for event in attempts],
            [({"kind", "group_id", "signal", "errno"}, None)],
        )


if __name__ == "__main__":
    unittest.main()
