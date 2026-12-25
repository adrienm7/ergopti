--- tests/unit/ai/engine/core/test_llm_core_fixture_ports.lua

--- ==============================================================================
--- MODULE: LLM core fixture port contract
--- DESCRIPTION:
--- The core tests run over recorded ports. A recorded method the real module
--- does not have would certify a call that fails on a Mac, so every stubbed
--- name is looked up on the real backends, Keychain, settings and scheduler.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.llm_core_fixture")

helpers.describe("LLM core fixture ports", function()
	helpers.it("offer only methods the real modules have", function()
		helpers.assert_eq(table.concat(Fixture.port_contract(), "\n"), "")
	end)

	helpers.it("leave the module cache as they found it", function()
		local before = {}
		for name, value in pairs(package.loaded) do before[name] = value end
		Fixture.with_core(nil, function() end)
		for name, value in pairs(package.loaded) do
			helpers.assert_true(before[name] == value, name .. " leaked out of the fixture")
		end
		for name in pairs(before) do
			helpers.assert_true(package.loaded[name] ~= nil, name .. " was lost by the fixture")
		end
	end)
end)
