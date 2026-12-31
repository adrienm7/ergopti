--- tests/unit/diagnostics/adapters/test_tray_check_ports_behaviour.lua

--- ==============================================================================
--- MODULE: Tray Check Ports Behaviour (Linux)
--- DESCRIPTION:
--- The expected labels the « tray » check compares the live menu with, over a
--- small menu declaration; the request bound, the timer, the emulation state
--- and the byte-for-byte restoration of config.toml.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local LINUX, MAC = { "linux" }, { "hs" }

local function menu()
	return {
		top_level = {
			{ id = "llm", health_dot = { unreachable = "DOT" } },
			{ id = "suspend", i18n = "menu.mac_suspend", platforms = MAC },
			{ id = "suspend", i18n = "menu.suspend" },
			{ id = "reload", i18n = "menu.reload", platforms = LINUX },
			{ id = "quit", i18n = "menu.quit", platforms = { "hs", "linux" } },
			{ id = "hotstrings", i18n = "menu.hot" }, { id = "shortcuts", i18n = "menu.short" },
			{ id = "keyboard_layout", i18n = "menu.layout" }, { id = "configuration", i18n = "menu.conf" },
			{ id = "debug", i18n = "menu.debug" },
		},
		configuration_menu = {
			{ type = "section_header", i18n = "conf.one" },
			{ type = "section_header", i18n = "conf.mac", platforms = MAC },
			{ id = "reading_font", type = "command", i18n = "conf.font_mac", platforms = MAC },
			{ id = "reading_font", type = "command", i18n = "conf.font" },
			{ type = "section_header", i18n = "conf.two", platforms = LINUX },
		},
		layout_emulation_others_commands = {
			{ type = "command", i18n = "layout.others" }, { type = "command", i18n = "layout.mac", platforms = MAC },
			{ type = "separator", i18n = "layout.sep" }, { type = "command" },
		},
		debug_menu = {
			{ type = "check", i18n = "debug.before" },
			{ type = "section_header", i18n = "menu.debug.header_logs" },
			{ type = "check", i18n = "debug.first" },
			{ type = "check", i18n = "debug.mac", platforms = MAC },
			{ type = "check", i18n = "debug.second" },
			{ type = "separator" },
			{ type = "check", i18n = "debug.after" },
		},
	}
end

local function doubles(world)
	local declared = world.menu
	local function t(key) return "T:" .. key end
	return {
		["core.i18n.engine.i18n"] = { get = t, section = function(key) return "S:" .. key end },
		["menu.engine.manifest_menu"] = { get_array = function(name) return declared[name] end },
		["menu.engine.tray_shortcut_hints"] = { ACTIONS = { suspend = "a_s", reload = "a_r", quit = "a_q" } },
		["shortcuts.engine.script_chords"] = { hint_slot = function(action) return world.slots[action] end },
		["menu.ui.builder.shortcut_hint"] = { compose = function(translate, base, chord)
			assert(translate("x") == "T:x")
			return base .. " (" .. chord .. ")"
		end },
		["core.logger.engine.level_setting"] = { is_detailed = function(stored, entry, core)
			world.level_args = { stored, entry, core }
			return world.detailed
		end },
		["menu.engine.manifest_reader"] = { find_entry_by_path = function(path) return "entry:" .. path end },
		["settings.engine.scope.script_settings"] = { current = function() return "STORED" end },
		["tray.adapters.menu"] = { INDICATOR_ID = "indicator-id" },
		["core.ui.engine.component_status"] = { current = function() return world.problems end },
		["layouts.engine.registry.emulation"] = { status = function() return world.emulation end },
		["diagnostics.adapters.setup_check_ports"] = { step_deadline_ms = function(check)
			world.deadline_of = check
			return 24000
		end },
		["diagnostics.adapters.bus_query"] = { new = function(ms) world.bus_ms = ms; return "bus-port" end },
		["tray.adapters.status_notifier_host"] = { own_bus_name = function() return ":1.9" end },
		["core.events.loop"] = { defer = function(fn, ms)
			world.deferred = { fn, ms }
			return world.defer_ok
		end },
		["settings.engine.paths"] = { config = function(name) return "/cfg/" .. name end },
		["core.text.engine.toml_codec.writer"] = {
			read_classified = function(path)
				world.read_path = path
				return world.content, world.status
			end,
			publish_if_unchanged = function(path, content, extra, expected)
				world.published = { path, content, extra, expected }
				return world.commit, world.commit_why
			end,
			remove_if_unchanged = function(path, extra, expected)
				world.removed = { path, extra, expected }
				return world.commit, world.commit_why
			end,
		},
		["core.logger.engine.shim"] = world.logger,
	}
end

local function new_world()
	local logger, lines = Doubles.logger()
	return { menu = menu(), slots = { a_s = "slot_s", a_r = "slot_r" }, detailed = true, problems = { 1, 2, 3 },
		logger = logger, lines = lines, content = "a = 1\n", status = "ok", commit = true, defer_ok = true,
		emulation = { active = true, id = "bepo" } }
end

local function with_ports(world, body)
	Doubles.with(doubles(world), { "diagnostics.adapters.tray_check_ports" }, function()
		local Ports = require("diagnostics.adapters.tray_check_ports")
		body(Ports.new("tray"), Ports)
	end)
end

local function expect_of(world)
	local expect
	with_ports(world, function(ports) expect = ports.expect() end)
	return expect
end

helpers.describe("tray check ports behaviour", function()
	helpers.it("bounds each request by a share of the step's deadline and names its bus", function()
		local world = new_world()
		with_ports(world, function(ports, Ports)
			helpers.assert_eq(Ports.REQUEST_SHARE, 12)
			helpers.assert_eq(world.deadline_of, "tray")
			helpers.assert_eq(world.bus_ms, 2000)
			helpers.assert_eq(ports.bus, "bus-port")
			helpers.assert_eq(ports.bus_name(), ":1.9")
		end)
	end)

	helpers.it("defers on the event loop and refuses a refused timer", function()
		local world = new_world()
		with_ports(world, function(ports)
			local fn = function() end
			helpers.assert_eq(ports.after(250, fn), true)
			helpers.assert_eq(world.deferred, { fn, 250 })
			world.defer_ok = false
			local ok, err = pcall(ports.after, 1, fn)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "the event loop refused a timer")
		end)
	end)

	helpers.it("expects the Linux captions, hints, titles and switches the declaration draws", function()
		local world = new_world()
		local expect = expect_of(world)
		helpers.assert_eq(expect.indicator_id, "indicator-id")
		helpers.assert_eq(expect.suspend, { id = "suspend", base = "T:menu.suspend",
			label = "T:menu.suspend (T:sg_labels.slot_s)" })
		helpers.assert_eq(expect.reload, { id = "reload", base = "T:menu.reload",
			label = "T:menu.reload (T:sg_labels.slot_r)" })
		helpers.assert_eq(expect.quit, { id = "quit", base = "T:menu.quit", label = "T:menu.quit" })
		helpers.assert_eq(expect.checkable_groups, { "T:menu.hot", "T:menu.short" })
		helpers.assert_eq(expect.layout_group, "T:menu.layout")
		helpers.assert_eq(expect.emulated, "T:menu.layout.emulated_layout")
		helpers.assert_eq(expect.emulation_commands, { "T:layout.others" })
		helpers.assert_eq(expect.configuration, "T:menu.conf")
		helpers.assert_eq(expect.configuration_titles, { "S:conf.one", "S:conf.two" })
		helpers.assert_eq(expect.reading_font, "T:conf.font")
		helpers.assert_eq(expect.debug, "T:menu.debug")
		helpers.assert_eq(expect.console, "T:menu.debug.console")
		helpers.assert_eq(expect.logs_title, "S:menu.debug.header_logs")
		helpers.assert_eq(expect.logs_switches, { "T:debug.first", "T:debug.second" })
		helpers.assert_eq(expect.detailed_log, true)
		helpers.assert_eq(world.level_args[1], "STORED")
		helpers.assert_eq(world.level_args[2], "entry:" .. require("settings._generated.keys").KEY.SCRIPT_LOG_LEVEL)
		helpers.assert_eq(world.level_args[3], require("core.logger.engine"))
		helpers.assert_eq(expect.problem_dot, "DOT")
		helpers.assert_eq(expect.problem_count, 3)
	end)

end)

helpers.describe("tray check ports declaration behaviour", function()
	helpers.it("has no problem dot without the llm row's one", function()
		local world = new_world()
		world.menu.top_level[1] = { id = "llm" }
		world.problems = {}
		local expect = expect_of(world)
		helpers.assert_nil(expect.problem_dot)
		helpers.assert_eq(expect.problem_count, 0)
	end)

	helpers.it("names what the declaration lacks", function()
		local function failing(change)
			local world = new_world()
			change(world.menu)
			local ok, err = pcall(expect_of, world)
			helpers.assert_eq(ok, false)
			return err
		end
		helpers.assert_contains(failing(function(m) table.remove(m.top_level, 4) end),
			"the menu declares no Linux top-level row reload")
		helpers.assert_contains(failing(function(m) m.top_level[5].platforms = MAC end),
			"no Linux top-level row quit")
		helpers.assert_contains(failing(function(m) m.configuration_menu[4] = { id = "other" } end),
			"the menu declares no Linux reading font row")
		helpers.assert_contains(failing(function(m) m.layout_emulation_others_commands = {} end),
			"the menu declares no Layout to emulate command")
	end)

end)

helpers.describe("tray check ports state behaviour", function()
	helpers.it("names the running emulation, or none", function()
		local world = new_world()
		with_ports(world, function(ports)
			helpers.assert_eq(ports.emulation_state(), "bepo")
			world.emulation = { active = false, id = "bepo" }
			helpers.assert_eq(ports.emulation_state(), "none")
			world.emulation = { active = "yes", id = "bepo" }
			helpers.assert_eq(ports.emulation_state(), "none", "only a literal true is active")
		end)
	end)

	helpers.it("snapshots config.toml with its path and status", function()
		local world = new_world()
		with_ports(world, function(ports)
			helpers.assert_eq(ports.config_snapshot(), { path = "/cfg/config.toml", status = "ok", content = "a = 1\n" })
			helpers.assert_eq(world.read_path, "/cfg/config.toml")
		end)
	end)

	--- Takes a snapshot of (before) and restores it over (after).
	local function restore(before_content, before_status, after_content, after_status, change)
		local world = new_world()
		world.content, world.status = before_content, before_status
		for key, value in pairs(change or {}) do world[key] = value end
		local restored
		with_ports(world, function(ports)
			local snapshot = ports.config_snapshot()
			world.content, world.status = after_content, after_status
			restored = ports.config_restore(snapshot)
		end)
		return restored, world
	end

	helpers.it("leaves unchanged bytes alone", function()
		local restored, world = restore("a", "ok", "a", "ok")
		helpers.assert_eq(restored, true)
		helpers.assert_nil(world.published)
		helpers.assert_nil(world.removed)
		restored, world = restore(nil, "absent", nil, "absent")
		helpers.assert_eq(restored, true)
		helpers.assert_nil(world.removed)
	end)

	helpers.it("publishes the old bytes over changed ones, conditional on what is there now", function()
		local restored, world = restore("old", "ok", "new", "ok")
		helpers.assert_eq(restored, true)
		helpers.assert_eq(world.published, { "/cfg/config.toml", "old", nil, { status = "ok", content = "new" } })
		helpers.assert_eq(world.lines, { "info: config.toml put back as it was before the tray check." })
		restored, world = restore("old", "ok", nil, "absent")
		helpers.assert_eq(world.published[4], { status = "absent" })
	end)

	helpers.it("removes a file the check created", function()
		local restored, world = restore(nil, "absent", "made", "ok")
		helpers.assert_eq(restored, true)
		helpers.assert_eq(world.removed, { "/cfg/config.toml", nil, { status = "ok", content = "made" } })
		helpers.assert_nil(world.published)
	end)

	helpers.it("answers false and says why when the writer refuses", function()
		local restored, world = restore("old", "ok", "new", "ok", { commit = false, commit_why = "raced" })
		helpers.assert_eq(restored, false)
		helpers.assert_eq(world.lines, { "error: config.toml could not be put back after the tray check: raced." })
		restored = restore("old", "ok", "new", "ok", { commit = "yes" })
		helpers.assert_eq(restored, false, "only a literal true commits")
	end)

	helpers.it("touches nothing when either read is unusable", function()
		local restored, world = restore("x", "error", "y", "ok")
		helpers.assert_eq(restored, false)
		helpers.assert_nil(world.published)
		restored, world = restore("x", "ok", nil, "error")
		helpers.assert_eq(restored, false)
		helpers.assert_nil(world.published)
		restored = restore("x", "error", "x", "error")
		helpers.assert_eq(restored, false, "an unreadable snapshot proves nothing")
	end)
end)
