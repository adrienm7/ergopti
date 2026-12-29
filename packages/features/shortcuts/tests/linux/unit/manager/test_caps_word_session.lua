--- tests/unit/shortcuts/manager/test_caps_word_session.lua

--- ==============================================================================
--- MODULE: CapsWord Session (Linux shortcuts)
--- DESCRIPTION:
--- A session locks CapsLock on the desktop, unlocks it when it ends, and ends on
--- its own once the configured delay passes without a keystroke.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")

local KEY_CAPSLOCK = 58

--- Switches CapsWord on with an idle delay in seconds (0 = never).
local function started(world, manager, idle)
	world.policy = Fixture.compile(world.auto_off, { idle = idle or 0 })
	helpers.assert_eq(manager.toggle_caps_word(), true)
end

local function with_session(body)
	Fixture.with(nil, body)
end

helpers.describe("shortcuts manager: CapsWord on and off", function()
	helpers.it("locks CapsLock and unlocks it, and says so", function()
		with_session(function(world, manager)
			started(world, manager)
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(world.hook.held, true)
			helpers.assert_eq(world.refreshes, 1)
			helpers.assert_true(world.logged("info", "CapsWord: ON (idle delay never)."))
			helpers.assert_eq(world.deferred, {})
			helpers.assert_eq(manager.toggle_caps_word(), true)
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_eq(world.hook.releases, 1)
			helpers.assert_true(world.logged("info", "CapsWord: OFF (switched off)."))
			helpers.assert_eq(world.records, { { app = "editor", key = "caps_word" },
				{ app = "editor", key = "caps_word" } })
		end)
	end)

	helpers.it("is the action of its catalogue id", function()
		with_session(function(_, manager)
			helpers.assert_eq(manager.action_handlers()["caps_word"](), true)
			helpers.assert_eq(manager.is_caps_word_active(), true)
		end)
	end)

	helpers.it("presses CapsLock on the daemon's device", function()
		with_session(function(world, manager)
			started(world, manager)
			helpers.assert_eq(world.hook.emit(), true)
			helpers.assert_eq(world.codes[1], { mods = {}, codes = { KEY_CAPSLOCK }, label = "CapsWord CapsLock" })
		end)
	end)

	for name, broken in pairs({
		["raise"] = function(world) world.policy_error = "bad delay" end,
		["answer no policy"] = function(world) world.policy = nil end,
	}) do
		helpers.it("stays off when the settings " .. name, function()
			with_session(function(world, manager)
				broken(world)
				helpers.assert_eq(manager.toggle_caps_word(), false)
				helpers.assert_eq(manager.is_caps_word_active(), false)
				helpers.assert_eq(world.hook.locks, 0)
				helpers.assert_true(world.logged("error", "CapsWord refused: its auto-off settings do not compile"))
			end)
		end)
	end

	helpers.it("stays off when CapsLock cannot be locked", function()
		with_session(function(world, manager)
			world.hook.refuse = "no captured keyboard"
			helpers.assert_eq(manager.toggle_caps_word(), false)
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_true(world.logged("error", "CapsLock could not be locked: no captured keyboard."))
		end)
	end)
end)

helpers.describe("shortcuts manager: CapsWord ending", function()
	helpers.it("ends without unlocking again when the hook drops the hold", function()
		with_session(function(world, manager)
			started(world, manager)
			world.hook.lose("CapsLock pressed")
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_eq(world.hook.releases, 0)
			helpers.assert_true(world.logged("info", "CapsWord: OFF (CapsLock pressed)."))
		end)
	end)

	helpers.it("ignores the loss of an earlier session's hold", function()
		with_session(function(world, manager)
			started(world, manager)
			local stale = world.hook.on_lost
			manager.toggle_caps_word()
			stale("late")
			helpers.assert_true(not world.logged("info", "CapsWord: OFF (late)."))
			started(world, manager)
			stale("late")
			helpers.assert_eq(manager.is_caps_word_active(), true)
		end)
	end)

	helpers.it("is canceled with its reason, and canceling when off does nothing", function()
		with_session(function(world, manager)
			manager.cancel_caps_word("script paused")
			helpers.assert_eq(world.hook.releases, 0)
			helpers.assert_true(not world.logged("info", "CapsWord: OFF"))
			started(world, manager)
			manager.cancel_caps_word("script paused")
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_true(world.logged("info", "CapsWord: OFF (script paused)."))
		end)
	end)

	helpers.it("ends when the shortcuts are re-initialized or switched off", function()
		with_session(function(world, manager)
			started(world, manager)
			manager.init({ persist = false, enabled = true, capture_text_owner = world.owner })
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_eq(world.hook.releases, 1)
			started(world, manager)
			manager.set_enabled(true)
			helpers.assert_eq(manager.is_caps_word_active(), true)
			manager.set_enabled(false)
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_eq(world.hook.releases, 2)
		end)
	end)

	helpers.it("is refused while the configuration is held, even by the metrics", function()
		Fixture.with_config(nil, function(path)
			Fixture.with({ init = { persist = true, config_path = path } }, function(world, manager)
				local owner = {}
				world.on_record = function() manager.acquire_configuration(owner) end
				helpers.assert_eq(manager.toggle_caps_word(), false)
				helpers.assert_eq(world.hook.locks, 0)
				world.on_record = nil
				helpers.assert_eq(manager.toggle_caps_word(), false)
				helpers.assert_eq(#world.records, 1)
				helpers.assert_eq(world.hook.locks, 0)
			end)
		end)
	end)
end)

helpers.describe("shortcuts manager: CapsWord idle delay", function()
	helpers.it("ends after the delay without a keystroke", function()
		with_session(function(world, manager)
			started(world, manager, 2)
			helpers.assert_true(world.logged("info", "CapsWord: ON (idle delay 2000 ms)."))
			helpers.assert_eq(world.deferred[1].delay, 2000)
			world.now = world.now + 2000
			world.deferred[1].fn()
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_eq(world.hook.releases, 1)
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_true(world.logged("info", "OFF (no keystroke for the configured delay)."))
		end)
	end)

	helpers.it("waits again for the time still left, less the clock's resolution", function()
		with_session(function(world, manager)
			world.resolution = 10
			started(world, manager, 2)
			world.now = world.now + 2005
			world.deferred[1].fn()
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(world.deferred[2].delay, 5)
			world.now = world.now + 5
			world.deferred[2].fn()
			helpers.assert_eq(manager.is_caps_word_active(), false)
		end)
	end)

	helpers.it("counts the delay from the last keystroke", function()
		with_session(function(world, manager)
			started(world, manager, 2)
			world.now = world.now + 1500
			manager.caps_word_observe_text("a")
			world.now = world.now + 500
			world.deferred[1].fn()
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(world.deferred[2].delay, 1500)
		end)
	end)

	helpers.it("ends on the first keystroke that comes after the delay", function()
		with_session(function(world, manager)
			world.resolution = 10
			started(world, manager, 2)
			world.now = world.now + 2005
			helpers.assert_eq(manager.caps_word_observe_text("a"), false)
			helpers.assert_eq(manager.is_caps_word_active(), true)
			world.now = world.now + 2010
			helpers.assert_eq(manager.caps_word_observe_control("left"), false)
			helpers.assert_eq(manager.is_caps_word_active(), false)
			helpers.assert_true(world.logged("info", "OFF (no keystroke for the configured delay)."))
		end)
	end)
end)

helpers.describe("shortcuts manager: CapsWord idle checks", function()
	helpers.it("the check of an ended or earlier session does nothing", function()
		with_session(function(world, manager)
			started(world, manager, 2)
			manager.toggle_caps_word()
			world.now = world.now + 5000
			world.deferred[1].fn()
			helpers.assert_eq(world.hook.releases, 1)
			started(world, manager, 2)
			world.now = world.now + 5000
			world.deferred[1].fn()
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(#world.deferred, 2)
		end)
	end)

	helpers.it("says when the check cannot be queued", function()
		with_session(function(world, manager)
			started(world, manager, 2)
			helpers.assert_true(not world.logged("error", "idle check could not be queued"))
			manager.toggle_caps_word()
			world.defer_ok = false
			started(world, manager, 2)
			helpers.assert_true(world.logged("error", "idle check could not be queued"))
		end)
	end)
end)

helpers.describe("shortcuts manager: CapsWord settings changed mid-session", function()
	local function publish(world, manager, idle)
		manager.caps_word_policy_published(Fixture.compile(world.auto_off, { idle = idle, terminators = { "comma" } }))
	end

	helpers.it("counts a new delay from the last keystroke and drops the old check", function()
		with_session(function(world, manager)
			started(world, manager, 1)
			world.now = world.now + 500
			publish(world, manager, 3)
			helpers.assert_eq(world.deferred[2].delay, 2500)
			helpers.assert_true(world.logged("info", "follows the new settings (idle delay 3000 ms)."))
			world.now = world.now + 600
			world.deferred[1].fn()
			helpers.assert_eq(manager.is_caps_word_active(), true)
			helpers.assert_eq(#world.deferred, 2)
			helpers.assert_eq(manager.caps_word_observe_text(","), true)
		end)
	end)

	helpers.it("checks at once a delay already passed", function()
		with_session(function(world, manager)
			started(world, manager, 10)
			world.now = world.now + 5000
			publish(world, manager, 2)
			helpers.assert_eq(world.deferred[2].delay, 0)
		end)
	end)

	helpers.it("drops the delay when it is now never", function()
		with_session(function(world, manager)
			started(world, manager, 1)
			publish(world, manager, 0)
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_true(world.logged("info", "follows the new settings (idle delay never)."))
			world.now = world.now + 5000
			world.deferred[1].fn()
			helpers.assert_eq(manager.is_caps_word_active(), true)
		end)
	end)

	helpers.it("is ignored while CapsWord is off, and an invalid policy raises while it is on", function()
		with_session(function(world, manager)
			publish(world, manager, 3)
			helpers.assert_eq(world.deferred, {})
			started(world, manager)
			helpers.assert_true(not pcall(manager.caps_word_policy_published, {}))
			helpers.assert_eq(manager.caps_word_observe_text(" "), true)
		end)
	end)
end)
