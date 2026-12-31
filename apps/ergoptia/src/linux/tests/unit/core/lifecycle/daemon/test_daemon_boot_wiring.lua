--- tests/unit/core/lifecycle/daemon/test_daemon_boot_wiring.lua

--- ==============================================================================
--- MODULE: What A Start Wires Together
--- DESCRIPTION:
--- The catalogue and its reload, the settings earlier builds left, the hooks the
--- tap-holds and the injector are given, and the cadence of the loop's work.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")


local mapping = World.mapping
local TRAY = { "--device", "/d", "--config", "/c", "--tray" }

--- Makes one port function record its arguments under a name.
local function record(module_name, function_name, name)
	return function(world)
		package.loaded[module_name][function_name] = function(...) Ports.note(world, name, ...) end
	end
end

local function all(...)
	local steps = { ... }
	return function(world)
		for _, step in ipairs(steps) do step(world) end
	end
end

helpers.describe("the catalogue a start prepares", function()
	helpers.it("rewrites old delays, latches the magic key and loads cold", function()
		World.ready({ prepare = all(
			record("hotstrings.engine.catalogue.config", "migrate_legacy_delays", "delays"),
			record("hotstrings.engine.magic_key", "resolve_session_default", "magic.default"),
			function(world)
				local config = package.loaded["hotstrings.engine.catalogue.config"]
				local load = config.load_all
				config.load_all = function(...) Ports.note(world, "load", ...); return load(...) end
			end) }, function(world)
			helpers.assert_eq(world.count("delays"), 1)
			helpers.assert_eq(world.count("magic.default"), 1)
			helpers.assert_eq(world.called("load"), { { nil, true } })
		end)
	end)

	helpers.it("has the dictionary and the typography read again after a catalogue change", function()
		World.ready({}, function(world)
			world.forget()
			world.on_catalogue()
			helpers.assert_eq(world.called("dictionary.config"), { { "hotstring catalogue reload" } })
			helpers.assert_eq(world.called("typography_settings.refresh"), { { "hotstring catalogue reload" } })
		end)
	end)

	helpers.it("collects no diagnostic error on an ordinary start", function()
		World.ready({}, function(world)
			helpers.assert_eq(world.logged("error", "Diagnostic snapshot could not be collected"), false)
		end)
	end)

	helpers.it("asks the bytecode package to report its decision", function()
		World.ready({ prepare = function()
			local log = package.loaded["core.logger.engine.shim"]
			local start = log.start
			log.start = function(...)
				package.loaded["core.lifecycle.engine.bytecode_package"] = { report = function(info, warn)
					info("decision %s", "taken")
					warn("fallback %s", "none")
				end }
				return start(...)
			end
		end }, function(world)
			helpers.assert_true(world.logged("info", "decision taken"))
			helpers.assert_true(world.logged("warn", "fallback none"))
		end)
	end)
end)

helpers.describe("the tap-holds and the injector a start wires", function()
	helpers.it("migrates their file, shares the hook and hands their writer over", function()
		World.ready({ prepare = all(
			record("tap_hold.engine.writer", "migrate_file", "migrate"),
			record("tap_hold.ui.remap_capability", "register", "remap"),
			function(world)
				package.loaded["tap_hold.engine.writer_start"] = function(manager) Ports.note(world, "writer", manager) end
			end) }, function(world)
			helpers.assert_eq(world.called("migrate"), { { world.root .. "/tap_hold.toml" } })
			helpers.assert_true(world.called("remap")[1][1] == package.loaded["platform.input.keyboard_hook"])
			helpers.assert_true(world.called("remap")[1][2] == package.loaded["tap_hold.engine.manager"])
			helpers.assert_true(world.called("writer")[1][1] == package.loaded["tap_hold.engine.manager"])
		end)
	end)

	helpers.it("counts a browser's inline completion through the focus watch", function()
		World.ready({ selection_length = 5 }, function(world)
			world.guard_options.publish_context({ app_id = "firefox", title = "page" })
			helpers.assert_eq(world.inline_completion(), 5)
			world.guard_options.publish_context({ app_id = "editor", title = "notes" })
			helpers.assert_eq(world.inline_completion(), 0)
		end)
	end)

	helpers.it("gives the tap-holds no copy owner before there is a guard", function()
		World.ready({ prepare = function(world)
			local manager = package.loaded["tap_hold.engine.manager"]
			local init = manager.init
			manager.init = function(options)
				world.early = { pcall(options.capture_copy_owner) }
				return init(options)
			end
		end }, function(world)
			helpers.assert_eq(world.early, { true })
			helpers.assert_eq(world.tap_hold.capture_copy_owner().focus, "field")
		end)
	end)

	helpers.it("gives none from a guard that cannot capture one", function()
		World.ready({ prepare = function()
			local real = package.loaded["metrics.engine.focus_guard"].new
			package.loaded["metrics.engine.focus_guard"] = { new = function(options)
				local guard = real(options)
				guard.capture_text_owner = nil
				return guard
			end }
		end }, function(world)
			helpers.assert_eq({ pcall(world.tap_hold.capture_copy_owner) }, { true })
		end)
	end)

	helpers.it("leaves the word alone when a tap action is refused", function()
		for _, accepted in ipairs({ true, false }) do
			World.ready({ action_accepted = accepted, prepare = Optional.with({ "gestures" }) }, function(world)
				helpers.assert_eq(world.tap_hold.execute_action("paste", "tap_hold"), accepted)
				helpers.assert_eq(world.logged("debug", "Tap action 'paste' — hotstring word"), accepted)
			end)
		end
	end)
end)

helpers.describe("what the loop is set to do", function()
	helpers.it("offers at most eight hotstrings at once", function()
		local mappings = {}
		local word = "abcdefghij"
		for from = 1, #word do
			mappings[#mappings + 1] = mapping(word:sub(from), "row " .. from, { auto_expand = false })
		end
		World.ready({ mappings = mappings, prepare = Optional.with({ "preview" }) }, function(world)
			world.type("abcdefghij")
			local requests = world.called("preview.request")
			helpers.assert_eq(#requests[#requests][1], 8)
		end)
	end)

	helpers.it("flushes the metrics every tick when the shared cadence is one tick", function()
		World.ready({ prepare = function()
			local real = require("core.timing.engine.timings")
			package.loaded["core.timing.engine.timings"] = setmetatable({ ms = function(section, key)
				if key == "ingest_tick_ms" then return 250 end
				return real.ms(section, key)
			end }, { __index = real })
		end }, function(world)
			world.forget()
			world.tick(3)
			helpers.assert_eq(world.count("keys.flush_periodic"), 3)
		end)
	end)
end)

--- Boots with a tray whose one row joins a reload, and a window able to ask for one.
local function reload_row(published, body)
	World.ready({ args = TRAY, prepare = Optional.with({ "tray_icon", "menu_builder", "webview" }, function(world)
		local builder = package.loaded["menu.ui.builder.builder"]
		local build = builder.build
		builder.build = function(context)
			build(context)
			return { { title = "Reload", joins_reload = true, fn = function() end } }
		end
		package.loaded["hotstrings.engine.catalogue.config"].reload = function()
			Ports.note(world, "config.reload")
			return 1, published
		end
	end) }, function(world)
		world.idle()
		local menus = world.called("tray.setMenu")
		body(world, menus[#menus][1][1])
	end)
end

helpers.describe("a reload of the catalogue", function()
	helpers.it("is joined by a click on the older menu only once it has run", function()
		for _, published in ipairs({ true, false }) do
			reload_row(published, function(world, row)
				helpers.assert_eq(world.daemon_state.reload_layout_extensions(), published)
				world.menu.on_menu_changed()
				row.fn()
				helpers.assert_eq(world.logged("info", "joined the reload that already ran"), published)
			end)
		end
	end)

	helpers.it("lets a quit abandon the restart in flight", function()
		World.ready({ prepare = function()
			package.loaded["core.lifecycle.engine.reload.daemon_restart"] = {
				restart = function() return "systemd" end, cancel = function() return true end }
		end }, function(world)
			world.signals.on_hup()
			world.script.handlers.script_quit()
			helpers.assert_true(world.logged("info", "The reload in flight was abandoned."))
		end)
	end)
end)

return helpers
