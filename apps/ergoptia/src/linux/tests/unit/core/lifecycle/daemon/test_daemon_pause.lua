--- tests/unit/core/lifecycle/daemon/test_daemon_pause.lua

--- ==============================================================================
--- MODULE: Pausing The Running Daemon
--- DESCRIPTION:
--- Everything a pause stops and a resume gives back, told by each owner the
--- daemon notifies.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local BTW = { { trigger = "btw", replacement = "by the way", auto_expand = true } }
local EVERY = { "lifecycle", "preview", "overlay", "prediction", "shortcuts", "gestures", "dynamic", "notifier" }

local function with(facts, body)
	facts.prepare = Optional.with(EVERY)
	facts.foreground = { appId = "editor", windowTitle = "notes" }
	World.ready(facts, body)
end

--- The recorded arguments of the only call of a name.
local function once(world, name)
	helpers.assert_eq(world.count(name), 1, name)
	return world.called(name)[1]
end

helpers.describe("a pause", function()
	helpers.it("stands every owner down", function()
		with({ mappings = BTW }, function(world)
			world.type("btw")
			world.forget()
			world.script.toggle_pause()
			for _, name in ipairs({ "keys.cancel_hold_intervals", "keys.discard_roi", "gestures.release_clicks",
				"emulation.drop", "pointer_spotlight.dismiss", "preview.hide", "overlay.hide", "prediction.cancel",
				"wrap.end" }) do
				helpers.assert_true(world.count(name) >= 1, name)
			end
			helpers.assert_eq(once(world, "keys.set_script_paused"), { true })
			helpers.assert_eq(once(world, "shortcuts.cancel_caps_word"), { "script paused" })
			helpers.assert_eq(once(world, "gestures.set_program_paused"), { true })
			helpers.assert_eq(once(world, "gestures.set_window_switch_paused"), { true })
			helpers.assert_eq(once(world, "dynamic.invalidate_user_code"), { "script pause transition" })
			helpers.assert_eq(once(world, "taphold.paused"), { true })
			helpers.assert_eq(once(world, "prediction.on_pause_change"), { true })
			helpers.assert_eq(once(world, "pause_layout_switch.on_pause_change"), { true })
			helpers.assert_eq(once(world, "game.pause"), { true })
			helpers.assert_eq(once(world, "timed_pause_owner.changed"), { true })
			helpers.assert_eq(world.count("keys.on_app_focus"), 0)
			helpers.assert_eq(world.engine:current_buffer(), "")
			local notice = once(world, "notifier.send")
			helpers.assert_eq(notice[2].level, "warning")
			local injected = #world.injected
			world.backspace()
			helpers.assert_eq(#world.injected, injected)
		end)
	end)

	helpers.it("is given back by the resume, with the application in front", function()
		with({}, function(world)
			world.script.toggle_pause()
			world.forget()
			world.script.toggle_pause()
			helpers.assert_eq(once(world, "keys.set_script_paused"), { false })
			helpers.assert_eq(once(world, "keys.on_app_focus"), { "editor" })
			helpers.assert_eq(once(world, "taphold.paused"), { false })
			helpers.assert_eq(once(world, "gestures.set_program_paused"), { false })
			helpers.assert_eq(once(world, "prediction.on_pause_change"), { false })
			helpers.assert_eq(once(world, "timed_pause_owner.changed"), { false })
			helpers.assert_eq(once(world, "notifier.send")[2].level, "success")
			for _, name in ipairs({ "keys.cancel_hold_intervals", "gestures.release_clicks", "emulation.drop",
				"pointer_spotlight.dismiss", "shortcuts.cancel_caps_word" }) do
				helpers.assert_eq(world.count(name), 0, name)
			end
		end)
	end)

	helpers.it("names no application on resume when none is known", function()
		World.ready({}, function(world)
			world.script.toggle_pause()
			world.forget()
			world.script.toggle_pause()
			helpers.assert_eq(world.count("keys.on_app_focus"), 0)
		end)
	end)
end)

helpers.describe("a pause (2)", function()
	helpers.it("pauses and resumes the local server discovery, warning of its debt", function()
		local function discovery(settles)
			return function(world)
				package.loaded["ai.engine.local_servers.local_servers"] = {
					pause = function() world.servers_paused = true; return settles end,
					resume = function() world.servers_resumed = true end,
					shutdown = function() return true end,
				}
			end
		end
		for _, settles in ipairs({ true, false }) do
			World.ready({ prepare = discovery(settles) }, function(world)
				world.script.toggle_pause()
				helpers.assert_eq({ world.servers_paused, world.servers_resumed }, { true })
				helpers.assert_eq(world.logged("warn", "Local API discovery still owns"), not settles)
				world.script.toggle_pause()
				helpers.assert_eq(world.servers_resumed, true)
			end)
		end
	end)

	helpers.it("hands the chords of the carried pause to the script chords", function()
		with({ restore_paused = true }, function(world)
			world.carry_chords("chords of pause time")
			helpers.assert_eq(world.count("chords.carry"), 1)
		end)
	end)

	helpers.it("survives a restart: the successor is told the daemon was paused", function()
		with({ restore_paused = true, mappings = BTW }, function(world)
			helpers.assert_eq(world.script.is_paused(), true)
			helpers.assert_eq(world.called("pause_layout_switch.start_safely")[1], { true })
			world.type("btw")
			helpers.assert_eq(world.screen, "btw")
		end)
		with({}, function(world)
			helpers.assert_eq(world.called("pause_layout_switch.start_safely")[1], { false })
		end)
	end)

	helpers.it("remaps nothing: the tap-holds and the script chords hear of it", function()
		with({}, function(world)
			world.script.toggle_pause()
			helpers.assert_eq(world.chords.pause_epoch(), world.tap_options.pause_epoch())
			helpers.assert_eq(world.emulation.is_paused(), true)
		end)
	end)
end)
