--- tests/unit/core/lifecycle/daemon/test_daemon_config.lua

--- ==============================================================================
--- MODULE: What The Daemon Reads And Says As It Starts
--- DESCRIPTION:
--- The boot's record in the log, the settings and catalogues it loads before the
--- keyboard is grabbed, and the notices a user gets when one of them fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local function i18n() return require("core.i18n.engine.i18n") end

--- Boots with the two notifiers recorded, plus what a case prepares.
local function noticed(facts, body, names, prepare)
	facts.prepare = Optional.with(names or {}, function(world)
		local port = { send = function(text, options)
			world.sent = world.sent or {}
			world.sent[#world.sent + 1] = { text, options and options.level }
			return true
		end }
		package.loaded["platform.system.notifier"] = port
		if facts.no_notifier ~= true then world.optional["platform.focus.application_notifier"] = port end
		world.optional["core.i18n.engine.i18n"] = facts.no_i18n ~= true and i18n() or nil
		if prepare then prepare(world) end
	end)
	World.ready(facts, body)
end

helpers.describe("the record of a start", function()
	helpers.it("opens with the version and the process", function()
		local version = require("updater.engine.version").VERSION
		World.ready({}, function(world)
			helpers.assert_true(world.logged("start",
				"Ergopti hotstrings daemon starting (version " .. version .. ", pid 41)…"), "start line")
			helpers.assert_eq(world.count("boot.begin"), 1)
		end)
		World.ready({ pid = false }, function(world)
			helpers.assert_true(world.logged("start", "pid unknown)"))
		end)
	end)

	helpers.it("times every stage in order, saying what each found", function()
		World.ready({ mappings = { { trigger = "ab", replacement = "c" } } }, function(world)
			local stages, details = {}, {}
			for _, call in ipairs(world.called("boot.stage")) do stages[#stages + 1] = call[1] end
			for _, call in ipairs(world.called("boot.done")) do
				details[call[1]] = call[2]
				details[#details + 1] = call[1]
			end
			local names = { "config", "keystats", "input device", "callbacks", "tray", "services", "watchers", "input hooks" }
			helpers.assert_eq(stages, names)
			helpers.assert_eq({ details[1], details[2], details[3], details[4], details[5], details[6], details[7], details[8] },
				names)
			helpers.assert_eq(details["config"], "1 mapping(s), 0 parse error(s), log level ERROR")
			helpers.assert_eq(details["input device"], "pinned by --device")
			helpers.assert_eq(details["tray"], "headless")
			helpers.assert_eq(details["input hooks"], "mode intercept, layout resolved")
			helpers.assert_eq(world.snapshot.boot_ms, 12)
		end)
		World.ready({ args = {}, grabbed = false }, function(world)
			local details = {}
			for _, call in ipairs(world.called("boot.done")) do details[call[1]] = call[2] end
			helpers.assert_eq(details["input device"], "auto-detected")
			helpers.assert_eq(details["input hooks"], "mode observe, layout resolved")
		end)
	end)

	helpers.it("says the layout, the tap-holds and that it is ready", function()
		World.ready({ tap_hold_active = true }, function(world)
			helpers.assert_true(world.logged("info", "Tap-holds: active."))
			helpers.assert_true(world.logged("success", "Daemon ready (device=/controlled/event0 input_family=qwerty "
				.. "layout=\"Controlled (US)\" mappings=0 dry_run=false tray=false)."))
			helpers.assert_true(world.logged("info", "Using device: /controlled/event0."))
			helpers.assert_eq(world.called("boot_ready.report"), { { "daemon ready" } })
		end)
		World.ready({ tap_hold_active = true, grabbed = false }, function(world)
			helpers.assert_true(world.logged("info", "Tap-holds: configured, but inert without the keyboard grab"))
		end)
		World.ready({}, function(world)
			helpers.assert_true(world.logged("info", "Tap-holds: inactive."))
		end)
		World.ready({ prepare = function()
			package.loaded["tap_hold.engine.manager"].feature_enabled = function() return false end
		end }, function(world)
			helpers.assert_true(world.logged("info", "Tap-holds: off."))
		end)
	end)
end)

helpers.describe("the record of a start (2)", function()
	helpers.it("names the developer's clone it runs from, and watches it", function()
		local function clone(root)
			return function()
				package.loaded["core.lifecycle.engine.dev_source"] = { root = function() return root end,
					DRIVER_SUBPATH = "/driver", source_dirs = function() return { root } end,
					is_active = function() return root ~= nil end }
			end
		end
		noticed({ restart_how = "systemd" }, function(world)
			helpers.assert_true(world.logged("info", "Developer source mode; Lua runs from /clone/driver."))
			helpers.assert_eq(world.watch_options.source_dirs, { "/clone" })
			package.loaded["core.lifecycle.engine.reload.daemon_restart"] = {
				restart = function() world.restarted = true; return "systemd" end }
			world.watch_options.on_source_change()
			helpers.assert_eq(world.restarted, true)
		end, { "watchers" }, clone("/clone"))
		noticed({}, function(world)
			helpers.assert_eq(world.logged("info", "Developer source mode"), false)
			helpers.assert_eq(world.watch_options.on_source_change, nil)
		end, { "watchers" }, clone(nil))
	end)
end)

helpers.describe("the files it prepares first", function()
	helpers.it("writes sparse settings and tells a clash of names through the desktop", function()
		local ports = {}
		noticed({}, function(world)
			helpers.assert_eq(ports.sparse[1], world.root .. "/config.toml")
			helpers.assert_true(ports.sparse[2] == require("menu.engine.manifest_reader"))
			helpers.assert_eq(ports.report("two names"), true)
			helpers.assert_eq(ports.report("still", function() return true end), true)
			helpers.assert_eq(ports.report("retired", function() return false end), false)
			helpers.assert_eq(ports.report("broken", function() error("gone") end), false)
			helpers.assert_eq(world.sent, { { "two names", "error" }, { "still", "error" } })
			local Timers = require("core.events.timer_scheduler")
			local real, armed = Timers.after, nil
			Timers.after = function(...) armed = { ... } end
			local forget = function() end
			local called, detail = pcall(ports.over, forget)
			Timers.after = real
			assert(called, detail)
			helpers.assert_eq(armed, { 0, forget }, "the notice ends with the callback that was refused")
		end, {}, function()
			local real = require("core.text.engine.toml_codec.writer")
			package.loaded["core.text.engine.toml_codec.writer"] = setmetatable({
				set_sparse_defaults = function(...) ports.sparse = { ... } end,
				set_case_twin_reporter = function(report, over) ports.report, ports.over = report, over end }, { __index = real })
		end)
	end)

	helpers.it("reaps stale stages, imports old choices and converts application names", function()
		World.ready({}, function(world)
			helpers.assert_eq(world.count("stage_owner.reap_settings"), 1)
			helpers.assert_eq(world.count("app_identity_migration.run"), 1)
			helpers.assert_eq(world.count("clipboard.arm"), 1)
			local import = world.called("legacy.import")[1][1]
			helpers.assert_eq(import.path, world.root .. "/config.toml")
			helpers.assert_eq(import.storage, require("core.fs.adapters.storage"))
			helpers.assert_eq(import.families, {})
			helpers.assert_true(world.called("opening.init")[1][1] == world.engine)
		end)
		noticed({}, function(world)
			helpers.assert_eq(world.called("legacy.import")[1][1].families, { "dates" })
		end, { "dynamic" }, function()
			package.loaded["hotstrings.engine.dynamic.manager"].RULE_FAMILIES = { "dates" }
		end)
	end)

	helpers.it("tells the user of a configuration a newer build wrote", function()
		noticed({ read_only_key = "common.error_title" }, function(world)
			helpers.assert_eq(world.sent, { { i18n().get("common.error_title"), "warning" } })
			helpers.assert_eq(world.logged("error", "notice was not shown"), false)
		end)
		for _, facts in ipairs({ { no_notifier = true }, { no_i18n = true } }) do
			facts.read_only_key = "common.error_title"
			noticed(facts, function(world)
				helpers.assert_eq(world.sent, nil)
				helpers.assert_true(world.logged("error", "The newer-configuration notice was not shown"))
			end)
		end
		noticed({}, function(world)
			helpers.assert_eq(world.sent, nil)
			helpers.assert_eq(world.logged("error", "notice was not shown"), false)
		end)
	end)
end)

helpers.describe("the catalogue it loads", function()
	helpers.it("counts what loaded, and the errors", function()
		World.ready({ mappings = { { trigger = "ab", replacement = "c" } } }, function(world)
			helpers.assert_true(world.logged("info", "1 hotstring mapping(s) loaded (0 parse error(s))."))
		end)
	end)

	for name, case in pairs({
		["an unavailable catalogue"] = { { committed = false }, "The startup hotstring catalogue is unavailable" },
		["missing personal sources"] = { { receipt = { complete = false, unavailable = { "other", "personal-sources" } } },
			"Some hotstring sources are unavailable; 0 available mapping(s) loaded." },
		["missing autocorrection"] = { { receipt = { complete = false, unavailable = { "other" } } },
			"Common autocorrection is unavailable; 0 unrelated hotstring mapping(s) loaded." },
		["no receipt"] = { { receipt = "none" }, "Common autocorrection is unavailable" } }) do
		helpers.it("says so for " .. name, function()
			World.ready(case[1], function(world)
				helpers.assert_true(world.logged("warn", case[2]), case[2])
				helpers.assert_eq(world.logged("info", "parse error(s))."), false)
			end)
		end)
	end

	helpers.it("refuses to start with a magic key the catalogue cannot take", function()
		World.run({ prepare = function()
			package.loaded["hotstrings.engine.catalogue.config"].set_magic_key = function() return false end
		end }, function(world)
			helpers.assert_eq(world.exit, 1)
			helpers.assert_true(world.crash:find("magic key cannot be applied", 1, true) ~= nil)
		end)
	end)

	helpers.it("goes on with the default key when the layout is unread", function()
		World.ready({ prepare = function()
			local refresh = package.loaded["layouts.adapters.keyboard_layout"].refresh
			package.loaded["layouts.adapters.keyboard_layout"].refresh = function(...) refresh(...); return false end
		end }, function(world)
			helpers.assert_true(world.logged("warn", "Layout unresolved — the magic key keeps the manifest default."))
		end)
		World.ready({}, function(world)
			helpers.assert_eq(world.logged("warn", "Layout unresolved"), false)
		end)
	end)

	helpers.it("starts the dynamic rules with the magic key, their prefixes read on each load", function()
		noticed({}, function(world)
			helpers.assert_eq(world.called("dynamic.init")[1][1], { trigger_char = "★" })
			helpers.assert_true(world.logged("info", "Dynamic hotstrings initialized (3 rule(s))."))
			package.loaded["hotstrings.engine.dynamic.manager"].prefix_mappings = function() return "prefixes" end
			helpers.assert_eq(world.extra_mappings(), "prefixes")
		end, { "dynamic" })
	end)

	helpers.it("tells the AI context whether the AI is on", function()
		World.ready({}, function(world)
			world.type("ab")
			helpers.assert_eq(world.engine:ai_context():text(), "")
		end)
		noticed({}, function(world)
			world.type("ab")
			helpers.assert_eq(world.engine:ai_context():text(), "ab")
		end, { "prediction" })
	end)

	helpers.it("warns when the metrics cannot be stored", function()
		noticed({ metrics_ready = false }, function(world)
			helpers.assert_eq(world.sent, { { i18n().get("dialog.metrics.storage_unavailable"), "warning" } })
		end)
		noticed({}, function(world) helpers.assert_eq(world.sent, nil) end)
	end)
end)

helpers.describe("the catalogue it loads (2)", function()
	helpers.it("lets the metrics defer their background work to the loop", function()
		local given
		World.ready({ prepare = function()
			package.loaded["metrics.engine.keystats"].init = function(options) given = options; return true end
		end }, function()
			helpers.assert_eq(given.persistent_sqlite, true)
			helpers.assert_eq(given.defer, package.loaded["core.events.loop"].defer)
		end)
	end)
end)

helpers.describe("the tap-holds and the layout switch it sets up", function()
	helpers.it("hands the tap-holds the hook and their files", function()
		World.ready({}, function(world)
			local options = world.tap_hold
			helpers.assert_true(options.keyboard_hook == package.loaded["platform.input.keyboard_hook"])
			helpers.assert_eq({ options.user_path, options.config_path },
				{ world.root .. "/tap_hold.toml", world.root .. "/config.toml" })
			helpers.assert_eq(options.defaults_path,
				require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"))
			helpers.assert_eq(world.count("pause_layout_switch.init"), 1)
			helpers.assert_eq(world.count("terminal_chords.watch"), 0, "no action catalogue")
		end)
		noticed({ foreground = { appId = "gnome-terminal", windowTitle = "" } }, function(world)
			local app, classify = world.called("terminal_chords.watch")[1][1], world.called("terminal_chords.watch")[1][2]
			helpers.assert_eq({ app(), classify(app()) }, { "gnome-terminal", true })
		end, { "gestures", "lifecycle" })
	end)
end)
