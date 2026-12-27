# tools/diagnostics/native_hs_program_providers/provider_owner_name_mutation_test.py
"""The provider probe loads the process owner under the name its sibling probes use."""

import unittest

import provider_main_mutation_test as base


class OwnerNameTests(unittest.TestCase):
    def test_the_owner_module_is_named_as_the_other_probes_name_it(self):
        command = base.Command()
        command.setUp()
        self.addCleanup(command.doCleanups)
        command.main("--app", "/x.app", "--archive", "/x.zip")
        self.assertEqual(command.ownership.__name__, "native_group_owner")


if __name__ == "__main__":
    unittest.main()
