# tools/ci/runner/ubuntu_apt_slow_mirror_test.py

"""
==============================================================================
MODULE: Ubuntu Acquisition Slow Mirror Tests
DESCRIPTION:
A mirror that serves a few KB/s never stalls, so APT stays on it. On
2026-12-30 (run 52755350586) three attempts of the browser install started on
the same slow mirror and the step ended after 30 minutes. No APT runs here.
==============================================================================
"""

import io
import subprocess
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ubuntu_apt as owner  # noqa: E402
import ubuntu_apt_test as ports  # noqa: E402

AZURE = "http://azure.archive.ubuntu.com/ubuntu/"
ARCHIVE = "https://archive.ubuntu.com/ubuntu/"
SECURITY = "https://security.ubuntu.com/ubuntu/"
MIRRORS = f"{AZURE}\tpriority:1\n{ARCHIVE}\tpriority:2\n{SECURITY}\tpriority:3\n".encode()
MIRRORED = ports.VALID.replace(
    b"http://azure.archive.ubuntu.com/ubuntu/", b"mirror+file:/etc/apt/apt-mirrors.txt"
)
# Every browser install step ends after 30 minutes.
STEP_LIMIT_SECONDS = 30 * 60


def listed(raw):
    """The hosts of a mirror list, in the order APT tries them."""
    rows = [line.split() for line in raw.decode("utf-8").splitlines()]
    return [row[0] for row in sorted(rows, key=lambda row: int(row[1].split(":")[1]))]


class SlowMirror(unittest.TestCase):
    def acquire(self, outcomes, source=MIRRORED, mirrors=MIRRORS):
        """Run the acquisition; each outcome is what one network call meets."""
        seen, pending = [], list(outcomes)

        def execute(argv, *, check, timeout):
            root = Path(argv[2].split("=", 1)[1]).parent
            path = root / "apt-mirrors.txt"
            if path.exists():
                self.assertEqual(path.stat().st_mode & 0o222, 0)
                self.assertEqual(root.stat().st_mode & 0o222, 0)
                self.assertIn(str(path), (root / "ubuntu.sources").read_text(encoding="utf-8"))
            seen.append((path.read_bytes() if path.exists() else None, timeout))
            outcome = pending.pop(0) if pending else None
            if outcome == "slow":
                raise subprocess.TimeoutExpired(argv, timeout)
            if outcome == "refused":
                raise subprocess.CalledProcessError(100, argv)

        with patch.object(owner.sys, "stderr", io.StringIO()):
            ports.acquire_as_root(source, ["x"], execute, keyring=ports.CANONICAL, mirrors=mirrors)
        return seen

    def test_an_attempt_ended_by_its_deadline_puts_the_next_mirror_first(self):
        seen = self.acquire([None, "slow", "slow"])
        self.assertEqual(
            [listed(raw) for raw, _timeout in seen],
            [
                [AZURE, ARCHIVE, SECURITY],
                [AZURE, ARCHIVE, SECURITY],
                [ARCHIVE, SECURITY, AZURE],
                [SECURITY, AZURE, ARCHIVE],
                [SECURITY, AZURE, ARCHIVE],
            ],
        )

    def test_a_mirror_slow_for_the_index_does_not_come_first_for_the_archives(self):
        seen = self.acquire(["slow"])
        self.assertEqual(listed(seen[-1][0]), [ARCHIVE, SECURITY, AZURE])

    def test_a_refused_call_keeps_the_order_of_the_runner(self):
        # APT already moved between the mirrors before it refused.
        seen = self.acquire([None, "refused", "refused"])
        self.assertEqual({raw for raw, _timeout in seen}, {MIRRORS})

    def test_only_the_order_of_the_admitted_mirrors_changes(self):
        for raw in (
            MIRRORS,
            b"# kept by the image\n\n" + MIRRORS,
            f"{SECURITY}\n{ARCHIVE} priority:2\n{AZURE} priority:1\n".encode(),
        ):
            with self.subTest(raw=raw):
                turned = owner.next_mirror_first(raw)
                self.assertEqual(owner.admitted_mirrors(turned), turned)
                self.assertEqual(listed(turned), [ARCHIVE, SECURITY, AZURE])

    def test_mirrors_of_one_priority_turn_in_their_listed_order(self):
        raw = f"{AZURE}\n{ARCHIVE}\n".encode()
        self.assertEqual(listed(owner.next_mirror_first(raw)), [ARCHIVE, AZURE])

    def test_one_mirror_alone_stays_as_the_runner_wrote_it(self):
        raw = f"{AZURE}\n".encode()
        self.assertEqual(owner.next_mirror_first(raw), raw)

    def test_a_foreign_mirror_is_refused_when_the_order_turns(self):
        with self.assertRaisesRegex(ValueError, "^Foreign Ubuntu mirror authority refused$"):
            owner.next_mirror_first(MIRRORS + b"http://foreign.invalid/ubuntu/\n")

    def test_a_source_without_a_mirror_list_is_retried_as_it_is(self):
        seen = self.acquire([None, "slow"], source=ports.VALID, mirrors=None)
        self.assertEqual([raw for raw, _timeout in seen], [None] * 4)

    def test_a_slow_first_mirror_costs_minutes_and_every_attempt_fits_the_step(self):
        bounds = owner.APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS
        self.assertLessEqual(bounds[0], 150)
        self.assertEqual(sorted(bounds), list(bounds))
        self.assertEqual(len(owner.APT_DOWNLOAD_BACKOFF_SECONDS), len(bounds) - 1)
        # The index update and the archive download each retry on their own.
        worst = 2 * (sum(bounds) + sum(owner.APT_DOWNLOAD_BACKOFF_SECONDS))
        self.assertLess(worst, STEP_LIMIT_SECONDS)


if __name__ == "__main__":
    unittest.main()
