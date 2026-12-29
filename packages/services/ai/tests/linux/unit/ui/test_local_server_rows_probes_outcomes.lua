--- tests/unit/ai/ui/test_local_server_rows_probes_outcomes.lua

--- ==============================================================================
--- MODULE: Local Server Rows Probe Outcomes
--- DESCRIPTION:
--- Drives ai/ui/menu/local_server_rows.lua with a page probe that changes its
--- answer from one read to the next and an AI switch that is no function, and
--- reads the tag its warnings reach the log under.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.ui.local_server_rows_world").with_world

--- A page probe refusing exactly its n-th read.
local function refusing(nth)
	local reads = 0
	return function()
		reads = reads + 1
		return reads ~= nth
	end
end

helpers.describe("local server rows: a page retired for one read", function()
	helpers.it("sweeps stale verdicts for a page that stays current", function()
		with_world(function(world)
			world.stale = true
			world.context.page_current = refusing(0)
			world.page()
			helpers.assert_eq(#world.rescans, 1)
		end)
	end)

	for nth, moment in ipairs({ "before the pause is read", "after the pause was read", "after the scope was read" }) do
		helpers.it("sweeps nothing when the page is gone " .. moment, function()
			with_world(function(world)
				world.stale = true
				world.context.page_current = refusing(nth)
				world.page()
				helpers.assert_eq(#world.rescans, 0)
			end)
		end)
	end

	helpers.it("asks a retired page nothing more, whatever the pause owner brings back", function()
		with_world(function(world)
			local reads, current = 0, false
			world.stale = true
			world.context.page_current = function() return current end
			world.context.is_paused = function() reads, current = reads + 1, true; return false end
			helpers.assert_nil(world.page().tool("rescan"))
			helpers.assert_eq(reads, 0)
			helpers.assert_eq(#world.rescans, 0)
		end)
	end)
end)

helpers.describe("local server rows: an AI switch that is no function", function()
	helpers.it("leaves the rows inert and sweeps nothing", function()
		with_world(function(world)
			world.stale = true
			world.llm.is_enabled = setmetatable({}, { __call = function() return true end })
			local page = world.page()
			helpers.assert_nil(page.tool("rescan"))
			helpers.assert_nil(page.rows[1].run)
			helpers.assert_eq(#world.rescans, 0)
		end)
	end)
end)

helpers.describe("local server rows: its log", function()
	helpers.it("names itself in the warning of a rescan refused while paused", function()
		with_world(function(world)
			local lines = {}
			package.loaded["core.logger.engine.shim"].warn = function(tag, text) lines[#lines + 1] = tag .. ": " .. text end
			world.paused = true
			world.page().tool("rescan").run()
			helpers.assert_eq(lines,
				{ "ai.ui.menu.local_server_rows: The local server rescan was refused while paused." })
		end)
	end)
end)
