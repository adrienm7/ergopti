--- tests/unit/ai/ui/test_ai_parent_opening_outcomes.lua

--- ==============================================================================
--- MODULE: Linux AI Parent Opening Outcomes
--- DESCRIPTION:
--- Drives ai/ui/menu/parent.lua with owners that change while the parent opens
--- and are put back before it closes, with callable stand-ins for the native
--- readers, and reads the tag its error reaches the log under.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.ai.ai_parent_world").world

--- Runs `swap` during the opening's root read and `restore` at the native read after it.
--- @return table|nil row The parent drawn once everything is back in place.
local function drawn_after(w, swap, restore)
	local swapped, restored = false, false
	w.on_get_root = function()
		if not swapped then swapped = true; swap() end
	end
	local enabled = w.llm.is_enabled
	w.llm.is_enabled = function()
		if swapped and not restored then restored = true; restore() end
		return enabled()
	end
	local row = w.run()
	helpers.assert_true(restored, "both changes happened while the parent opened")
	return row
end

--- A reader that is a table answering calls, not the owner's own function.
local function callable(answer)
	return setmetatable({}, { __call = function() return answer end })
end

helpers.describe("AI parent (linux): a renderer that changes while the parent opens", function()
	helpers.it("draws the parent when nothing changed", function()
		helpers.assert_true(drawn_after(world("llm"), function() end, function() end) ~= nil)
		helpers.assert_true(drawn_after(world("llm", true), function() end, function() end) ~= nil)
	end)

	for _, method in ipairs({ "group_row", "build", "render_rows", "template_rows" }) do
		helpers.it("withdraws the parent when " .. method .. " was another one", function()
			local w = world("llm")
			local held = w.renderer[method]
			helpers.assert_nil(drawn_after(w,
				function() w.renderer[method] = function(...) return held(...) end end,
				function() w.renderer[method] = held end))
			helpers.assert_eq(#w.calls, 0)
		end)
	end

	helpers.it("withdraws the parent when the facade answered more than its methods", function()
		local w = world("llm", true)
		helpers.assert_nil(drawn_after(w,
			function() w.meta.__call = function() end end,
			function() w.meta.__call = nil end))
		helpers.assert_eq(#w.calls, 0)
	end)
end)

helpers.describe("AI parent (linux): readers that are no function", function()
	for _, case in ipairs({
		{ name = "engine switch", kind = "llm", set = function(w) w.llm.is_enabled = callable(true) end },
		{ name = "agent mode", kind = "agent", set = function(w) w.settings.get_mode = callable("auto") end },
	}) do
		helpers.it("draws no tick from a callable " .. case.name, function()
			local w = world(case.kind)
			case.set(w)
			helpers.assert_true(w.run() ~= nil)
			local enabled, ready = w.read()
			helpers.assert_nil(enabled)
			helpers.assert_eq(ready, false)
		end)
	end

	helpers.it("is not ready from a callable pause reader", function()
		local w = world("llm")
		w.ctx.is_paused = callable(false)
		helpers.assert_true(w.run() ~= nil)
		local enabled, ready = w.read()
		helpers.assert_eq(enabled, true)
		helpers.assert_eq(ready, false)
	end)
end)

helpers.describe("AI parent (linux): its log", function()
	helpers.it("names itself in the error of an unreadable health", function()
		local Logger = require("core.logger.engine.shim")
		local held, lines = Logger.error, {}
		Logger.error = function(tag, format, ...) lines[#lines + 1] = tag .. ": " .. format:format(...) end
		local ok, failure = pcall(function()
			local w = world("llm")
			w.llm.health_status = function() error("probe down", 0) end
			w.run()
		end)
		Logger.error = held
		if not ok then error(failure, 0) end
		helpers.assert_eq(lines, { "ai.ui.menu.parent: The AI health could not be read: probe down." })
	end)
end)
