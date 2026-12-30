--- tests/unit/onboarding/wizard/test_wizard_messages_page_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Message Behaviour Tests, page
--- DESCRIPTION:
--- Posts page messages to the real wizard over recording fakes and compares
--- every payload it publishes back: the first data of the page, live locale
--- previews, the folder picker, the existing-configuration import and the
--- scheduling of the first delivery.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.wizard_messages_mutation_fixture")

local Json = F.Json
local with_wizard = F.with_wizard
local CONFIG = F.CONFIG
local CHOSEN = F.CHOSEN
local scripts = F.scripts
local last_script = F.last_script
local opened_log = F.opened_log
local preview = F.preview
local prompt = F.prompt
local KEY = F.KEY
local load_config = F.load_config
local with_config = F.with_config
local failure = F.failure
local ABSENT = F.ABSENT

local function onboarding_script_delivery_cases_1()
	helpers.it("previews a shipped locale and retitles the window", function()
		with_wizard(function(_, ctx)
			ctx.open()
			preview(ctx)
			helpers.assert_eq(ctx.drain(), { opened_log("previewLocale"),
				"debug Injecting strings for locale 'fr'…", "js applyStrings", "title Accueil" })
			helpers.assert_eq(last_script(ctx).payload, { locale = "fr", strings = ctx.strings.fr })
			last_script(ctx).done(nil, nil)
			helpers.assert_eq(ctx.drain(), { "debug Onboarding JavaScript completed (applyStrings)." })
			last_script(ctx).done(nil, "script failed")
			helpers.assert_eq(ctx.drain(), {}, "one completion per submission")
		end)
	end)

	helpers.it("keys the title by its locale key when the locale lacks it", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.strings.fr = { hello = "x" }
			preview(ctx)
			helpers.assert_eq(ctx.lines("title"), { "title onboarding.window_title" })
		end)
	end)

	helpers.it("publishes nothing for a locale it cannot read", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.strings.fr = nil
			preview(ctx)
			helpers.assert_eq(ctx.drain(), { opened_log("previewLocale") })
		end)
	end)

	helpers.it("publishes nothing when the window closes while the locale is read", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.on_strings = function() ctx.view.spec.on_close() end
			preview(ctx)
			helpers.assert_eq(ctx.lines("title"), {})
			helpers.assert_eq(#scripts(ctx), 0)
		end)
	end)

	for _, code in ipairs({ "xx", 4 }) do
		helpers.it("refuses to preview or record the locale " .. tostring(code), function()
			with_wizard(function(_, ctx)
				ctx.open()
				ctx.strings[code] = {}
				ctx.post({ action = "previewLocale", locale = code })
				ctx.post({ action = "localeSelected", locale = code })
				helpers.assert_eq(ctx.drain(), {
					opened_log("previewLocale"),
					"warn previewLocale refused — '" .. tostring(code) .. "' is not a shipped locale.",
					opened_log("localeSelected"),
					"warn localeSelected refused — '" .. tostring(code) .. "' is not a shipped locale." })
			end)
		end)
	end

	helpers.it("cannot retitle without the factory seam", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.builder.set_window_title = nil
			preview(ctx)
			helpers.assert_eq(ctx.lines("error"),
				{ "error Onboarding window title cannot follow the locale; ui_builder is unavailable." })
			ctx.drain()
			package.loaded["core.ui.ui.builder"] = 5
			preview(ctx)
			helpers.assert_eq(#ctx.lines("cannot follow the locale"), 1)
		end)
	end)
end

local function onboarding_script_delivery_cases_2()
	helpers.it("keeps the old title when the window closed during the submission", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.submit = function(view) view.spec.on_close(); return view end
			preview(ctx)
			helpers.assert_eq(ctx.lines("title"), {})
			helpers.assert_eq(ctx.lines("error"), {})
		end)
	end)

	for _, case in ipairs({
		{ "is refused", function() return nil end, "submission refused" },
		{ "answers another view", function() return {} end, "submission refused" },
		{ "raises", function() error("native") end, "submission raised" },
	}) do
		helpers.it("reports once a submission that " .. case[1], function()
			with_wizard(function(_, ctx)
				ctx.open()
				ctx.submit = case[2]
				preview(ctx)
				preview(ctx)
				helpers.assert_eq(ctx.lines("error"), {
					"error Onboarding JavaScript " .. case[3] .. " (applyStrings; content withheld; repeats suppressed)." })
				ctx.drain()
				last_script(ctx).done(nil, nil)
				helpers.assert_eq(ctx.drain(), {}, "a refused submission has no completion")
			end)
		end)
	end

	helpers.it("reports an execution failure once per method, synchronous or not", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.submit = function(view, entry)
				entry.done(nil, "script failed")
				entry.done(nil, nil)
				return view
			end
			preview(ctx)
			preview(ctx)
			local failed = "error Onboarding JavaScript execution failed (applyStrings; content withheld; repeats suppressed)."
			helpers.assert_eq(ctx.lines("JavaScript"), { failed })
			ctx.post({ action = "resolveMetricsPath", request = 1, config_dir = "/a" })
			helpers.assert_eq(ctx.lines("JavaScript")[2],
				"error Onboarding JavaScript execution failed (setMetricsPath; content withheld; repeats suppressed).")
		end)
	end)

	helpers.it("accepts a synchronous success", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.submit = function(view, entry) entry.done(nil, nil); return view end
			preview(ctx)
			helpers.assert_eq(ctx.lines("JavaScript"), { "debug Onboarding JavaScript completed (applyStrings)." })
		end)
	end)

	helpers.it("logs no success after the window closed", function()
		with_wizard(function(_, ctx)
			ctx.open()
			preview(ctx)
			ctx.view.spec.on_close()
			ctx.drain()
			last_script(ctx).done(nil, nil)
			helpers.assert_eq(ctx.drain(), {})
		end)
	end)
end

local function onboarding_script_delivery_cases_3()
	helpers.it("drops an early completion of a submission it then refuses", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.submit = function(_, entry) entry.done(nil, "script failed"); return nil end
			preview(ctx)
			helpers.assert_eq(ctx.lines("JavaScript"),
				{ "error Onboarding JavaScript submission refused (applyStrings; content withheld; repeats suppressed)." })
		end)
	end)

	helpers.it("reports no encoding failure once the window closed during it", function()
		with_wizard(function(_, ctx)
			ctx.open()
			local native = Json.encode
			Json.encode = function() ctx.view.spec.on_close(); return nil end
			local ran, err = pcall(function() preview(ctx) end)
			Json.encode = native
			helpers.assert_eq(ran, true, tostring(err))
			helpers.assert_eq(ctx.lines("error"), {})
		end)
	end)

	helpers.it("says nothing of a completion after the window closed", function()
		with_wizard(function(_, ctx)
			ctx.open()
			preview(ctx)
			ctx.view.spec.on_close()
			ctx.drain()
			last_script(ctx).done(nil, "script failed")
			helpers.assert_eq(ctx.drain(), {})
		end)
	end)

	for label, encode in pairs({
		["raises"] = function() error("cycle") end,
		["answers no text"] = function() return 4 end,
		["answers only blanks"] = function() return "  \n" end,
		["answers nothing"] = function() return "" end,
	}) do
		helpers.it("submits nothing when the encoder " .. label, function()
			with_wizard(function(_, ctx)
				ctx.open()
				local native = Json.encode
				Json.encode = encode
				local ran, err = pcall(function() preview(ctx) end)
				Json.encode = native
				helpers.assert_eq(ran, true, tostring(err))
				helpers.assert_eq(#scripts(ctx), 0)
				helpers.assert_eq(ctx.lines("error"),
					{ "error Onboarding JavaScript encoding failed (applyStrings; content withheld; repeats suppressed)." })
			end)
		end)
	end
end

local function onboarding_page_choices_cases_1()
	helpers.it("saves a known reading preference", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.post({ action = "setReadingPreference", name = "font", value = "serif" })
			helpers.assert_eq(ctx.drain(), { opened_log("setReadingPreference"), "reading font-module serif" })
			ctx.post({ action = "setReadingPreference", name = "colour", value = "red" })
			helpers.assert_eq(ctx.drain(), { opened_log("setReadingPreference"),
				"warn setReadingPreference refused — 'colour' is not a reading choice." })
		end)
	end)

	helpers.it("ignores an unknown action and reports a finish without answers", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.post({ action = "dance" })
			helpers.assert_eq(ctx.drain(), { opened_log("dance") })
			ctx.post({ action = "finish", answers = "yes" })
			helpers.assert_eq(ctx.drain(), { opened_log("finish"), "error finish message missing answers table." })
		end)
	end)

	helpers.it("speaks the chosen language without switching the script", function()
		with_wizard(function(wizard, ctx)
			ctx.strings.fr[KEY] = "Choisir"
			ctx.strings.en[KEY] = "from the file"
			ctx.open()
			helpers.assert_eq(prompt(ctx), "pick [] en:" .. KEY)
			ctx.post({ action = "localeSelected", locale = "en" })
			helpers.assert_eq(prompt(ctx), "pick [] en:" .. KEY, "the running language uses the running lookup")
			ctx.drain()
			ctx.post({ action = "localeSelected", locale = "fr" })
			helpers.assert_eq(ctx.drain(), { opened_log("localeSelected"), "info Onboarding locale chosen: 'fr'." })
			helpers.assert_eq(ctx.locale, "en")
			helpers.assert_eq(prompt(ctx), "pick [] Choisir")
			ctx.strings.fr[KEY] = ""
			helpers.assert_eq(prompt(ctx), "pick [] en:" .. KEY)
			ctx.strings.fr[KEY] = 4
			helpers.assert_eq(prompt(ctx), "pick [] en:" .. KEY)
			ctx.strings.fr = nil
			helpers.assert_eq(prompt(ctx), "pick [] en:" .. KEY)
			ctx.view.spec.on_close()
			ctx.strings.fr = { [KEY] = "Choisir" }
			ctx.open()
			helpers.assert_eq(prompt(ctx), "pick [] en:" .. KEY, "a new wizard forgets the choice")
			wizard.run(CONFIG)
		end)
	end)

	helpers.it("sends the first data in the chosen language", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.post({ action = "localeSelected", locale = "fr" })
			ctx.post({ action = "ready" })
			ctx.run_deferred("onboarding.ready")
			helpers.assert_eq(last_script(ctx).payload.locale, "fr")
			helpers.assert_eq(last_script(ctx).payload.strings, ctx.strings.fr)
			helpers.assert_eq(ctx.lines("title"), { "title Accueil" })
		end)
	end)
end

local function onboarding_page_choices_cases_2()
	helpers.it("sends the picked folder to the page", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.post({ action = "pickConfigDir", current = "/seed" })
			helpers.assert_eq(ctx.drain(), { opened_log("pickConfigDir"), "pick [/seed] en:" .. KEY,
				"debug pickConfigDir: folder chosen.", "js setConfigDir" })
			helpers.assert_eq(last_script(ctx).payload, "/picked/")
			for _, case in ipairs({ { "", "folder chosen" }, { false, "cancelled" } }) do
				ctx.pick = function() return case[1] end
				ctx.post({ action = "pickConfigDir", current = 4 })
				helpers.assert_eq(ctx.drain(), { opened_log("pickConfigDir"), "pick [] en:" .. KEY,
					"debug pickConfigDir: " .. case[2] .. "." })
			end
			ctx.pick = function() error("no dialog", 0) end
			ctx.post({ action = "pickConfigDir" })
			helpers.assert_eq(ctx.drain(), { opened_log("pickConfigDir"), "pick [] en:" .. KEY,
				"error pickConfigDir: the native folder picker failed: no dialog." })
		end)
	end)

	for label, break_it in pairs({
		["has no picker"] = function(ctx) ctx.menu_paths.pick_config_dir = nil end,
		["is no table"] = function() package.loaded["settings.ui.menu.paths"] = "paths" end,
		["is a number"] = function() package.loaded["settings.ui.menu.paths"] = 5 end,
	}) do
		helpers.it("reports a folder resolver that " .. label, function()
			with_wizard(function(_, ctx)
				ctx.open()
				break_it(ctx)
				ctx.post({ action = "pickConfigDir" })
				helpers.assert_eq(ctx.drain(),
					{ opened_log("pickConfigDir"), "error pickConfigDir: the native folder picker is unavailable." })
			end)
		end)
	end

	helpers.it("answers the metrics path of the typed folder with its request", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.post({ action = "resolveMetricsPath", request = 7, config_dir = "/typed" })
			helpers.assert_eq(last_script(ctx).name, "setMetricsPath")
			helpers.assert_eq(last_script(ctx).payload, { request = 7, path = "<metrics of /typed>" })
			ctx.drain()
			ctx.post({ action = "resolveMetricsPath", request = "7" })
			helpers.assert_eq(ctx.drain(),
				{ opened_log("resolveMetricsPath"), "error resolveMetricsPath: request number missing." })
			ctx.metrics_error = "no folder"
			ctx.post({ action = "resolveMetricsPath", request = 8 })
			helpers.assert_eq(ctx.drain(), { opened_log("resolveMetricsPath"),
				"error resolveMetricsPath: metrics path unresolved: no folder." })
		end)
	end)
end

local function onboarding_existing_configuration_cases_1()
	helpers.it("reads the chosen folder and echoes the request", function()
		with_config(function(_, ctx)
			for _, folder in ipairs({ "/chosen", "/chosen/" }) do
				load_config(ctx, folder)
				helpers.assert_eq(last_script(ctx).name, "applyCurrentValues")
				helpers.assert_eq(last_script(ctx).payload, { request = 3, values = { from = "chosen", ["tap.path"] = 2 } })
				helpers.assert_eq(ctx.reads[#ctx.reads], CHOSEN)
			end
			helpers.assert_eq(ctx.lines("report"), { "report /chosen/hammerspoon/tap_hold.toml",
				"report /chosen/hammerspoon/tap_hold.toml" })
		end)
	end)

	helpers.it("reads the captured destination for an empty field", function()
		with_config(function(_, ctx)
			for _, folder in ipairs({ "", 4 }) do
				load_config(ctx, folder)
				helpers.assert_eq(last_script(ctx).payload.values, { from = "captured", ["tap.path"] = 2 })
				helpers.assert_eq(ctx.reads[#ctx.reads], CONFIG)
			end
		end)
	end)

	helpers.it("needs a request number", function()
		with_config(function(_, ctx)
			ctx.post({ action = "loadExistingConfig", config_dir = "/chosen" })
			helpers.assert_eq(ctx.drain(),
				{ opened_log("loadExistingConfig"), "error loadExistingConfig: request number missing." })
		end)
	end)

	helpers.it("answers neutral values for an absent file, said once", function()
		with_config(function(_, ctx)
			load_config(ctx, "/empty", 1)
			load_config(ctx, "/empty", 2)
			helpers.assert_eq(last_script(ctx).name, "applyCurrentValues")
			helpers.assert_eq(last_script(ctx).payload, { request = 2, values = { ["tap.path"] = 2 } })
			helpers.assert_eq(ctx.lines("absent"), { ABSENT })
			helpers.assert_eq(ctx.lines("failed"), {})
		end)
	end)

	helpers.it("does not repeat an absence the file system already reported", function()
		with_config(function(_, ctx)
			ctx.read_with_status = function(_, report) report("absent"); return nil, "absent" end
			load_config(ctx, "/empty")
			helpers.assert_eq(ctx.lines("absent"), { ABSENT })
			helpers.assert_eq(#scripts(ctx), 1)
		end)
	end)

	helpers.it("sends nothing when the remap settings of an absent file cannot be read", function()
		with_config(function(_, ctx)
			ctx.report = function() return nil, "unsafe" end
			load_config(ctx, "/empty")
			helpers.assert_eq(#scripts(ctx), 0)
			helpers.assert_eq(ctx.lines("configuration import failed"), { failure("answers") })
		end)
	end)

	for _, category in ipairs({ "inspect", "open", "read", "close", "path_changed", "identity_changed",
		"validation", "decode", "answers", "other" }) do
		helpers.it("names once a read refused at " .. category, function()
			with_config(function(_, ctx)
				ctx.read_with_status = function(_, report) report(category); return nil, "failed" end
				load_config(ctx, "/chosen")
				load_config(ctx, "/chosen")
				helpers.assert_eq(ctx.lines("configuration import failed"),
					{ failure(category == "other" and "dependency" or category) })
				helpers.assert_eq(#scripts(ctx), 0)
			end)
		end)
	end
end

helpers.describe("onboarding script delivery", function()
	onboarding_script_delivery_cases_1()
	onboarding_script_delivery_cases_2()
	onboarding_script_delivery_cases_3()
end)

helpers.describe("onboarding page choices", function()
	onboarding_page_choices_cases_1()
	onboarding_page_choices_cases_2()
end)

helpers.describe("onboarding existing configuration", function()
	onboarding_existing_configuration_cases_1()
end)
