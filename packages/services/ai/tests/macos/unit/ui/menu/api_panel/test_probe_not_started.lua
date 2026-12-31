--- tests/unit/ai/ui/menu/api_panel/test_probe_not_started.lua

--- ==============================================================================
--- MODULE: API Probes That Do Not Start
--- DESCRIPTION:
--- What the Test rows log and tell when their probe is refused or raises. A
--- refused probe answers its own failure callback; a raised one never does, so
--- the panel tells the user itself.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local row, logged = world_lib.row, world_lib.logged
local TEST = "menu.llm.api_test_entry"

local function two()
	return { entries = { E("a", "openai", "m-a"), E("b", "anth", "m-b") }, active = "a" }
end

local function jevs()
	return { entries = { E("a", "openai", "m-a"), E("j", "jev", "jm") }, active = "a" }
end

local J = "jev/jm"

helpers.describe("API probe that does not start", function()
	helpers.it("reports a probe of the active entry that is not sent or raises", function()
		for _, fault in ipairs({ "refused", "raised" }) do
			world_lib.run(two(), function(w)
				if fault == "refused" then w.test_dispatched = false else w.test_raises = true end
				helpers.assert_eq(row(world_lib.build(w), TEST).action(), false)
				helpers.assert_true(logged(w, "error"):find("API test dispatch failed", 1, true) ~= nil)
				helpers.assert_eq(w.notices, fault == "raised" and { { title = "menu.llm.api_unreachable_title",
					body = "openai/m-a is unreachable", level = "error" } } or {})
			end)
		end
	end)

	helpers.it("reports a probe of a System 1-only entry that is not sent or raises", function()
		for _, fault in ipairs({ "refused", "raised" }) do
			world_lib.run(jevs(), function(w)
				if fault == "refused" then w.test_dispatched = false else w.test_raises = true end
				helpers.assert_eq(row(world_lib.build(w), TEST .. " (").action(), false)
				helpers.assert_true(logged(w, "error"):find("API test dispatch failed", 1, true) ~= nil)
				helpers.assert_eq(w.notices, fault == "raised" and { { title = "menu.llm.api_unreachable_title",
					body = J .. " is unreachable", level = "error" } } or {})
			end)
		end
	end)
end)
