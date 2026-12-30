--- tests/unit/gestures/engine/parameters/test_program_parameter_vectors.lua

--- ==============================================================================
--- MODULE: Program parameter replays the shared vectors (macOS)
--- DESCRIPTION:
--- Replays _shared/tests/corpus/action_parameters/program_vectors.json, which the
--- Linux and Windows suites replay too, on the parser the « run a program » action
--- and the Apple Shortcuts one read their stored value through.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.apps.program_parameter_contract")(helpers,
	helpers.shared("tests/corpus/action_parameters/program_vectors.json"))
