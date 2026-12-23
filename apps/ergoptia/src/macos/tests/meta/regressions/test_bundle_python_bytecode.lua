--- tests/meta/regressions/test_bundle_python_bytecode.lua

--- ==============================================================================
--- MODULE: Regression — no Python bytecode is written into the app bundle
---         (bundle-python-bytecode)
--- DESCRIPTION:
--- The launcher sets PYTHONDONTWRITEBYTECODE for every child, because a
--- `__pycache__` folder written beside the bundled scripts breaks the app's
--- sealed signature (field report 2026-11-05). Isolated mode (`-I`) ignores
--- every PYTHON* variable, so the managed Ollama pull, which loads its sibling
--- modules through importlib, still wrote bytecode into the bundle, and the
--- capture's identity proof, which validates the app's seal, refused the
--- runtime (field report 2026-12-16). Every isolated invocation must also pass
--- `-B`.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("no Python bytecode is written into the app bundle (bundle-python-bytecode)", function()
	helpers.it("passes -B with every isolated interpreter the driver spawns", function()
		local src = helpers.read_driver_source()
		helpers.assert_true(type(src) == "string" and src ~= "", "the driver source must be readable")
		helpers.assert_nil(src:find('"-I"', 1, true), "an isolated interpreter without -B writes bytecode into the bundle")
		local pull = assert(helpers.read_driver_source("managed_ollama_cleanup.py"))
		helpers.assert_true(pull:find('M.PYTHON_FLAGS = "-IB"', 1, true) ~= nil, "the pull runs isolated and without bytecode")
		local uses = select(2, pull:gsub("{ PYTHON_FLAGS, script,", ""))
		helpers.assert_eq(uses, 2, "the pull and its cleanup both run with the flags")
	end)
end)
