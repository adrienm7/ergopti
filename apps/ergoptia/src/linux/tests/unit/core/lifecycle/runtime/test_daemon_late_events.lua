--- tests/unit/core/lifecycle/runtime/test_daemon_late_events.lua

--- ==============================================================================
--- MODULE: What Reaches The Running Daemon Late Or Fails There
--- DESCRIPTION:
--- A text chosen in a window that lands after more typing, a Backspace on the
--- driver's own space, a field that turns private, a sampler and a menu build
--- that raise, a periodic turn during a Quit, and the menu's two check rows.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local STAR = "★"
local TRAY = { "--device", "/d", "--config", "/c", "--tray" }
local mapping = World.mapping

--- Boots with a tray and its menu, plus what a case prepares.
local function tray(prepare, body)
	World.ready({ args = TRAY, prepare = Optional.with({ "tray_icon", "menu_builder" }, prepare) }, body)
end

helpers.describe("a text chosen in a window", function()
	helpers.it("ends the undo of an expansion typed before it lands", function()
		local context
		World.ready({ mappings = { mapping("sig", "{name}", { template = true }), mapping("btw", "by the way") },
			template_outcome = function(given) context = given; return { ok = true } end }, function(world)
			world.type("sig")
			world.type(" btw")
			helpers.assert_eq(#world.injected, 1, "control: the expansion was typed")
			context.landed()
			world.backspace()
			helpers.assert_eq(#world.injected, 1, "the Backspace is an ordinary one")
		end)
	end)
end)

helpers.describe("a Backspace on the space the driver added", function()
	helpers.it("removes the space alone, and the next one gives the trigger back", function()
		local prepare = Optional.with({ "lifecycle" })
		World.ready({ mappings = { mapping("fb" .. STAR, "Facebook") },
			foreground = { appId = "gedit", windowTitle = "notes" }, prepare = prepare }, function(world)
			assert(require("hotstrings.engine.word_reset").adopt_configuration({
				hotstrings = { magic_key_space_enabled = true } }))
			world.type("fb" .. STAR)
			helpers.assert_eq(world.screen, "Facebook ")
			world.backspace()
			helpers.assert_eq(world.screen, "Facebook")
			helpers.assert_eq(#world.injected, 1)
			world.backspace()
			helpers.assert_eq(world.screen, "fb")
		end)
	end)
end)

helpers.describe("an ordinary Backspace", function()
	helpers.it("tells the typography which character went, or that none was left", function()
		local erased = {}
		World.ready({ prepare = function()
			package.loaded["hotstrings.engine.dynamic.typography.layer"].erased = function(character)
				erased[#erased + 1] = character or "none"
			end
		end }, function(world)
			world.type("aé")
			for _ = 1, 3 do world.backspace() end
			helpers.assert_eq(erased, { "é", "a", "none" })
		end)
	end)
end)

helpers.describe("a field that turns private", function()
	helpers.it("drops the reading interval of the field before it", function()
		World.ready({ refreshes = true, blocked = true }, function(world)
			world.forget()
			world.tick()
			helpers.assert_eq(world.count("keys.discard_roi"), 1)
			helpers.assert_eq(world.count("keys.on_app_focus"), 0, "no time is counted there")
		end)
	end)
end)

helpers.describe("a correction whose word is not valid text", function()
	helpers.it("is still counted in the log, by its bytes", function()
		local correction = { trigger = "a\255b", typed_trigger = "a\255b", replacement = "\255ab", backspace_count = 3 }
		World.ready({ dictionary_ready = true, correction = correction }, function(world)
			world.type("x ")
			helpers.assert_true(world.logged("debug", "trigger 3 char(s), replacement 3 char(s)"))
		end)
	end)
end)

helpers.describe("what fails in a running daemon", function()
	helpers.it("is asked once: the sampler of the machine that raised is dropped", function()
		local asked = 0
		World.ready({ prepare = function(world)
			world.optional["metrics.engine.system.metrics"] = { bind_desktop_source = function() end,
				tick = function() asked = asked + 1; error("no sensor") end }
		end }, function(world)
			world.tick(3)
			helpers.assert_eq(asked, 1)
		end)
	end)

	helpers.it("is told: the menu that could not be built says why", function()
		tray(function()
			package.loaded["menu.ui.builder.timed_build"] = { run = function() error("no rows", 0) end }
		end, function(world)
			world.idle()
			helpers.assert_true(world.logged("error", "Tray menu refresh refused: "))
		end)
	end)

	helpers.it("does not keep a Quit waiting for an idle turn: a periodic one ends it", function()
		World.run({ prepare = function(world)
			package.loaded["platform.system.screen_capture"] = { shutdown = function() return world.settled == true end }
		end }, function(world)
			world.signals.on_term(15)
			helpers.assert_eq(world.count("loop.stop"), 0, "control: an owner is waited for")
			world.settled = true
			world.tick()
			helpers.assert_eq(world.count("loop.stop"), 1)
		end)
	end)
end)

helpers.describe("the menu's two check rows", function()
	helpers.it("open the health window and run the composition check", function()
		local world_of
		tray(function(world)
			world_of = world
			package.loaded["diagnostics.ui.healthcheck.bridge"] = { open = function() Ports.note(world_of, "health") end }
			package.loaded["diagnostics.ui.field_check.composer_check"] = { run = function() Ports.note(world_of, "composer") end }
		end, function(world)
			world.idle()
			world.menu.on_healthcheck()
			helpers.assert_eq({ world.count("health"), world.count("composer") }, { 1, 0 })
			world.menu.on_composer_check()
			helpers.assert_eq({ world.count("health"), world.count("composer") }, { 1, 1 })
		end)
	end)
end)

helpers.describe("an update found by a daemon that shows no tray", function()
	helpers.it("is announced, with no menu to redraw", function()
		World.ready({ args = { "--device", "/d", "--config", "/c" },
			prepare = Optional.with({ "tray_icon", "menu_builder", "updater", "notifier" }) }, function(world)
			helpers.assert_eq(world.count("tray.start"), 0, "control: the adapter is there, unused")
			helpers.assert_eq(world.updater_options.on_available({ tag = "v2" }), true)
			helpers.assert_eq(world.count("notifier.send"), 1)
			helpers.assert_eq(world.count("menu.build"), 0)
		end)
	end)
end)

helpers.describe("a bubble the desktop refuses to hide once", function()
	for name, module_name in pairs({ preview = "core.ui.ui.tooltip.preview", overlay = "core.ui.ui.tooltip.llm" }) do
		helpers.it("is hidden all the same when a window takes the keyboard: the " .. name, function()
			local gate, refused, visible = nil, false, true
			World.ready({ prepare = Optional.with({ name }, function()
				local new = require("platform.input.capture_gate").new
				package.loaded["platform.input.capture_gate"] = { new = function(options)
					gate = new(options)
					return gate
				end }
			end) }, function()
				package.loaded[module_name].hide = function()
					if refused then visible = false end
					refused = true
				end
				gate.acquire("test", 1)
				helpers.assert_eq({ refused, visible }, { true, false })
				gate.release("test", 1)
			end)
		end)
	end
end)
