--- tests/unit/diagnostics/ui/field_check/test_window_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Window Behaviour (Linux)
--- DESCRIPTION:
--- The one-click run: what is logged and shown, the busy and unusable paths,
--- the native services, and the identity and ports each of the five checks
--- hands the runner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local function with_window(extra, body)
	local logger, lines = Doubles.logger()
	local doubles = { ["core.logger.engine.shim"] = logger }
	for name, value in pairs(extra) do doubles[name] = value end
	Doubles.with(doubles, { "diagnostics.ui.field_check.window" }, function()
		body(require("diagnostics.ui.field_check.window"), lines)
	end)
end

local function services(world)
	world.notes, world.dialogs, world.copies, world.deferred = {}, {}, {}, {}
	return {
		translate = function(key) return key == "common.label_value" and "{1} : {2}" or "[" .. key .. "]" end,
		notify = function(message) world.notes[#world.notes + 1] = message end,
		dialog = function(...)
			world.dialogs[#world.dialogs + 1] = { ... }
			return world.answer
		end,
		copy = function(text)
			world.copies[#world.copies + 1] = text
			return world.copied
		end,
		defer = function(fn) world.deferred[#world.deferred + 1] = fn end,
		env = function() return world.env, world.env_err end,
	}
end

local function spec(world)
	return { label = "Demo Check", log = "demo", check_id = "demo", title_key = "t.key", unusable_step = "demo_env",
		steps = function(env, report, finish)
			world.seen_env = env
			world.finish, world.report = finish, report
			if world.steps then world.steps(env, report, finish) end
		end }
end

helpers.describe("field check window behaviour", function()
	helpers.it("runs the steps over the environment, logs the record once and shows it", function()
		with_window({}, function(Window, lines)
			local world = { env = { e = 1 }, answer = true, copied = true }
			local runner = Window.new(spec(world))
			helpers.assert_eq(runner.title_key, "t.key")
			helpers.assert_eq(runner.is_running(), false)
			local env = services(world)
			helpers.assert_eq(runner.run(env), true)
			helpers.assert_eq(runner.is_running(), true)
			helpers.assert_true(rawequal(world.seen_env, world.env))
			helpers.assert_eq(lines, { "start: Demo Check started…" })
			world.report.step("one", "pass", "v")
			world.finish()
			world.finish()
			helpers.assert_eq(runner.is_running(), false)
			helpers.assert_eq(lines, { "start: Demo Check started…",
				"evidence: Demo Check result: check=demo verdict=pass steps=1 one=pass:v",
				"success: Demo Check finished: pass." })
			helpers.assert_eq(#world.deferred, 1, "the dialog waits for a fresh turn")
			helpers.assert_eq(#world.dialogs, 0)
			world.deferred[1]()
			helpers.assert_eq(world.dialogs[1][1], "[t.key]")
			helpers.assert_eq(world.dialogs[1][3], "[field_check.copy]")
			helpers.assert_eq(world.dialogs[1][4], "[field_check.close]")
			helpers.assert_contains(world.dialogs[1][2], "[field_check.verdict_pass]")
			helpers.assert_eq(world.copies, { world.dialogs[1][2] })
			helpers.assert_eq(world.notes, { "[field_check.copied]" })
			helpers.assert_eq(lines[#lines], "info: Report copy done.")
		end)
	end)

	helpers.it("copies nothing on close, and only says copied when the clipboard took it", function()
		with_window({}, function(Window, lines)
			local world = { answer = false, copied = true }
			local env = services(world)
			Window.show_report(env, "demo", "t.key", "TEXT")
			world.deferred[1]()
			helpers.assert_eq(world.copies, {})
			helpers.assert_eq(world.notes, {})
			world.answer, world.copied = true, false
			Window.show_report(env, "demo", "t.key", "TEXT")
			world.deferred[2]()
			helpers.assert_eq(world.copies, { "TEXT" })
			helpers.assert_eq(world.notes, {})
			helpers.assert_eq(lines[#lines], "info: Report copy refused.")
		end)
	end)

	helpers.it("fails a run and logs it", function()
		with_window({}, function(Window, lines)
			local world = { env = {}, steps = function(_, report, finish)
				report.step("bad", "fail")
				finish()
			end }
			Window.new(spec(world)).run(services(world))
			helpers.assert_eq(lines[3], "success: Demo Check finished: fail.")
		end)
	end)

	helpers.it("refuses a second run while one is pending, saying so", function()
		with_window({}, function(Window, lines)
			local world = { env = {} }
			local runner = Window.new(spec(world))
			local env = services(world)
			runner.run(env)
			helpers.assert_eq(runner.run(env), false)
			helpers.assert_eq(world.notes, { "[field_check.busy]" })
			helpers.assert_eq(lines[#lines], "warn: Demo Check refused: another one is still running.")
			runner._reset()
			helpers.assert_eq(runner.is_running(), false)
			helpers.assert_eq(runner.run(env), true)
		end)
	end)
end)

helpers.describe("field check window behaviour", function()
	helpers.it("records the unusable step for a missing or raising environment", function()
		with_window({}, function(Window, lines)
			for _, case in ipairs({ { env_err = "no display" }, { raises = true } }) do
				local world = { env_err = case.env_err }
				local env = services(world)
				if case.raises then env.env = function() error("no display", 0) end end
				local runner, result = Window.new(spec(world)), nil
				helpers.assert_eq(runner.run_headless(function(value) result = value end, env), true)
				helpers.assert_eq(result.steps, { { id = "demo_env", state = "fail", value = "unusable" } })
				helpers.assert_eq(result.passed, false)
				helpers.assert_eq(runner.is_running(), false)
				helpers.assert_nil(world.seen_env)
				local found
				for _, line in ipairs(lines) do
					if line == "error: The demo check is unusable: no display." then found = true end
				end
				helpers.assert_true(found)
			end
		end)
	end)

	helpers.it("settles a raising check as internal_error, once", function()
		with_window({}, function(Window, lines)
			local world = { env = {}, steps = function() error("kaput", 0) end }
			local results = {}
			Window.new(spec(world)).run_headless(function(value) results[#results + 1] = value end, services(world))
			helpers.assert_eq(#results, 1)
			helpers.assert_eq(results[1].steps, { { id = "internal_error", state = "fail", value = "raised" } })
			helpers.assert_eq(lines[2], "error: Demo Check raised: kaput")

			world.steps = function(_, report)
				report.step("internal_error", "fail", "already")
				error("again", 0)
			end
			Window.new(spec(world)).run_headless(function(value) results[#results + 1] = value end, services(world))
			helpers.assert_eq(results[2].steps, { { id = "internal_error", state = "fail", value = "already" } })
		end)
	end)

	helpers.it("needs a result callback for a headless run", function()
		with_window({}, function(Window)
			local ok, err = pcall(Window.new(spec({})).run_headless, nil, {})
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "a headless field check needs its result callback")
		end)
	end)
end)

helpers.describe("field check window behaviour", function()
	helpers.it("builds native services over the daemon's owners", function()
		local world = { commands = {} }
		local shell = {
			quote = function(text) return "'" .. text .. "'" end,
			exec_checked = function(command) world.commands[#world.commands + 1] = command; return world.ok end,
		}
		with_window({
			["core.i18n.engine.i18n"] = { get = function(key) return "g:" .. key end, has = function() return false end },
			["core.process.adapters.shell_runner"] = shell,
			["platform.focus.application_notifier"] = { send = function(message, opts)
				world.sent = { message, opts }
				return "delivered"
			end },
			["core.ui.ui.native_dialog"] = { command = function() return "zenity" end },
			["core.ui._generated.window_titles"] = { compose = function(title) return "App " .. title end },
			["core.ui.ui.modal"] = { run = function(fn)
				world.modal = (world.modal or 0) + 1
				return fn()
			end },
			["clipboard.adapters.clipboard"] = { write = function(text) world.copy = text; return "written" end },
			["core.events.loop"] = { defer = function(fn, ms) world.deferred = { fn, ms }; return "timer" end },
		}, function(Window)
			local the_env = function() end
			local native = Window.native_services({ env = the_env })
			helpers.assert_true(rawequal(native.env, the_env))
			helpers.assert_nil(Window.native_services(nil).env)
			helpers.assert_eq(native.translate("field_check.value.zz"), "field_check.value.zz")
			helpers.assert_eq(native.translate("other"), "g:other")
			helpers.assert_eq(native.notify("m"), "delivered")
			helpers.assert_eq(world.sent, { "m", { level = "info" } })
			world.ok = true
			helpers.assert_eq(native.dialog("T", "body", "Yes", "No"), true)
			helpers.assert_eq(world.commands[1], "zenity --question --no-markup --title='App T' --text='body'"
				.. " --ok-label='Yes' --cancel-label='No'")
			helpers.assert_eq(world.modal, 1)
			world.ok = 1
			helpers.assert_eq(native.dialog("T", "b", "Y", "N"), false, "only true is a yes")
			helpers.assert_eq(native.copy("c"), "written")
			helpers.assert_eq(world.copy, "c")
			local fn = function() end
			helpers.assert_eq(native.defer(fn), "timer")
			helpers.assert_eq(world.deferred, { fn, 0 })
		end)
	end)
end)

helpers.describe("field check specs behaviour", function()
	--- Loads one check module over a runner that keeps its spec.
	local function spec_of(module, extra, body)
		local captured
		local doubles = { ["diagnostics.ui.field_check.window"] = { new = function(value)
			captured = value
			return { spec = value }
		end } }
		for name, value in pairs(extra) do doubles[name] = value end
		Doubles.with(doubles, { module }, function()
			local runner = require(module)
			assert(runner.spec == captured, "the module returns the runner")
			body(captured)
		end)
	end

	--- An engine double whose run records its arguments.
	local function engine(seen)
		return { run = function(...) seen.run = { ... } end, CHECK_ID = "composer_id" }
	end

	helpers.it("wires the setup, tray and session checks to their engines and ports", function()
		for _, case in ipairs({
			{ "setup", "Setup check", "setup_ports" }, { "tray", "Tray check", "tray_ports" },
			{ "session", "Session check", "session_ports" },
		}) do
			local name, seen = case[1], {}
			local extra = {
				["diagnostics.engine.field_check." .. name .. "_check"] = engine(seen),
				["diagnostics.adapters." .. name .. "_check_ports"] = { new = function(check)
					seen.check = check
					return "ports-" .. name
				end },
			}
			spec_of("diagnostics.ui.field_check." .. name .. "_check", extra, function(value)
				helpers.assert_eq({ value.label, value.log, value.check_id, value.title_key, value.unusable_step },
					{ case[2], "diagnostics.ui.field_check." .. name .. "_check", name,
						"field_check." .. name .. ".title", case[3] })
				helpers.assert_eq(value.env(), "ports-" .. name)
				helpers.assert_eq(seen.check, name)
				value.steps("e", "r", "f")
				helpers.assert_eq(seen.run, { "e", "r", "f" })
			end)
		end
	end)

	helpers.it("wires the network check to the shared steps and this driver's ports", function()
		local seen = {}
		local extra = {
			["core.network.engine.field_check_network"] = engine(seen),
			["core.network.adapters.check_ports"] = { new = function() return "net-ports" end },
		}
		spec_of("diagnostics.ui.field_check.network_check", extra, function(value)
			helpers.assert_eq({ value.label, value.log, value.check_id, value.title_key, value.unusable_step },
				{ "Network check", "network_check", "network", "menu.debug.field_check_network", "proxy_settings" })
			helpers.assert_eq(value.env(), "net-ports")
			value.steps("e", "r", "f")
			helpers.assert_eq(seen.run, { "e", "r", "f" })
		end)
	end)

	helpers.it("wires the composer check to the shared steps and this driver's environment", function()
		local seen = {}
		local extra = {
			["layouts.engine.composer.check_core"] = engine(seen),
			["layouts.engine.composer.check"] = { env = function() return "composer-env" end },
		}
		spec_of("diagnostics.ui.field_check.composer_check", extra, function(value)
			helpers.assert_eq({ value.label, value.log, value.check_id, value.title_key, value.unusable_step },
				{ "Composer check", "diagnostics.ui.field_check.composer_check", "composer_id",
					"menu.debug.composer_check", "composer_fixture" })
			helpers.assert_eq(value.env(), "composer-env")
			value.steps("e", "r", "f")
			helpers.assert_eq(seen.run, { "e", "r", "f" })
		end)
	end)
end)
