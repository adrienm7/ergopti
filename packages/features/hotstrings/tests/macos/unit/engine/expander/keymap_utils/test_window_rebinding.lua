--- tests/unit/hotstrings/engine/expander/keymap_utils/test_window_rebinding.lua

--- ==============================================================================
--- MODULE: Keymap Window Rebinding Tests
--- DESCRIPTION:
--- The native watchers bind to the focused application and window, move when
--- those change, and leave nothing half started.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_window_fixture")

local function count(world, kind)
	local total = 0
	for _, handle in ipairs(world.watchers) do
		if handle.kind == kind then total = total + 1 end
	end
	return total
end

local function running(world)
	local total = 0
	for _, handle in ipairs(world.watchers) do
		if handle.running then total = total + 1 end
	end
	return total
end

local function reprobe(utils, world)
	utils.ignored_window_rules_changed()
	Fixture.refresh(world)
	Fixture.refresh(world)
end

local function ready(utils)
	return select(2, utils.text_automation_state()) ~= "unclassified"
end

helpers.describe("keymap window: watcher binding", function()
	helpers.it("watches the events the system names", function()
		local _, world = Fixture.classified()
		helpers.assert_eq(world.latest.focus.events, { "Focused!" })
		helpers.assert_eq(world.latest.title.events, { "Titled!" })
		helpers.assert_eq(running(world), 4)
	end)

	helpers.it("falls back to the documented event names", function()
		local _, world = Fixture.classified(nil, nil, function(world)
			world.uielement = nil
			_G.hs.uielement = nil
		end)
		helpers.assert_eq(world.latest.focus.events, { "AXFocusedWindowChanged" })
		helpers.assert_eq(world.latest.title.events, { "AXTitleChanged" })
	end)

	helpers.it("reuses its watchers for the same window", function()
		local utils, world = Fixture.classified()
		reprobe(utils, world)
		helpers.assert_eq(#world.watchers, 4)
		helpers.assert_eq(running(world), 4)
	end)

	helpers.it("moves only the title watcher to another window", function()
		local utils, world = Fixture.classified()
		world.window_id = 8
		reprobe(utils, world)
		helpers.assert_eq({ count(world, "title"), count(world, "focus"), count(world, "secure") }, { 2, 1, 1 })
		helpers.assert_eq(running(world), 4)
	end)

	helpers.it("moves every contextual watcher to another application", function()
		local utils, world = Fixture.classified()
		world.pid, world.window_id = 42, 8
		reprobe(utils, world)
		helpers.assert_eq({ count(world, "app"), count(world, "title"), count(world, "focus"),
			count(world, "secure") }, { 1, 2, 2, 2 })
		helpers.assert_eq(running(world), 4)
	end)

	helpers.it("drops the title watcher on an own window", function()
		local utils, world = Fixture.classified()
		world.app_name = "Hammerspoon"
		reprobe(utils, world)
		helpers.assert_eq(world.latest.title.running, false)
		helpers.assert_eq(running(world), 3)
		helpers.assert_eq(Fixture.ignored(utils), true)
	end)

	helpers.it("ignores the callbacks of a replaced watcher", function()
		local utils, world = Fixture.classified()
		local old = { focus = world.latest.focus, title = world.latest.title }
		world.pid, world.window_id = 42, 8
		reprobe(utils, world)
		local activity = utils.ignored_window_activity()
		old.focus.callback()
		old.title.callback()
		helpers.assert_eq(utils.ignored_window_activity(), activity)
	end)
end)

local refusals = {
	app = "application watcher setup failed", focus = "focused-window watcher setup failed",
	title = "title watcher setup failed",
}
local details = {
	app = "application watcher", focus = "focused-window watcher", title = "title watcher",
}

helpers.describe("keymap window: a watcher that fails to start", function()
	for kind, message in pairs(refusals) do
		for label, refusal in pairs({
			absent = { new = "nil" }, raising = { new = "throw" },
			["not starting"] = { start = "false" }, ["failing to start"] = { start = "throw" },
		}) do
			helpers.it("retries an " .. kind .. " watcher that was " .. label, function()
				local utils, world = Fixture.classified(nil, nil, function(world) world.watch[kind] = refusal end)
				helpers.assert_eq(ready(utils), false)
				helpers.assert_true(Fixture.logged(world, "warn: ", message), details[kind])
				for _, handle in ipairs(world.watchers) do
					if handle.kind == kind then
						helpers.assert_eq(handle.running, false)
						handle.callback("Other", "activated")
					end
				end
				helpers.assert_eq(utils.ignored_window_activity().invalidations, {})
				world.watch[kind] = nil
				reprobe(utils, world)
				helpers.assert_true(ready(utils))
				helpers.assert_eq(running(world), 4)
			end)
		end

		helpers.it("never trusts an " .. kind .. " watcher it could not roll back", function()
			local utils, world = Fixture.classified(nil, nil, function(world)
				world.watch[kind] = { start = "false", stop = "false" }
			end)
			local made = count(world, kind)
			world.watch[kind] = nil
			utils.ignored_window_rules_changed()
			Fixture.refresh(world)
			Fixture.refresh(world)
			helpers.assert_eq(ready(utils), false)
			helpers.assert_eq(count(world, kind), made)
		end)
	end

end)

helpers.describe("keymap window: a watcher refusal elsewhere", function()
	helpers.it("retries a refused secure-field watcher", function()
		local utils, world = Fixture.classified(nil, nil, function(world) world.watch.secure = { new = true } end)
		helpers.assert_eq(ready(utils), false)
		helpers.assert_true(Fixture.logged(world, "warn: ", "watcher setup failed", "secure watcher refused"))
		world.watch.secure = nil
		reprobe(utils, world)
		helpers.assert_true(ready(utils))
	end)

	helpers.it("never trusts a secure-field watcher left owing cleanup", function()
		local utils, world = Fixture.classified(nil, nil, function(world)
			world.watch.secure = { uncommitted = true }
		end)
		helpers.assert_true(Fixture.logged(world, "warn: ", "cleanup remains pending", "cleanup owed"))
		world.watch.secure = nil
		reprobe(utils, world)
		helpers.assert_eq(ready(utils), false)
		helpers.assert_eq(count(world, "secure"), 1)
	end)

	for _, kind in ipairs({ "secure", "title", "focus" }) do
		for _, mode in ipairs({ "false", "throw" }) do
			helpers.it("classifies nothing while the old " .. kind .. " watcher stop answers " .. mode, function()
				local utils, world = Fixture.classified()
				world.watch[kind] = { stop = mode }
				world.pid, world.window_id = 42, 8
				reprobe(utils, world)
				helpers.assert_eq(ready(utils), false)
				helpers.assert_eq(count(world, kind), 1)
				helpers.assert_true(Fixture.logged(world, "error: ", "watcher stop failed",
					mode == "throw" and "refused by macOS" or "false"))
				world.watch[kind] = nil
				reprobe(utils, world)
				helpers.assert_true(ready(utils))
				helpers.assert_eq(count(world, kind), 2)
			end)
		end
	end

	helpers.it("classifies nothing when an own window cannot drop its title watcher", function()
		local utils, world = Fixture.classified()
		world.watch.title, world.app_name = { stop = "false" }, "Hammerspoon"
		reprobe(utils, world)
		helpers.assert_eq(ready(utils), false)
		helpers.assert_true(Fixture.logged(world, "error: ", "Ignored-window title watcher stop failed"))
	end)
end)
