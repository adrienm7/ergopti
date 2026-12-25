"""The folder itself is not the name of a file inside it.

Root cause encoded: "." has no path part, so the check for dot parts never saw it.
"""

from pathlib import Path
import sys
import unittest

ADAPTERS = Path(__file__).resolve().parents[4] / "src" / "common" / "adapters" / "python"
sys.path.insert(0, str(ADAPTERS))
import managed_ollama_runtime as runtime  # noqa: E402

sys.path.remove(str(ADAPTERS))


class DotNameTests(unittest.TestCase):
    def test_a_dot_is_refused_as_a_relative_name(self):
        with self.assertRaisesRegex(runtime.RuntimeRefusal, "metadata"):
            runtime.relative_name(".")


if __name__ == "__main__":
    unittest.main()
