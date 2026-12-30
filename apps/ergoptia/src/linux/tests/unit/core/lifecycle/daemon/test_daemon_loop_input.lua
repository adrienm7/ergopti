--- tests/unit/core/lifecycle/daemon/test_daemon_loop_input.lua

--- ==============================================================================
--- MODULE: Clicks, Held Keys And Claimed Chords In The Running Daemon
--- DESCRIPTION:
--- What a pointer click tells each owner, the observer of the daemon's own
--- output, a chord claimed before the application, and the notes a start logs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local function port(name) return package.loaded[name] end

helpers.describe("a pointer click", function()
	helpers.it("withdraws the key metrics and tells the AI why its tone step is dropped", function()
		World.ready({ prepare = Optional.with({ "prediction" }) }, function(world)
			world.forget()
			world.cb.onClick(272)
			helpers.assert_eq(world.count("keys.discard_roi"), 2, "the click's own, and the field's")
			helpers.assert_eq(world.called("prediction.drop_tone"), { { "pointer click" } })
		end)
	end)

	helpers.it("is a navigation for the AI context, not a new one", function()
		World.ready({ prepare = Optional.with({ "prediction" }) }, function(world)
			local context = world.engine:ai_context()
			local navigated = context.navigated
			context.navigated = function(...) Ports.note(world, "ai.navigated"); return navigated(...) end
			world.forget()
			world.cb.onClick(272)
			helpers.assert_eq(world.count("ai.navigated"), 1)
		end)
	end)
end)

helpers.describe("the observer of what the daemon types", function()
	local REFUSED = "CapsWord cannot observe the text the daemon types"

	--- An output with one observer slot, already owned by a previous session.
	local function owned(world, refuses)
		local injector = port("hotstrings.engine.injector")
		world.observer = "previous session"
		injector.set_output_observer = function(fn)
			if fn == nil then world.observer = nil; return true end
			if refuses or world.observer then return false end
			world.observer = fn
			return true
		end
	end

	helpers.it("replaces a previous session's observer", function()
		World.ready({ prepare = function(world) owned(world) end }, function(world)
			helpers.assert_eq(type(world.observer), "function")
			helpers.assert_eq(world.logged("error", REFUSED), false)
		end)
	end)

	helpers.it("says when it cannot observe", function()
		World.ready({ prepare = function(world) owned(world, true) end }, function(world)
			helpers.assert_true(world.logged("error", REFUSED))
		end)
	end)

	helpers.it("restores the word delimiters the user chose", function()
		World.ready({}, function(world) helpers.assert_eq(world.count("terminators.load"), 1) end)
	end)
end)

helpers.describe("a chord claimed before the application", function()
	helpers.it("belongs to a sequence first", function()
		World.ready({ prepare = function()
			port("shortcuts.engine.sequences").on_key = function() return true end
		end }, function(world)
			helpers.assert_eq(world.cb.onConsume({ code = 30, key = "a", mods = {} }), true)
			helpers.assert_eq(world.count("slot.consume"), 0)
		end)
	end)

	helpers.it("lends the accented shortcuts the loop and the emitter", function()
		World.ready({ prepare = function()
			package.loaded["gestures.engine.combo_emitter"] = { press = function(combo) return "pressed " .. combo end }
		end }, function(world)
			world.cb.onConsume({ code = 30, key = "é", mods = { ctrl = true } })
			local function later() end
			helpers.assert_eq(world.accent_options.defer(later), true)
			helpers.assert_eq(world.deferred[#world.deferred], later)
			helpers.assert_eq(world.accent_options.press("ctrl+c"), "pressed ctrl+c")
		end)
	end)
end)

helpers.describe("a key pressed while capture was blocked", function()
	helpers.it("loses only its own hold", function()
		World.ready({ prepare = function(world)
			local new = require("platform.input.capture_gate").new
			package.loaded["platform.input.capture_gate"] = { new = function(options)
				world.gate = new(options)
				return world.gate
			end }
		end }, function(world)
			world.gate.acquire("window", 1)
			world.cb.onPhysical(30, "a", "a", 1)
			world.gate.release("window", 1)
			world.forget()
			world.cb.onHold(30, 100)
			helpers.assert_eq(world.count("keys.record_hold"), 0)
			world.cb.onHold(30, 100)
			helpers.assert_eq(world.count("keys.record_hold"), 1, "the next release is measured")
		end)
	end)
end)

helpers.describe("what this session cannot measure", function()
	helpers.it("is named, with the platform's reason", function()
		World.ready({}, function(world)
			helpers.assert_true(world.logged("warn",
				"pointer distance is not measured in this session (no X11 cursor position; Wayland exposes none to a client)."))
			helpers.assert_true(world.logged("warn",
				"window topology is not measured in this session (no X11 window geometry; Wayland exposes none to a client)."))
		end)
	end)

	helpers.it("announces the tray icon it was asked for", function()
		World.ready({ args = { "--device", "/d", "--config", "/c", "--tray" },
			prepare = Optional.with({ "tray_icon", "menu_builder", "notifier" }) }, function(world)
			helpers.assert_true(world.logged("info", "Tray icon requested — starting."))
			helpers.assert_eq(world.gui.i18n, require("core.i18n.engine.i18n"))
			helpers.assert_eq(world.gui.notifier, port("platform.focus.application_notifier"))
		end)
	end)

	helpers.it("has no translator to lend the toolkit check when none loaded", function()
		local loaded = "core.i18n.engine.i18n"
		local preload = package.preload[loaded]
		local ok, failure = pcall(World.ready, { args = { "--device", "/d", "--config", "/c", "--tray" },
			prepare = Optional.with({ "tray_icon" }, function(world)
				package.loaded["core.ui.engine.gui_stack"] = { check_at_start = function(options)
					world.lent = { options.i18n }
				end, record_windows_missing = function() end }
				package.loaded["tray.host_check"] = { schedule = function() end }
				package.loaded["tray.adapters.status_notifier_host"] = {}
				package.loaded[loaded] = nil
				package.preload[loaded] = function() return false end
			end) }, function(world)
				helpers.assert_eq(world.lent, {})
				helpers.assert_eq(world.called("tray.setFallbackMenu")[1][2], "Quitter")
			end)
		package.preload[loaded] = preload
		helpers.assert_true(ok, tostring(failure))
	end)
end)
