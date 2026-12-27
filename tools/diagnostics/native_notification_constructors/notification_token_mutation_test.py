#!/usr/bin/env python3
# tools/diagnostics/native_notification_constructors/notification_token_mutation_test.py
"""Keep the constructor probe's metadata token short-lived."""

import sys
import unittest

import run_native as subject
import notification_probe_mutation_test as flow


class Token(unittest.TestCase):
    def test_the_token_is_dropped_before_the_application_is_verified(self):
        held = []
        probe = flow.Probe("main")
        probe.setUp()
        self.addCleanup(probe.doCleanups)
        inventory = probe.inventory

        def looking():
            built = inventory()
            verify = built.verify_archive

            def verify_and_look(archive, asset):
                frame = sys._getframe()
                while frame.f_code is not subject.main.__code__:
                    frame = frame.f_back
                held.extend(k for k, value in frame.f_locals.items() if value == "secret-tok")
                verify(archive, asset)

            built.verify_archive = verify_and_look
            return built

        probe.inventory = looking
        probe.main(token="secret-tok")
        self.assertTrue(probe.of("zip"))
        self.assertEqual(held, [])


if __name__ == "__main__":
    unittest.main()
