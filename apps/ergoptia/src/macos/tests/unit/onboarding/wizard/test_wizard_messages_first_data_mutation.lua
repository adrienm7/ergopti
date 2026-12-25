--- tests/unit/onboarding/wizard/test_wizard_messages_first_data_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Message Behaviour Tests, first data
--- DESCRIPTION:
--- Posts page messages to the real wizard over recording fakes and compares
--- every payload it publishes back: the first data of the page, live locale
--- previews, the folder picker, the existing-configuration import and the
--- scheduling of the first delivery.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.wizard_messages_mutation_fixture")

local with_wizard = F.with_wizard
local CONFIG = F.CONFIG
local TAP_HOLD = F.TAP_HOLD
local VALUES = F.VALUES
local scripts = F.scripts
local last_script = F.last_script
local ready = F.ready
local retries = F.retries
local opened_log = F.opened_log

local function onboarding_wizard_first_data_cases_1()
	helpers.it("sends the locale, folders, capabilities and values in force, then retitles", function()
		with_wizard(function(wizard, ctx)
			ctx.files[CONFIG] = "toml"
			ctx.open()
			ctx.post({ action = "ready" })
			helpers.assert_eq(ctx.drain(), { opened_log("ready") })
			local work = ctx.deferred[1]
			helpers.assert_eq(work.delay, 0.05)
			helpers.assert_eq(work.label, "onboarding.ready")
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(ctx.drain(), { "report " .. TAP_HOLD, "debug Injecting initData into onboarding webview…",
				"js initData", "title Setup" })
			helpers.assert_eq(last_script(ctx).payload, {
				platform = "macos",
				capabilities = { gesture_registration = false, literal_absolute_paths = true, number_row_live = true },
				locale = "en",
				strings = ctx.strings.en,
				locales = { "en", "fr" },
				default_config_dir = "/default/",
				empty_config_dir = "/cfg/",
				config_dir = "/cfg/",
				magic_key_default = "★",
				current = VALUES,
				metrics_path = "<metrics of /cfg/>",
				import_detected = { { id = "espanso" } },
			})
		end)
	end)

	helpers.it("leaves the folder field empty on the default folder", function()
		with_wizard(function(_, ctx)
			ctx.menu_dir, ctx.default_dir = "/default/", "/default/"
			ready(ctx)
			helpers.assert_eq(last_script(ctx).payload.config_dir, "")
			helpers.assert_eq(last_script(ctx).payload.metrics_path, "<metrics of /cfg/>")
		end)
	end)

	for label, case in pairs({
		["raise"] = { function(menu) menu.get_config_dir = function() error("x") end
			menu.get_default_config_dir = function() error("x") end end, "", "" },
		["answer no text"] = { function(menu) menu.get_config_dir = function() return 4 end
			menu.get_default_config_dir = function() return 5 end end, "", "" },
		["have no default getter"] = { function(menu) menu.get_default_config_dir = nil end, "/cfg/", "" },
		["are unavailable"] = { function() package.loaded["settings.ui.menu.paths"] = false end, "", "" },
	}) do
		helpers.it("sends blank folders when the resolver getters " .. label, function()
			with_wizard(function(_, ctx)
				local name = "settings.ui.menu.paths"
				local previous = package.preload[name]
				case[1](ctx.menu_paths)
				if not package.loaded[name] then
					package.loaded[name] = nil
					package.preload[name] = function() error("unavailable") end
				end
				local ran, err = pcall(ready, ctx)
				package.preload[name] = previous
				helpers.assert_eq(ran, true, tostring(err))
				helpers.assert_eq(last_script(ctx).payload.config_dir, case[2])
				helpers.assert_eq(last_script(ctx).payload.default_config_dir, case[3])
			end)
		end)
	end
end

local function onboarding_wizard_first_data_cases_2()
	for _, case in ipairs({
		{ "/cfg/hammerspoon/config.toml", "/cfg/" },
		{ "/cfg/other/config.toml", "/cfg/other/" },
		{ "/config.toml", "/" },
	}) do
		helpers.it("names the folder an empty field keeps for " .. case[1], function()
			with_wizard(function(_, ctx)
				ctx.open(case[1])
				ctx.post({ action = "ready" })
				ctx.run_deferred("onboarding.ready")
				helpers.assert_eq(last_script(ctx).payload.empty_config_dir, case[2])
			end)
		end)
	end

	for _, path in ipairs({ "rel/hammerspoon/config.toml", "/a\0b/config.toml" }) do
		helpers.it("sends nothing without an absolute folder to keep, " .. path:gsub("%z", "0"), function()
			with_wizard(function(_, ctx)
				ctx.open(path)
				ctx.post({ action = "ready" })
				ctx.run_deferred("onboarding.ready")
				helpers.assert_eq(#scripts(ctx), 0)
				helpers.assert_eq(ctx.lines("error"),
					{ "error Onboarding empty configuration folder unresolved for the captured source." })
			end)
		end)
	end

	helpers.it("sends nothing when the metrics folder cannot be resolved, and retries on reopen", function()
		with_wizard(function(wizard, ctx)
			ctx.metrics_error = "no folder"
			ready(ctx)
			helpers.assert_eq(#scripts(ctx), 0)
			helpers.assert_eq(ctx.lines("error"), { "error Onboarding metrics path unresolved: no folder." })
			ctx.metrics_error = nil
			helpers.assert_eq(retries(wizard, ctx), "onboarding.reopen")
			ctx.run_deferred("onboarding.reopen")
			helpers.assert_eq(last_script(ctx).name, "initData")
			helpers.assert_eq(retries(wizard, ctx), false, "a delivered page is not sent again")
		end)
	end)

	helpers.it("sends nothing without strings or readable values", function()
		for _, break_it in ipairs({
			function(ctx) ctx.strings.en = nil end,
			function(ctx) ctx.report = function() return nil, "unsafe" end end,
		}) do
			with_wizard(function(wizard, ctx)
				break_it(ctx)
				ready(ctx)
				helpers.assert_eq(#scripts(ctx), 0)
				helpers.assert_eq(retries(wizard, ctx), "onboarding.reopen")
			end)
		end
	end)
end

local function onboarding_wizard_first_data_cases_3()
	for _, stage in ipairs({ "values", "magic key", "import detection" }) do
		helpers.it("sends nothing when the source changes during the " .. stage .. " read", function()
			with_wizard(function(wizard, ctx)
				local moved, detections = false, 0
				ctx.on_detected = function() detections = detections + 1 end
				local function move()
					if not moved then moved = true; wizard.run("/other/hammerspoon/config.toml") end
				end
				if stage == "values" then ctx.report = function() move(); return { keys = {} } end
				elseif stage == "magic key" then
					package.loaded["hotstrings.engine.magic_key_display"].layout_default = function() move(); return "★" end
				else ctx.on_detected = function() detections = detections + 1; move() end end
				ready(ctx)
				helpers.assert_eq(moved, true)
				helpers.assert_eq(detections, stage == "import detection" and 1 or 0)
				helpers.assert_eq(#scripts(ctx), 0)
				helpers.assert_eq(ctx.lines("Injecting initData"), {})
				if stage == "magic key" then helpers.assert_eq(ctx.reads, {}, "the old source is not read") end
			end)
		end)
	end

	for _, stage in ipairs({ "strings", "magic key", "values", "import detection" }) do
		helpers.it("stops when the window closes during the " .. stage .. " read", function()
			with_wizard(function(_, ctx)
				local function close() ctx.view.spec.on_close() end
				local detections = 0
				ctx.on_detected = function() detections = detections + 1 end
				if stage == "strings" then ctx.on_strings = close
				elseif stage == "magic key" then
					package.loaded["hotstrings.engine.magic_key_display"].layout_default = function() close(); return "★" end
				elseif stage == "values" then ctx.report = function() close(); return { keys = {} } end
				else ctx.on_detected = function() detections = detections + 1; close() end end
				ready(ctx)
				helpers.assert_eq(detections, stage == "import detection" and 1 or 0)
				helpers.assert_eq(#scripts(ctx), 0)
				helpers.assert_eq(ctx.lines("title"), {})
				if stage == "magic key" then helpers.assert_eq(ctx.reads, {}) end
			end)
		end)
	end
end

local function onboarding_first_delivery_scheduling_cases_1()
	helpers.it("keeps one pending delivery for repeated readiness", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			ctx.view.spec.on_navigation("didFinishNavigation")
			helpers.assert_eq(#ctx.deferred, 1)
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(#scripts(ctx), 1)
			ctx.post({ action = "ready" })
			helpers.assert_eq(#ctx.deferred, 1, "a later readiness is delivered again")
		end)
	end)

	helpers.it("binds a delivery requested while the window was still being created", function()
		with_wizard(function(wizard, ctx)
			ctx.build = function(view)
				view.spec.on_navigation("didFinishNavigation")
				return view
			end
			wizard.run(CONFIG)
			ctx.run_deferred("onboarding.navigation")
			helpers.assert_eq(#scripts(ctx), 1)
		end)
	end)

	for _, answer in ipairs({ false, 1 }) do
		helpers.it("keeps the retry when scheduling answers " .. tostring(answer), function()
			with_wizard(function(wizard, ctx)
				ctx.open()
				ctx.defer = function() return answer end
				ctx.post({ action = "ready" })
				ctx.defer = nil
				helpers.assert_eq(#ctx.deferred, 0)
				helpers.assert_eq(retries(wizard, ctx), "onboarding.reopen")
				ctx.run_deferred("onboarding.reopen")
				helpers.assert_eq(#scripts(ctx), 1)
			end)
		end)
	end

	helpers.it("raises a scheduling failure and keeps the retry", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.defer = function() error("scheduler gone", 0) end
			local ok, err = pcall(ctx.post, { action = "ready" })
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "scheduler gone")
			ctx.defer = nil
			helpers.assert_eq(retries(wizard, ctx), "onboarding.reopen")
		end)
	end)

	helpers.it("does not retry a delivery for another source", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.defer = function() return false end
			ctx.post({ action = "ready" })
			ctx.defer = nil
			wizard.run("/other/hammerspoon/config.toml")
			helpers.assert_eq(#ctx.deferred, 0)
		end)
	end)
end

local function onboarding_first_delivery_scheduling_cases_2()
	helpers.it("drops a pending delivery once the source moved, then delivers the new one", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			wizard.run("/other/hammerspoon/config.toml")
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(#scripts(ctx), 0)
			ctx.post({ action = "ready" })
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(last_script(ctx).payload.empty_config_dir, "/other/")
		end)
	end)

	helpers.it("reads nothing for a pending delivery whose source moved", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			wizard.run("/other/hammerspoon/config.toml")
			local reads = 0
			ctx.on_strings = function() reads = reads + 1 end
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(reads, 0)
		end)
	end)

	helpers.it("retargets the pending delivery when readiness is repeated after a move", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			wizard.run("/other/hammerspoon/config.toml")
			ctx.post({ action = "ready" })
			helpers.assert_eq(#ctx.deferred, 1)
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(last_script(ctx).payload.empty_config_dir, "/other/")
		end)
	end)

	helpers.it("ignores the late work of a scheduling it was refused", function()
		with_wizard(function(_, ctx)
			local late
			ctx.open()
			ctx.defer = function(work) late = work; return false end
			ctx.post({ action = "ready" })
			ctx.defer = nil
			ctx.post({ action = "ready" })
			late.fn()
			helpers.assert_eq(ctx.reads, {})
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(#scripts(ctx), 1)
		end)
	end)

	helpers.it("drops a pending delivery once the window closed", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			ctx.view.spec.on_close()
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(#scripts(ctx), 0)
			helpers.assert_eq(ctx.reads, {})
		end)
	end)
end

local function onboarding_first_delivery_scheduling_cases_3()
	helpers.it("raises a delivery failure and allows another", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			ctx.on_strings = function() error("strings broke", 0) end
			local ok, err = pcall(ctx.run_deferred, "onboarding.ready")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "strings broke")
			ctx.on_strings = nil
			helpers.assert_eq(retries(wizard, ctx), "onboarding.reopen")
			ctx.run_deferred("onboarding.reopen")
			helpers.assert_eq(#scripts(ctx), 1)
		end)
	end)

	helpers.it("merges a readiness received during the delivery of the same source", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			ctx.on_detected = function() ctx.on_detected = nil; ctx.post({ action = "ready" }) end
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(#scripts(ctx), 1)
			helpers.assert_eq(#ctx.deferred, 0)
			helpers.assert_eq(retries(wizard, ctx), false)
		end)
	end)

	helpers.it("follows up with a source requested during a delivery", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			ctx.on_detected = function()
				ctx.on_detected = nil
				wizard.run("/other/hammerspoon/config.toml")
				ctx.view.spec.on_navigation("didFinishNavigation")
			end
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(#scripts(ctx), 0)
			helpers.assert_eq(#ctx.deferred, 1)
			helpers.assert_eq(ctx.deferred[1].label, "onboarding.navigation")
			ctx.run_deferred("onboarding.navigation")
			helpers.assert_eq(last_script(ctx).payload.empty_config_dir, "/other/")
		end)
	end)

	helpers.it("drops a follow-up the page took back", function()
		with_wizard(function(wizard, ctx)
			ctx.open()
			ctx.post({ action = "ready" })
			ctx.on_detected = function()
				ctx.on_detected = nil
				wizard.run("/other/hammerspoon/config.toml")
				ctx.post({ action = "ready" })
				wizard.run(CONFIG)
				ctx.post({ action = "ready" })
			end
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(#scripts(ctx), 1)
			helpers.assert_eq(#ctx.deferred, 0)
			helpers.assert_eq(retries(wizard, ctx), false)
			wizard.run("/other/hammerspoon/config.toml")
			helpers.assert_eq(#ctx.deferred, 0, "the dropped source is not retried either")
		end)
	end)
end

helpers.describe("onboarding wizard first data", function()
	onboarding_wizard_first_data_cases_1()
	onboarding_wizard_first_data_cases_2()
	onboarding_wizard_first_data_cases_3()
end)

helpers.describe("onboarding first delivery scheduling", function()
	onboarding_first_delivery_scheduling_cases_1()
	onboarding_first_delivery_scheduling_cases_2()
	onboarding_first_delivery_scheduling_cases_3()
end)
