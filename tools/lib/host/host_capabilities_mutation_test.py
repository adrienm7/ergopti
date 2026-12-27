# tools/lib/host/host_capabilities_mutation_test.py

"""
==============================================================================
MODULE: Host Capability Probe Mutation Tests
DESCRIPTION:
Behavioral controls of the symlink probe: the host is stubbed, so
the local-Windows refusal is exercised on every OS without real privileges.
==============================================================================
"""

from __future__ import annotations

import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import host_capabilities as owner  # noqa: E402


def refusal(winerror):
    error = OSError("Constructed symlink refusal")
    if winerror is not None:
        error.winerror = winerror
    return error


class LocalWindowsHost(unittest.TestCase):
    def test_only_a_windows_machine_outside_github_actions_is_local(self):
        for platform, actions, expected in (
            ("win32", None, True),
            ("win32", "false", True),
            ("win32", "true", False),
            ("linux", None, False),
            ("darwin", "false", False),
        ):
            environment = {} if actions is None else {"GITHUB_ACTIONS": actions}
            with (
                self.subTest(platform=platform, actions=actions),
                patch.object(owner.sys, "platform", platform),
                patch.dict(os.environ, environment, clear=True),
            ):
                self.assertIs(owner.is_local_windows_host(), expected)


class SymlinkProbe(unittest.TestCase):
    def setUp(self):
        patcher = patch.object(owner, "_symlink_probe", None)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_a_working_link_is_probed_once_in_a_removed_private_directory(self):
        links = []

        def symlink(target, link):
            self.assertEqual(Path(target).read_bytes(), b"")
            self.assertEqual(Path(link).parent, Path(target).parent)
            self.assertTrue(Path(target).parent.name.startswith("ergopti-symlink-probe-"))
            self.assertNotEqual(Path(link), Path(target))
            links.append((Path(target), Path(link)))

        with patch.object(owner.os, "symlink", symlink):
            self.assertIs(owner.can_create_symlinks(), True)
            self.assertIs(owner.can_create_symlinks(), True)
        self.assertEqual(len(links), 1)
        self.assertFalse(links[0][0].parent.exists())
        try:
            owner.require_symlinks()
        except unittest.SkipTest:
            # A skip would leave this case green.
            self.fail("a host that links must run its symlink cases")

    def test_the_local_windows_privilege_refusal_is_remembered_and_skips(self):
        attempts = []

        def symlink(target, link):
            attempts.append(link)
            raise refusal(1314)

        with (
            patch.object(owner, "is_local_windows_host", return_value=True),
            patch.object(owner.os, "symlink", symlink),
        ):
            self.assertIs(owner.can_create_symlinks(), False)
            self.assertIs(owner.can_create_symlinks(), False)
            with self.assertRaises(unittest.SkipTest) as caught:
                owner.require_symlinks()
        self.assertEqual(len(attempts), 1)
        self.assertEqual(
            str(caught.exception),
            "not executed: this Windows account lacks the symlink privilege (WinError 1314); "
            "enable Developer Mode to run it here; hosted CI lanes execute it",
        )

    def test_any_other_refusal_propagates(self):
        for local, winerror in ((False, 1314), (True, 5), (True, None), (False, None)):
            error = refusal(winerror)
            with (
                self.subTest(local=local, winerror=winerror),
                patch.object(owner, "_symlink_probe", None),
                patch.object(owner, "is_local_windows_host", return_value=local),
                patch.object(owner.os, "symlink", side_effect=error),
            ):
                # Not require_symlinks: a wrongly swallowed refusal would raise
                # SkipTest there and leave this case green.
                with self.assertRaises(OSError) as caught:
                    owner.can_create_symlinks()
                self.assertIs(caught.exception, error)


if __name__ == "__main__":
    unittest.main()
