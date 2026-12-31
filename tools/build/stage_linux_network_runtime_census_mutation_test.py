# tools/build/stage_linux_network_runtime_census_mutation_test.py
"""What the command owner's process census sees on a live Linux host."""

import os
import signal
import subprocess
import time
import unittest

from stage_linux_network_runtime_mutation_support import PYTHON, STAGER, Base

LATE_REFUSAL = "Native packaging command deadline or cancellation refused."

# A leader whose main thread has exited while another thread keeps running.
HEADLESS = (
    "import ctypes, threading, time\n"
    "threading.Thread(target=time.sleep, args=(20,)).start()\n"
    "ctypes.CDLL(None).pthread_exit(None)\n"
)


class Census(Base):
    def test_a_process_that_exits_while_being_read_is_left_out(self):
        child = subprocess.Popen([PYTHON, "-c", "import time; time.sleep(20)"])
        self.addCleanup(child.wait)
        self.addCleanup(child.kill)
        real = STAGER.process_fact

        def vanishing(pid):
            # Reading the stat file of a reaped process answers ESRCH.
            if pid == child.pid:
                raise ProcessLookupError(3, "No such process")
            return real(pid)

        self.patch("process_fact", vanishing)
        census = STAGER.process_census()
        self.assertNotIn(child.pid, census)
        self.assertIn(os.getpid(), census)

    def test_a_leader_without_its_main_thread_is_still_a_live_member(self):
        child = subprocess.Popen([PYTHON, "-c", HEADLESS], start_new_session=True)
        self.addCleanup(child.wait)
        self.addCleanup(os.killpg, child.pid, signal.SIGKILL)
        deadline = time.monotonic() + 10
        while STAGER.process_fact(child.pid)["state"] != "Z":
            self.assertLess(time.monotonic(), deadline, "the main thread never exited")
            time.sleep(0.02)
        self.assertEqual(STAGER.group_live_members(child.pid), [child.pid])

    def test_a_leader_reaped_before_its_threads_are_counted_has_none(self):
        child = subprocess.Popen([PYTHON, "-c", ""])
        child.wait()
        self.assertIs(STAGER.has_running_threads(child.pid), False)
        self.assertIs(
            STAGER.has_running_threads(os.getpid()), len(os.listdir("/proc/self/task")) > 1
        )

    def test_a_headless_command_is_killed_at_its_deadline(self):
        started = time.monotonic()
        self.refused(LATE_REFUSAL, STAGER.run, [PYTHON, "-c", HEADLESS], budget_seconds=2)
        self.assertLess(time.monotonic() - started, 12)


if __name__ == "__main__":
    unittest.main()
