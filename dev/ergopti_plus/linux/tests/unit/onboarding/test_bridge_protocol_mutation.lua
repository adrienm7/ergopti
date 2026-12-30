--- tests/unit/onboarding/test_bridge_protocol_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Bridge Protocol Tests
--- DESCRIPTION:
--- Pins the routing of every wizard action, the pushes and titles sent to the
--- page and each refusal with its exact log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding_bridge_mutation_fixture")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")
local Reader = require("core.fs.engine.regular_file_reader")
local Picker = require("settings.ui.dir_picker")
local with_modules, with_field, script = Fixture.with_modules, Fixture.with_field, Fixture.script
local with_locales, FR, FR_STRINGS = Fixture.with_locales, Fixture.FR, Fixture.FR_STRINGS

local function routing_cases()
	helpers.it("declares exactly its bridge name and actions", function()
		local bridge = Fixture.bridge()
		helpers.assert_eq(bridge.bridge_name, "hsOnboarding")
		helpers.assert_eq(bridge.ACTIONS, { ready = true, previewLocale = true, setReadingPreference = true,
			localeSelected = true, pickConfigDir = true, resolveMetricsPath = true, loadExistingConfig = true,
			finish = true, registerGesturesAuto = true, registerGesturesManual = true })
	end)

	helpers.it("decodes a text message, and drops anything that is no action table", function()
		local bridge, log = Fixture.bridge()
		local state = Fixture.state()
		helpers.assert_eq(bridge.on_message('{"action":"registerGesturesAuto"}', state), { supported = false })
		helpers.assert_eq(bridge.on_message({ action = "registerGesturesManual" }, state), { supported = false })
		helpers.assert_nil(bridge.on_message("{broken", state))
		helpers.assert_nil(bridge.on_message("7", state))
		helpers.assert_nil(bridge.on_message(7, state))
		helpers.assert_eq(log, {})
		helpers.assert_nil(bridge.on_message({ action = "dance" }, state))
		helpers.assert_eq(log, { "debug|Unknown onboarding action: dance" })
	end)

	helpers.it("accepts a missing or malformed state", function()
		local bridge = Fixture.bridge()
		for _, state in ipairs({ false, 7, "x" }) do
			helpers.assert_eq(bridge.on_message({ action = "registerGesturesAuto" }, state), { supported = false })
		end
		helpers.assert_eq(bridge.on_message({ action = "registerGesturesAuto" }, nil), { supported = false })
		helpers.assert_eq(bridge.on_message({ action = "registerGesturesAuto" }, {}, 5), { supported = false })
	end)

	helpers.it("pushes the exact metrics script and answers the path", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local result = bridge.on_message({ action = "resolveMetricsPath", request = 4 }, state)
		helpers.assert_eq(result, { pushed = true, path = "/virtual/data/metrics.sqlite" })
		helpers.assert_eq(seen.pushes, { { app = "onboarding",
			code = script("setMetricsPath", { request = 4, path = "/virtual/data/metrics.sqlite" }) } })
	end)

	helpers.it("refuses a metrics request without its number or its path owner", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		helpers.assert_eq(bridge.on_message({ action = "resolveMetricsPath", request = "4" }, state), { pushed = false })
		state.config_paths = nil
		with_modules({ ["settings.engine.paths"] = true }, function()
			helpers.assert_eq(bridge.on_message({ action = "resolveMetricsPath", request = 4 }, state), { pushed = false })
		end)
		local line = "error|resolveMetricsPath refused — request number or path authority missing."
		helpers.assert_eq(log, { line, line })
		helpers.assert_eq(seen.pushes, {})
	end)
end

helpers.describe("onboarding bridge routing", routing_cases)

local function push_cases()
	helpers.it("reports pushed only for a literal true from an available evaluator", function()
		local bridge = Fixture.bridge()
		local state = Fixture.state()
		local function ask() return bridge.on_message({ action = "resolveMetricsPath", request = 1 }, state).pushed end
		state.webview_manager.eval_js = function() return "yes" end
		helpers.assert_eq(ask(), false)
		state.webview_manager.eval_js = function() return false end
		helpers.assert_eq(ask(), false)
		state.webview_manager.eval_js = function() error("view gone") end
		helpers.assert_eq(ask(), false)
		state.webview_manager.eval_js = nil
		helpers.assert_eq(ask(), false)
		state.webview_manager = nil
		with_modules({ ["core.ui.ui.webview_manager"] = true }, function() helpers.assert_eq(ask(), false) end)
		local sent = 0
		with_modules({ ["core.ui.ui.webview_manager"] = { eval_js = function() sent = sent + 1; return true end } },
			function() helpers.assert_eq(ask(), true) end)
		helpers.assert_eq(sent, 1, "the loaded webview manager serves a state without one")
	end)

	helpers.it("logs a payload it cannot encode and sends nothing", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		for _, encode in ipairs({ function() return nil end, function() error("cycle") end }) do
			with_field(Json, "encode", encode, function()
				helpers.assert_eq(bridge.on_message({ action = "resolveMetricsPath", request = 1 }, state).pushed, false)
			end)
		end
		local line = "error|Could not encode the setMetricsPath onboarding payload."
		helpers.assert_eq(log, { line, line })
		helpers.assert_eq(seen.pushes, {})
	end)

	helpers.it("previews a shipped locale with its exact strings and window title", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local titles = {}
		state.webview_manager.set_title = function(app, label) titles[#titles + 1] = { app, label }; return true end
		with_locales({ fr = FR }, function()
			helpers.assert_eq(bridge.on_message({ action = "previewLocale", locale = "fr" }, state),
				{ pushed = true, titled = true })
		end)
		helpers.assert_eq(seen.pushes, { { app = "onboarding",
			code = script("applyStrings", { locale = "fr", strings = FR_STRINGS }) } })
		helpers.assert_eq(titles, { { "onboarding", "Réglages" } })
	end)
end

helpers.describe("onboarding bridge pushes", push_cases)

local function title_cases()
	helpers.it("retitles only with a text label and a literal acknowledgement", function()
		local bridge = Fixture.bridge()
		local state = Fixture.state()
		local titled_calls = 0
		local function preview(text)
			local result
			with_locales({ fr = text }, function()
				result = bridge.on_message({ action = "previewLocale", locale = "fr" }, state)
			end)
			return result.titled
		end
		local function set(answer) return function() titled_calls = titled_calls + 1; return answer() end end
		state.webview_manager.set_title = set(function() return true end)
		helpers.assert_eq(preview('{"other":"x"}'), false)
		helpers.assert_eq(preview('{"onboarding.window_title":5}'), false)
		helpers.assert_eq(titled_calls, 0)
		state.webview_manager.set_title = set(function() return "yes" end)
		helpers.assert_eq(preview(FR), false)
		state.webview_manager.set_title = set(function() error("closed") end)
		helpers.assert_eq(preview(FR), false)
		state.webview_manager.set_title = nil
		helpers.assert_eq(preview(FR), false)
		helpers.assert_eq(titled_calls, 2)
		-- A state with an evaluator-less, absent manager still answers.
		state.webview_manager = nil
		with_modules({ ["core.ui.ui.webview_manager"] = true }, function()
			helpers.assert_eq(preview(FR), false)
		end)
	end)
end

helpers.describe("onboarding bridge window title", title_cases)

local function locale_cases()
	helpers.it("refuses to preview or select a locale that is not offered or not readable", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local reads = 0
		local function both(locale)
			return bridge.on_message({ action = "previewLocale", locale = locale }, state),
				bridge.on_message({ action = "localeSelected", locale = locale }, state)
		end
		local function refused(locale)
			local preview, selected = both(locale)
			helpers.assert_eq(preview, { pushed = false })
			helpers.assert_eq(selected, { accepted = false })
		end
		with_field(Reader, "read_source", function() reads = reads + 1 end, function()
			refused("de")
			refused(7)
			state.i18n.list_locales = function() return { 7 } end
			refused(7)
			state.i18n.list_locales = nil
			refused("fr")
			state.i18n = nil
			with_modules({ ["core.i18n.engine.i18n"] = true }, function() refused("fr") end)
		end)
		helpers.assert_eq(reads, 0, "an unoffered code names no file")
		state = Fixture.state()
		with_locales({}, function() refused("fr") end)
		with_locales({ fr = "not json" }, function() refused("fr") end)
		with_field(Paths, "shared", function() return nil end, function() refused("fr") end)
		helpers.assert_eq(seen.pushes, {})
	end)

	helpers.it("speaks the chosen language in host messages until a fresh page", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		with_locales({ fr = '{"a":"choisi","n":5}', en = "{}" }, function()
			helpers.assert_eq(bridge.on_message({ action = "localeSelected", locale = "fr" }, state), { accepted = true })
			bridge.on_message({ action = "finish" }, state)
			helpers.assert_eq(seen.translate("a"), "choisi")
			helpers.assert_eq(seen.translate("n"), "running:n", "a value that is no text falls back")
			helpers.assert_eq(seen.translate("missing"), "running:missing")
			bridge.on_message({ action = "ready" }, state)
			bridge.on_message({ action = "finish" }, state)
			helpers.assert_eq(seen.translate("a"), "running:a")
		end)
	end)
end

helpers.describe("onboarding bridge locale choice", locale_cases)

local function choice_cases()
	helpers.it("saves a reading choice, refreshes what shows it and logs each refusal", function()
		local bridge, log = Fixture.bridge()
		local state = Fixture.state()
		local calls, answer = {}, true
		local font = { set = function(value) calls[#calls + 1] = "set " .. tostring(value); return answer end }
		state.webview_manager.push_reading_preferences = function() calls[#calls + 1] = "push" end
		state.on_config_changed = function() calls[#calls + 1] = "menu" end
		local function choose(name, value)
			return bridge.on_message({ action = "setReadingPreference", name = name, value = value }, state)
		end
		with_modules({ ["core.ui.engine.webview.reading_font"] = font }, function()
			helpers.assert_eq(choose("font", "dyslexic"), { accepted = true })
			helpers.assert_eq(calls, { "set dyslexic", "push", "menu" })
			helpers.assert_eq(log, {})
			answer = false
			helpers.assert_eq(choose("font", "comic"), { accepted = false })
			helpers.assert_eq(choose("colors", "x"), { accepted = false })
			helpers.assert_eq(log, {
				"error|Reading choice comic could not be saved; it is unchanged.",
				"error|setReadingPreference refused — 'colors' is not a reading choice.",
			})
			helpers.assert_eq(#calls, 4)
			answer = true
			state.webview_manager.push_reading_preferences = nil
			state.on_config_changed = nil
			helpers.assert_eq(choose("font", "a"), { accepted = true })
			state.webview_manager = nil
			with_modules({ ["core.ui.ui.webview_manager"] = true }, function()
				helpers.assert_eq(choose("font", "b"), { accepted = true })
			end)
		end)
	end)

	helpers.it("hands the picker its owners and publishes only a live choice", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		state.shell = {}
		local asked, choice = nil, "/virtual/picked"
		with_field(Picker, "pick", function(shell, paths, translator, current)
			asked = { shell = shell, paths = paths, label = translator.get("k"), current = current }
			return choice
		end, function()
			local result = bridge.on_message({ action = "pickConfigDir", current = "/virtual/now" }, state)
			helpers.assert_eq(result, { picked = true, path = "/virtual/picked" })
			helpers.assert_true(rawequal(asked.shell, state.shell) and rawequal(asked.paths, state.config_paths))
			helpers.assert_eq({ asked.label, asked.current }, { "running:k", "/virtual/now" })
			helpers.assert_eq(seen.pushes, { { app = "onboarding", code = script("setConfigDir", "/virtual/picked") } })
			choice = nil
			helpers.assert_eq(bridge.on_message({ action = "pickConfigDir" }, state), { picked = false })
			choice = "/virtual/picked"
			with_modules({ ["core.process.adapters.shell_runner"] = true, ["settings.engine.paths"] = true }, function()
				asked = nil
				state.shell = nil
				helpers.assert_eq(bridge.on_message({ action = "pickConfigDir" }, state), { picked = false })
				state.shell, state.config_paths = {}, nil
				helpers.assert_eq(bridge.on_message({ action = "pickConfigDir" }, state), { picked = false })
				helpers.assert_nil(asked)
			end)
		end)
		helpers.assert_eq(#seen.pushes, 1)
	end)
end

helpers.describe("onboarding bridge reading and folder choices", choice_cases)

local function reload_cases()
	helpers.it("reloads a chosen folder's values, tap-hold keys taking their place", function()
		local bridge = Fixture.bridge()
		local state, seen = Fixture.state()
		local asked, opened = {}, {}
		state.tap_hold_writer = { FILE_NAME = "tap_hold.toml" }
		state.tap_hold_loader = { key_report = function(defaults, path, config)
			asked = { defaults, path, config }
			return { keys = { caps_lock = "recommended" } }
		end }
		local genuine = Reader.open_source
		with_field(Reader, "open_source", function(path, ...)
			if path ~= "/virtual/chosen/config.toml" then return genuine(path, ...) end
			opened[#opened + 1] = "open"
			return { read = function(_, mode) opened[#opened + 1] = "read " .. mode; return "[gestures]\nenabled = false\n" end,
				close = function() opened[#opened + 1] = "close"; return true end }
		end, function()
			local result = bridge.on_message(
				{ action = "loadExistingConfig", request = 9, config_dir = "/virtual/chosen/" }, state)
			local values = { ["gestures.enabled"] = false, ["tap_holds.keys.caps_lock"] = true }
			helpers.assert_eq(result, { loaded = true, values = values })
			helpers.assert_eq(seen.pushes, { { app = "onboarding",
				code = script("applyCurrentValues", { request = 9, values = values }) } })
		end)
		helpers.assert_eq(opened, { "open", "read *a", "close" })
		helpers.assert_eq(asked, { Paths.shared("tap_hold/data/defaults.toml"),
			"/virtual/chosen/tap_hold.toml", "/virtual/chosen/config.toml" })
	end)

	helpers.it("refuses a reload without a usable folder or request number", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		local function load(message)
			message.action = "loadExistingConfig"
			return bridge.on_message(message, state)
		end
		helpers.assert_eq(load({ config_dir = "relative", request = 1 }), { loaded = false })
		helpers.assert_eq(load({ config_dir = "/virtual/x" }), { loaded = false })
		state.config_paths = nil
		with_modules({ ["settings.engine.paths"] = true }, function()
			helpers.assert_eq(load({ config_dir = "/virtual/x", request = 1 }), { loaded = false })
		end)
		local line = "error|loadExistingConfig refused — folder or request number invalid."
		helpers.assert_eq(log, { line, line, line })
		helpers.assert_eq(seen.pushes, {})
	end)
end

helpers.describe("onboarding bridge folder reload", reload_cases)

local function reload_refusal_cases()
	helpers.it("sends no values when a source cannot be read, naming the cause", function()
		local bridge, log = Fixture.bridge()
		local state, seen = Fixture.state()
		local report = function() return { keys = {} } end
		state.tap_hold_writer = { FILE_NAME = "tap_hold.toml" }
		state.tap_hold_loader = { key_report = function(...) return report(...) end }
		state.config_paths.config = function(relative) return "/virtual/c/" .. relative end
		local genuine = Reader.open_source
		local handle, failure, code
		with_field(Reader, "open_source", function(path, ...)
			if path ~= "/virtual/c/config.toml" then return genuine(path, ...) end
			return handle, failure, code
		end, function()
			local function refused(expected)
				for index = #log, 1, -1 do log[index] = nil end
				helpers.assert_eq(bridge.on_message(
					{ action = "loadExistingConfig", request = 1, config_dir = "/virtual/c" }, state), { loaded = false })
				helpers.assert_eq(log, expected)
				helpers.assert_eq(bridge.on_message({ action = "ready" }, state), { pushed = false })
			end
			local function source(read, close)
				handle = { read = read or function() return "" end, close = close or function() return true end }
			end
			local unread = { "error|The configuration in force could not be read and closed." }
			source(function() error("io") end); refused(unread)
			source(function() return nil end); refused(unread)
			source(nil, function() error("io") end); refused(unread)
			source(nil, function() return nil end); refused(unread)
			source(function() return "[broken\n" end)
			refused({ "error|The configuration in force could not be decoded." })
			source()
			with_field(require("core.text.engine.toml_codec"), "decode", function() return "text" end, function()
				refused({ "error|The configuration in force could not be decoded." })
			end)
			handle, failure, code = nil, "permission denied", "EACCES"
			refused({ "error|The configuration in force could not be read: permission denied." })
			code = Reader.ENOENT
			report = function() return nil, "bad keys" end
			refused({ "error|The tap-hold keys in force could not be read: bad keys." })
			report = function() error("loader crashed", 0) end
			refused({ "error|The tap-hold keys in force could not be read: loader crashed." })
			local unavailable = { "error|The tap-hold keys in force cannot be read: the tap-hold owner is unavailable." }
			with_modules({ ["tap_hold.engine.writer"] = true, ["tap_hold.engine.loader"] = true }, function()
				local writer, loader = state.tap_hold_writer, state.tap_hold_loader
				state.tap_hold_writer = nil; refused(unavailable)
				state.tap_hold_writer, state.tap_hold_loader = writer, nil; refused(unavailable)
				state.tap_hold_loader = loader
			end)
			state.tap_hold_writer = {}
			helpers.assert_eq(bridge.on_message(
				{ action = "loadExistingConfig", request = 1, config_dir = "/virtual/c" }, state), { loaded = false })
		end)
		helpers.assert_eq(seen.pushes, {})
	end)
end

helpers.describe("onboarding bridge reload refusals", reload_refusal_cases)
