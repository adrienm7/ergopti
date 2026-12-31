--- tests/unit/ai/ui/menu/backend/test_health_probe_retired_answers.lua

--- ==============================================================================
--- MODULE: LLM Health Probe, answers of retired probes
--- DESCRIPTION:
--- Each menu build asks the local server whether it answers. The answer to a probe
--- retired by a reset or by a newer probe never changes the menu again, whatever
--- was reset or asked since: only the newest probe repaints.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Runs steps over an enabled menu, then lets every probe answer, oldest first.
--- @param steps string[] "build" (which probes) or "reset".
--- @return integer[] repaints The numbers of the probes that repainted the menu.
local function repainting_probes(steps)
	local repaints = {}
	with_root({ state = { llm_enabled = true } }, function(world)
		for _, step in ipairs(steps) do
			if step == "build" then world.build() else world.menu.reset_llm_health_status() end
		end
		local probes = world.calls("http.get")
		local built = world.count("update_menu")
		for number, probe in ipairs(probes) do
			probe[3](200)
			local now = world.count("update_menu")
			if now > built then repaints[#repaints + 1] = number end
			built = now
		end
	end)
	return repaints
end

helpers.describe("LLM health probe: retired answers", function()
	helpers.it("only lets the newest probe repaint", function()
		for _, case in ipairs({
			{ steps = { "build" }, repaints = { 1 } },
			{ steps = { "build", "reset" }, repaints = {} },
			{ steps = { "build", "reset", "build" }, repaints = { 2 } },
			{ steps = { "build", "build", "reset", "build" }, repaints = { 3 } },
			{ steps = { "build", "reset", "build", "reset", "reset", "build" }, repaints = { 3 } },
		}) do
			helpers.assert_eq(repainting_probes(case.steps), case.repaints, table.concat(case.steps, ", "))
		end
	end)
end)
