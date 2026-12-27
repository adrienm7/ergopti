--- tests/unit/gestures/engine/actions/dispatch/test_cleanup_settles.lua

--- ==============================================================================
--- MODULE: Cleanup settles every owner of a parent
--- DESCRIPTION:
--- A pause closes the parent first, then settles the held click, the search, the
--- sticky modifiers, the lookup and the seven lifecycle children. It answers done
--- only when each of them says so, and names in the log the one that did not.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local eq = helpers.assert_eq

local function throws() error("owner exploded") end

helpers.describe("cleanup settles the lifecycle children", function()
	-- What a child may answer, and whether it is a refusal to pause worth a log line.
	local CASES = {
		{ "refuses to pause", "pause", function(parent, normal) normal(parent); return false end, true },
		{ "answers nothing to pause", "pause", function(parent, normal) normal(parent) end, true },
		{ "raises when paused", "pause", function(parent, normal) normal(parent); throws() end, true },
		{ "still says active", "paused", function() return false end },
		{ "does not say whether it is paused", "paused", function() end },
		{ "raises when asked if paused", "paused", throws },
		{ "still has work pending", "pending", function() return true end },
		{ "does not say whether work is pending", "pending", function() end },
		{ "raises when asked about pending work", "pending", throws },
		-- What is raised may itself look like the settled answer.
		{ "raises yes when asked if paused", "paused", function() error(true) end },
		{ "raises no when asked about pending work", "pending", function() error(false) end },
	}
	for _, id in ipairs(Dispatch.CHILD_IDS) do
		Dispatch.children_it("waits for " .. id, function(world)
			for _, case in ipairs(CASES) do
				local what = id .. " " .. case[1]
				world.begin()
				world.faults[id .. "." .. case[2]] = case[3]
				eq(world.actions.force_cleanup("gestures"), false, what)
				eq(world.logged("error", id, "pause", "gestures"), case[4] and 1 or 0, what)
				eq(world.logged("error"), case[4] and 1 or 0, what)
				for _, sibling in ipairs(Dispatch.CHILD_IDS) do
					eq(world.child_paused[sibling].gestures, true, sibling .. " is paused although " .. what)
				end
				world.faults = {}
				eq(world.actions.force_cleanup("gestures"), true, "a later cleanup settles: " .. what)
				eq(world.actions.resume_after_cleanup("gestures"), true, what)
			end
		end)
	end

	for _, edge in ipairs({ "pause", "paused", "pending" }) do
		for _, id in ipairs({ "native_switcher", "text", "screenshot" }) do
			Dispatch.children_it(id .. " exposes no " .. edge .. " function", function(world)
				local called = 0
				local replacements = {
					{ nil },
					{ setmetatable({}, { __call = function()
						called = called + 1
						return edge ~= "pending"
					end }) },
				}
				for index = 1, 2 do
					-- The owner is already paused: only its missing function can refuse.
					world.child_paused[id].gestures = true
					world.set_edge(id, edge, replacements[index][1])
					eq(world.actions.force_cleanup("gestures"), false)
				end
				eq(called, 0, "only a function is an owner's edge")
				eq(world.logged("error"), 0)
			end)
		end
	end
end)

helpers.describe("cleanup of one parent", function()
	for _, case in ipairs({
		{ "nothing", nil, "gestures" }, { "an empty name", "", "gestures" }, { "a number", 42, "gestures" },
		{ "a shortcut parent", "shortcut_bindings", "shortcut_bindings" },
	}) do
		Dispatch.children_it("settles the right owners for " .. case[1], function(world)
			eq(world.actions.force_cleanup(case[2]), true)
			eq(world.parents, { [case[3]] = true })
			eq(world.calls.click_force_parents, { case[3] })
			eq(world.calls.sticky_clear_parents, { case[3] })
			eq(world.logged("error"), 0, "a settled cleanup reports no error")
			world.parents = {}
			eq(world.actions.resume_after_cleanup(case[2]), true)
			eq(world.parents, { [case[3]] = true })
			eq(world.actions.execute_single("open_config",
				case[3] == "gestures" and "tap_3" or "keyboard__primary_1"), true)
		end)
	end

	Dispatch.children_it("refuses an action asked for while the first owner settles", function(world)
		local during
		package.loaded["gestures.engine.actions_click"].force_cleanup = function()
			during = world.actions.execute_single("open_config", "tap_3")
			return true
		end
		eq(world.actions.execute_single("open_config", "tap_3"), true)
		eq(world.actions.force_cleanup("gestures"), true)
		eq(during, false, "the parent is closed before anything settles")
		eq(#world.calls.open, 1)
	end)
end)

helpers.describe("cleanup of the click, the sticky modifiers and the lookup", function()
	local OWNERS = {
		{ "Click", "gestures.engine.actions_click", "force_cleanup" },
		{ "Sticky", "gestures.engine.sticky_modifiers", "clear" },
		{ "Lookup", "platform.input.synthetic_input", "discard_mouse_event" },
	}
	for _, owner in ipairs(OWNERS) do
		for _, case in ipairs({ { "refuses", function() return false end }, { "raises", throws } }) do
			Dispatch.children_it(owner[1] .. " " .. case[1], function(world)
				local module = package.loaded[owner[2]]
				local healthy = module[owner[3]]
				-- A lookup whose release event could not be built still owns its press.
				module[owner[3]] = function() return false end
				eq(world.actions.trigger_lookup("gestures"), false)
				module[owner[3]] = case[2]
				world.logs = {}
				eq(world.actions.force_cleanup("gestures"), false)
				eq(world.logged("error", owner[1] .. " cleanup raised", "owner exploded"),
					case[1] == "raises" and 1 or 0)
				eq(world.logged("error"), case[1] == "raises" and 1 or 0)
				for _, sibling in ipairs(Dispatch.CHILD_IDS) do
					eq(world.child_paused[sibling].gestures, true, sibling .. " is paused all the same")
				end
				module[owner[3]] = healthy
				eq(world.actions.force_cleanup("gestures"), true)
			end, { down_construct_mode = "built", up_construct_mode = "false" })
		end
	end
end)

helpers.describe("cleanup of a search", function()
	--- Starts a search that waits for its copied selection.
	local function search(world)
		world.actions.init({ ga = {}, action_params = { tap_3__search_web = "https://search.example/?q=%s" } })
		return world.actions.execute_single("search_web", "tap_3")
	end

	Dispatch.children_it("is not done while the clipboard boundary is active", function(world)
		eq(search(world), false)
		eq(world.calls.search_cleanup_results, { false })
		eq(world.logged("error", "Search cleanup raised"), 0)
		eq(world.actions.force_cleanup("gestures"), true)
		eq(world.calls.clipboard_text(), "original")
	end, { search_reenter = "clear" })

	Dispatch.children_it("says when it raised", function(world)
		eq(search(world), true)
		local timer = world.calls.hs.timer
		world.calls.controls.search_restore_mode = "false"
		world.calls.hs.timer = nil
		eq(world.actions.force_cleanup("gestures"), false)
		eq(world.logged("error", "Search cleanup raised"), 1)
		world.calls.hs.timer = timer
		world.calls.controls.search_restore_mode = nil
		eq(world.actions.force_cleanup("gestures"), true)
		eq(world.calls.clipboard_text(), "original")
	end)
end)

helpers.describe("cleanup without its shared owners", function()
	for _, module in ipairs({ "text", "system_mouse", "apps", "system_pixel" }) do
		local name = "shortcuts.engine.actions." .. module
		for _, case in ipairs({ { "cannot be loaded" }, { "is not a table", "broken owner" } }) do
			Dispatch.children_it(module .. " " .. case[1], function(world)
				local healthy = package.loaded[name]
				package.loaded[name] = case[2]
				local saved_preload = package.preload[name]
				package.preload[name] = function() error("missing " .. module) end
				local settled = world.actions.force_cleanup("gestures")
				local resumed = world.actions.resume_after_cleanup("gestures")
				package.preload[name], package.loaded[name] = saved_preload, healthy
				eq(settled, false)
				eq(resumed, false)
				eq(world.trace, {}, "no owner is touched when one of them is unknown")
				eq(world.logged("error", case[2] or ("missing " .. module)), 2)
				eq(world.logged("error"), 2)
				eq(world.actions.execute_single("open_config", "tap_3"), false, "the parent stays closed")
			end)
		end
	end
end)
