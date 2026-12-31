--- tests/unit/ai/engine/settings/test_trigger_settings.lua

--- ==============================================================================
--- MODULE: Linux LLM Trigger and Privacy Controls
--- DESCRIPTION:
--- Proves that the five supported trigger settings are durable and that
--- the prediction engine consumes them instead of advertising inert controls.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = helpers.load_module("tests.fakes")
local PreferencesFixture = require("tests.support.ai.preferences_fixture")

local held = {}

local function replace(name, value)
	if held[name] == nil then held[name] = package.loaded[name] or false end
	package.loaded[name] = value
end

local function restore()
	for name, value in pairs(held) do package.loaded[name] = value ~= false and value or nil end
	held = {}
end

local function load_settings(initial, writes_fail)
	local storage = PreferencesFixture.new({ initial = initial, writes_fail = writes_fail })
	replace("ai.engine.preferences", storage)
	package.loaded["ai.engine.settings.trigger_settings"] = nil
	local settings = require("ai.engine.settings.trigger_settings")
	settings._reset()
	return settings, storage
end

helpers.describe("LLM trigger settings: durable manifest-backed values", function()
	helpers.it("matches Unicode exclusions without migrating legacy bytes (unicode-app-identity)", function()
		local invalid = string.char(0x80)
		local settings, storage = load_settings({ ["llm.trigger.disabled_apps"] = { "Éditeur", "É" .. invalid } })
		helpers.assert_true(settings.is_app_disabled("éditeur"))
		helpers.assert_true(settings.is_app_disabled("É" .. invalid))
		helpers.assert_eq(settings.is_app_disabled("é" .. invalid), false, "invalid UTF-8 has no Unicode fallback")
		helpers.assert_eq(storage.get("llm.trigger.disabled_apps"), { "Éditeur", "É" .. invalid })
		restore()
	end)
	helpers.it("refreshes the bounded exclusion index on publication and restore (unicode-app-cache)", function()
		local settings, storage = load_settings()
		assert(settings.set_disabled_apps({ "Éditeur" }))
		helpers.assert_true(settings.is_app_disabled("éditeur"))
		local snapshot = settings.configuration_snapshot()
		local detached = settings.disabled_apps(); detached[1] = "Autre"
		helpers.assert_true(settings.is_app_disabled("éditeur"), "detached rows cannot alter the index")
		settings._reset() -- A configuration transaction replaces the values table.
		assert(settings.set_disabled_apps({ "Autre" }))
		helpers.assert_eq(settings.is_app_disabled("éditeur"), false)
		helpers.assert_true(settings.is_app_disabled("autre"))
		assert(settings.restore_configuration(snapshot))
		helpers.assert_true(settings.is_app_disabled("éditeur"))
		helpers.assert_eq(settings.is_app_disabled("autre"), false)
		storage.set = function() return false end
		helpers.assert_eq(settings.set_disabled_apps({ "Autre" }), false)
		helpers.assert_true(settings.is_app_disabled("éditeur"), "refused persistence retains the published index")
		restore()
	end)
	helpers.it("uses the Linux manifest defaults without storing them", function()
		local settings, storage = load_settings()
		local manifest = require("menu.engine.manifest_reader")
		for _, name in ipairs({
			"debounce_ms", "instant_on_word_end", "after_hotstring",
			"secure_filter_enabled", "url_bar_filter_enabled",
		}) do
			helpers.assert_eq(settings.get(name), manifest.default_for("llm.trigger." .. name))
			helpers.assert_true(not storage.has("llm.trigger." .. name))
		end
		restore()
	end)

	helpers.it("persists a change before publishing it and clears a restored default", function()
		local settings, storage = load_settings()
		helpers.assert_true(settings.set("debounce_ms", 750))
		helpers.assert_eq(storage.get("llm.trigger.debounce_ms"), 750)
		helpers.assert_eq(settings.get("debounce_ms"), 750)
		helpers.assert_true(settings.set("debounce_ms", 500))
		helpers.assert_true(not storage.has("llm.trigger.debounce_ms"))
		restore()
	end)

	helpers.it("keeps the durable value live when persistence fails", function()
		local settings = load_settings({ ["llm.trigger.secure_filter_enabled"] = false }, true)
		helpers.assert_eq(settings.get("secure_filter_enabled"), false)
		helpers.assert_eq(settings.set("secure_filter_enabled", true), false)
		helpers.assert_eq(settings.get("secure_filter_enabled"), false)
		restore()
	end)

	helpers.it("rejects debounce values outside the shared UI range", function()
		local settings, storage = load_settings()
		for _, value in ipairs({ -2, 0, 49, 10001, 50.5, "500" }) do
			helpers.assert_eq(settings.set("debounce_ms", value), false)
		end
		helpers.assert_eq(#storage.keys(), 0)
		restore()
	end)

	helpers.it("keeps one minimum request interval for every backend, in its own range (request-floor-setting)", function()
		local settings, storage = load_settings()
		local manifest = require("menu.engine.manifest_reader")
		helpers.assert_eq(settings.get("min_request_interval_ms"), manifest.default_for("llm.trigger.min_request_interval_ms"))
		helpers.assert_eq(settings.get("min_request_interval_ms"), 300, "the shipped interval is 300 ms")
		helpers.assert_eq(settings.bounds("min_request_interval_ms"), { min = 0, max = 10000 })
		helpers.assert_true(settings.set("min_request_interval_ms", 0), "0 turns the floor off")
		helpers.assert_eq(storage.get("llm.trigger.min_request_interval_ms"), 0)
		helpers.assert_true(settings.set("min_request_interval_ms", 1500))
		helpers.assert_eq(settings.get("min_request_interval_ms"), 1500)
		for _, value in ipairs({ -1, 10001, 0.5, "500" }) do
			helpers.assert_eq(settings.set("min_request_interval_ms", value), false)
		end
		helpers.assert_eq(settings.get("min_request_interval_ms"), 1500)
		helpers.assert_true(not settings.is_never("min_request_interval_ms", -1), "only the debounce has a never")
		restore()
	end)

	helpers.it("stores the shared \"never\" debounce as -1 and reads it back (llm-debounce-never)", function()
		local Debounce = require("ai.engine.request_plan.debounce")
		local settings, storage = load_settings()
		helpers.assert_true(settings.set("debounce_ms", Debounce.NEVER_MS))
		helpers.assert_eq(storage.get("llm.trigger.debounce_ms"), -1)
		helpers.assert_true(settings.is_never("debounce_ms", settings.get("debounce_ms")))
		helpers.assert_true(not settings.is_never("debounce_ms", 500))
		-- A file written by macOS (same representation) is current, not outdated.
		local reloaded = load_settings({ ["llm.trigger.debounce_ms"] = -1 })
		helpers.assert_eq(reloaded.get("debounce_ms"), -1)
		restore()
	end)
end)

--- Runs the real URL privacy detector and lifecycle adapter through their native ports.
--- @param options table Native app identity or deliberately malformed adapter output.
--- @param body function Receives observed request/probe counts and the real lifecycle.
local function with_url_request(options, body)
	local observed = { chats = 0, probes = 0, windows = 0 }
	local scheduler = Fakes.timer_scheduler()
	replace("ai.engine.preferences", options.preferences or PreferencesFixture.new({ initial = {
		["llm.models.selected"] = "ollama", ["llm.trigger.secure_filter_enabled"] = false,
		["llm.trigger.url_bar_filter_enabled"] = true,
	} }))
	replace("ai.engine.settings.trigger_settings", nil)
	replace("platform.focus.atspi_focus", nil)
	local atspi = require("platform.focus.atspi_focus")
	atspi._set_command_runner_for_test(function()
		observed.probes = observed.probes + 1
		if options.probe_throw then error("controlled accessibility failure") end
		if options.probe_unknown then return false, "" end
		return true, "FOCUS:" .. require("core.text.engine.json").encode({ role = 61,
			name = options.url and "Address and search bar" or "Document text",
			attributes = {}, active_scope = true, native_bus_name = ":1.42",
			native_object_path = "/org/a11y/atspi/accessible/7" })
	end)
	replace("platform.focus.secure_field_detector", options.detector)
	replace("platform.focus.window_info", { focused_snapshot = function()
		observed.windows = observed.windows + 1
		if options.window_throw then error("controlled native window failure") end
		return { appId = options.app, windowTitle = "Owned document", bundleId = "", executablePath = "" }, "x11:123:42"
	end })
	replace("core.process.adapters.lifecycle", nil)
	local lifecycle = require("core.process.adapters.lifecycle")
	if options.replace_lifecycle then
		replace("core.process.adapters.lifecycle", { getForegroundApp = function()
			if options.lifecycle_throw then error("controlled lifecycle failure") end
			return options.foreground
		end })
	end
	replace("ai.engine.api.api_ollama", { chat = function() observed.chats = observed.chats + 1; return true end,
		cancel = function() return true end })
	replace("ai.engine.settings.profiles", { init = function() end, is_enabled = function() return true end,
		get_current_model = function() return "test-model" end,
		get_base_url = function() return "http://127.0.0.1:11434" end })
	replace("ai.engine.prediction.engine", nil)
	local engine = require("ai.engine.prediction.engine")
	engine.init({ focus_id = function() return "owned-native-text-field" end,
		scheduler = scheduler,
		privacy_guard = options.privacy_guard, privacy_context = options.privacy_context })
	if options.before then options.before(engine) end
	local okay, problem = xpcall(function()
		if options.automatic then
			engine.on_char("/", "Bonjour à tous //", options.output_context)
			scheduler.test.advance(2)
		else
			engine.predict("Bonjour à tous", options.output_context, { num_predictions = 1,
				profile = { id = "raw", system_single = "{context}" } })
		end
		body(observed, lifecycle)
	end, debug.traceback)
	engine.dismiss()
	atspi._set_command_runner_for_test(nil)
	restore()
	if not okay then error(problem, 0) end
end

helpers.describe("prediction engine: invalid exclusions retain privacy", function()
	local vectors = {
		{ name = "mixed-case entries", config = '[llm.trigger]\ndisabled_apps = ["firefox", "Firefox"]\n', app = "firefox", expected = 0 },
		{ name = "unlisted app with invalid list", config = '[llm.trigger]\ndisabled_apps = ["firefox", "Firefox"]\n', app = "editor", expected = 0 },
		{ name = "wrong leaf type", config = '[llm.trigger]\ndisabled_apps = "firefox"\n', app = "firefox", expected = 0 },
		{ name = "wrong parent type", config = '[llm]\ntrigger = "firefox"\n', app = "firefox", expected = 0 },
		{ name = "valid matching list", config = '[llm.trigger]\ndisabled_apps = ["firefox"]\n', app = "firefox", expected = 0 },
		-- An admitted prediction asks Ollama for its three default candidates at once.
		{ name = "valid unlisted app", config = '[llm.trigger]\ndisabled_apps = ["firefox"]\nsecure_filter_enabled = false\nurl_bar_filter_enabled = false\n', app = "editor", expected = 3 },
	}
	for _, vector in ipairs(vectors) do
		helpers.it("classifies " .. vector.name .. " before chat", function()
			local path = os.tmpname()
			local file = assert(io.open(path, "wb"))
			assert(file:write(vector.config))
			assert(file:close())
			local original_paths = require("settings.engine.paths")
			replace("settings.engine.paths", setmetatable({ config = function(name)
				if name == "config.toml" then return path end
				return original_paths.config(name)
			end }, { __index = original_paths }))
			replace("ai.engine.preferences", nil)
			local storage = require("ai.engine.preferences")
			local ok, err = xpcall(function()
				with_url_request({ preferences = storage, automatic = true, app = vector.app,
					output_context = { app_id = vector.app }, privacy_guard = function() return false end,
					detector = { isSecureField = function() return false end, isUrlBar = function() return false end },
					privacy_context = function() return { app_id = vector.app, title = "Document", native_identity = "window-1" } end }, function(observed)
					helpers.assert_eq(observed.chats, vector.expected, "chat admission must follow the stored exclusion")
				end)
			end, debug.traceback)
			os.remove(path)
			restore()
			if not ok then error(err, 0) end
		end)
	end
	helpers.it("suppresses predictions when exclusion storage cannot be read", function()
		local settings, storage = load_settings()
		storage.get_with_status = function() error("controlled read failure") end
		helpers.assert_true(settings.is_app_disabled("editor", true))
		helpers.assert_true(settings.is_app_disabled(nil, true))
		restore()
	end)
	helpers.it("retains refusal through snapshots and clears it only after a valid save", function()
		local settings = load_settings({ ["llm.trigger.disabled_apps"] = { "firefox", "Firefox" } })
		helpers.assert_true(settings.is_app_disabled("editor", true))
		local refused = settings.configuration_snapshot()
		helpers.assert_eq(settings.set_disabled_apps({ "firefox", "" }), false)
		helpers.assert_true(settings.is_app_disabled("editor", true))
		settings._reset() -- A detached configuration replaces the cache before publication.
		helpers.assert_true(settings.set_disabled_apps({ "firefox" }))
		helpers.assert_eq(settings.is_app_disabled("editor", true), false)
		helpers.assert_true(settings.restore_configuration(refused))
		helpers.assert_true(settings.is_app_disabled("editor", true))
		restore()
	end)
end)

helpers.describe("prediction engine: trigger settings affect requests", function()
	helpers.it("waits for the configured debounce and cancels a pending owner", function()
		local scheduler = Fakes.timer_scheduler()
		local chat_calls = 0
		replace("ai.engine.settings.trigger_settings", {
			get = function(name)
				if name == "debounce_ms" then return 500 end
				if name == "min_request_interval_ms" then return 300 end
				if name == "secure_filter_enabled" then return false end
				if name == "url_bar_filter_enabled" then return false end
			end,
			set = function() return true end,
			-- No application is excluded from the trigger here (llm.trigger.disabled_apps).
			is_app_disabled = function() return false end,
		})
		replace("ai.engine.api.api_ollama", {
			chat = function() chat_calls = chat_calls + 1 end,
			cancel = function() return true end,
		})
		replace("ai.engine.settings.profiles", {
			init = function() end,
			is_enabled = function() return true end,
			get_current_model = function() return "test-model" end,
			get_base_url = function() return "http://127.0.0.1:11434" end,
		})
		package.loaded["ai.engine.prediction.engine"] = nil
		local engine = require("ai.engine.prediction.engine")
		engine.init({ focus_id = function() return "owned-prediction-window" end, scheduler = scheduler, clock_ms = function() return scheduler.now * 1000 end })
		engine.on_char("/", "hello //", { app_id = "editor" })
		helpers.assert_eq(chat_calls, 0, "a debounce control that fires synchronously is inert")
		helpers.assert_eq(scheduler.test.advance(0.499), 0)
		helpers.assert_eq(chat_calls, 0)
		helpers.assert_eq(scheduler.test.advance(0.001), 1)
		-- One prediction: Ollama's three default candidates, sent at once.
		helpers.assert_eq(chat_calls, 3)

		engine.on_char("/", "again //", { app_id = "editor" })
		-- The next completed word is ordinary typing: an automatic request is
		-- armed at a word boundary only.
		engine.on_char("x", "again //x", { app_id = "editor" })
		engine.on_char(" ", "again //x ", { app_id = "editor" })
		scheduler.test.advance(1)
		helpers.assert_eq(chat_calls, 6,
			"continued typing must replace the stale explicit trigger with one inactivity request")

		engine.on_char("/", "final //", { app_id = "editor" })
		engine.cancel()
		scheduler.test.advance(1)
		helpers.assert_eq(chat_calls, 6, "cancel must settle the pending debounce owner")
		restore()
	end)

	helpers.it("never debounce: typing sends nothing, an explicit trigger still does (llm-debounce-never)", function()
		local scheduler = Fakes.timer_scheduler()
		local chat_calls = 0
		replace("ai.engine.settings.trigger_settings", {
			get = function(name)
				if name == "debounce_ms" then return -1 end
				if name == "min_request_interval_ms" then return 300 end
				if name == "secure_filter_enabled" then return false end
				if name == "url_bar_filter_enabled" then return false end
			end,
			set = function() return true end,
			is_app_disabled = function() return false end,
		})
		replace("ai.engine.api.api_ollama", {
			chat = function() chat_calls = chat_calls + 1 end,
			cancel = function() return true end,
		})
		replace("ai.engine.settings.profiles", {
			init = function() end,
			is_enabled = function() return true end,
			get_current_model = function() return "test-model" end,
			get_base_url = function() return "http://127.0.0.1:11434" end,
		})
		package.loaded["ai.engine.prediction.engine"] = nil
		local engine = require("ai.engine.prediction.engine")
		engine.init({ focus_id = function() return "owned-prediction-window" end, scheduler = scheduler, clock_ms = function() return scheduler.now * 1000 end })
		-- A completed word, so only the "never" setting can keep it from asking.
		engine.on_char(" ", "hello x ", { app_id = "editor" })
		scheduler.test.advance(60)
		helpers.assert_eq(chat_calls, 0, "never turns the automatic trigger off")
		engine.on_char("/", "hello //", { app_id = "editor" })
		scheduler.test.advance(1)
		helpers.assert_eq(chat_calls, 3, "the typed trigger is an explicit request (its three candidates at once)")
		restore()
	end)

	helpers.it("allows ordinary editors with the URL filter and the real lifecycle table (llm-url-app-contract)", function()
		with_url_request({ app = "code" }, function(observed, lifecycle)
			helpers.assert_eq(lifecycle.getForegroundApp(), { appId = "code", windowTitle = "Owned document" })
			helpers.assert_eq(observed.chats, 1, "the enabled URL filter must still send an ordinary editor prediction")
			helpers.assert_eq(observed.probes, 0, "an ordinary editor is not a browser address control")
		end)
	end)
	helpers.it("allows a browser document through the real URL detector (llm-url-app-contract)", function()
		with_url_request({ app = "firefox" }, function(observed)
			helpers.assert_eq(observed.chats, 1)
			helpers.assert_eq(observed.probes, 1, "browser privacy must use the real accessibility detector")
		end)
	end)
	for _, case in ipairs({
		{ name = "a browser address control", app = "firefox", url = true },
		{ name = "an inaccessible browser field", app = "firefox", probe_unknown = true },
		{ name = "a throwing accessibility helper", app = "firefox", probe_throw = true },
		{ name = "an unknown native application", app = "" },
		{ name = "a numeric native application", app = 42 },
		{ name = "a blank native application", app = " \t" },
		{ name = "a NUL-bearing native application", app = "code\0unexpected" },
		{ name = "a failed native window query", window_throw = true },
		{ name = "a failed lifecycle query", replace_lifecycle = true, lifecycle_throw = true },
		{ name = "a legacy scalar lifecycle answer", replace_lifecycle = true, foreground = "code" },
		{ name = "an absent lifecycle answer", replace_lifecycle = true },
		{ name = "a malformed lifecycle table", replace_lifecycle = true, foreground = {} },
	}) do
		helpers.it("refuses " .. case.name .. " with the URL filter (llm-url-app-contract)", function()
			with_url_request(case, function(observed)
				helpers.assert_eq(observed.chats, 0, "unknown or protected application context must never reach the backend")
			end)
		end)
	end

end)

helpers.describe("LLM trigger settings: tray reachability", function()
	helpers.it("renders the declared trigger submenu and changes a privacy filter", function()
		local settings, storage = load_settings({["llm.enabled"] = true, ["llm.models.selected"] = "ollama"})
		local i18n = require("core.i18n.engine.i18n")
		local menu_builder = helpers.load_module("menu.ui.builder.builder")
		local menu = menu_builder.build({
			is_paused = function() return false end,
			llm = {
				is_enabled = function() return true end,
				toggle = function() return true end,
				get_backend = function() return "ollama" end,
				streaming_revision = function() return 0 end,
				get_models = function() return {} end,
				get_current_model = function() return nil end,
			},
		})

		local wanted_parent = i18n.get("menu.llm.trigger_menu_title")
		local wanted_filter = i18n.get("menu.llm.disable_password_fields")
		local parent, filter = nil, nil
		local function walk(rows)
			for _, row in ipairs(rows or {}) do
				if row.title == wanted_parent and type(row.menu) == "table" then parent = row end
				if row.title == wanted_filter then filter = row end
				if type(row.menu) == "table" then walk(row.menu) end
			end
		end
		walk(menu)
		helpers.assert_not_nil(parent,
			"a supported setting without a reachable Linux control is not feature parity")
		helpers.assert_not_nil(filter)
		helpers.assert_eq(type(filter.fn), "function")
		filter.fn()
		helpers.assert_eq(storage.get("llm.trigger.secure_filter_enabled"), false)
		helpers.assert_eq(settings.get("secure_filter_enabled"), false)
		restore()
	end)

	helpers.it("offers the minimum request interval next to the idle time and saves a preset (request-floor-setting)", function()
		local settings, storage = load_settings({["llm.enabled"] = true, ["llm.models.selected"] = "ollama"})
		local i18n = require("core.i18n.engine.i18n")
		local menu_builder = helpers.load_module("menu.ui.builder.builder")
		local menu = menu_builder.build({
			is_paused = function() return false end,
			llm = {
				is_enabled = function() return true end,
				toggle = function() return true end,
				get_backend = function() return "ollama" end,
				streaming_revision = function() return 0 end,
				get_models = function() return {} end,
				get_current_model = function() return nil end,
			},
		})
		local function find(rows, title)
			for _, row in ipairs(rows or {}) do
				if row.title == title then return row end
				local found = type(row.menu) == "table" and find(row.menu, title)
				if found then return found end
			end
		end
		local row = find(menu, string.format(i18n.get("menu.llm.min_interval_label"), "300 ms"))
		helpers.assert_not_nil(row, "the minimum interval row shows the default")
		local preset = find(row.menu, "0 ms")
		helpers.assert_not_nil(preset, "0 ms turns the floor off")
		preset.fn()
		helpers.assert_eq(storage.get("llm.trigger.min_request_interval_ms"), 0)
		helpers.assert_eq(settings.get("min_request_interval_ms"), 0)
		helpers.assert_nil(find(row.menu, i18n.get("menu.settings.never")), "an interval has no never")
		restore()
	end)

	helpers.it("offers the \"never\" idle time as macOS does and shows it as the current choice (llm-debounce-never)", function()
		local settings, storage = load_settings({["llm.enabled"] = true, ["llm.models.selected"] = "ollama"})
		local i18n = require("core.i18n.engine.i18n")
		local menu_builder = helpers.load_module("menu.ui.builder.builder")
		local function build()
			return menu_builder.build({
				is_paused = function() return false end,
				llm = {
					is_enabled = function() return true end,
					toggle = function() return true end,
					get_backend = function() return "ollama" end,
					streaming_revision = function() return 0 end,
					get_models = function() return {} end,
					get_current_model = function() return nil end,
				},
			})
		end
		local function find(rows, title)
			for _, row in ipairs(rows or {}) do
				if row.title == title then return row end
				local found = type(row.menu) == "table" and find(row.menu, title)
				if found then return found end
			end
		end
		local never = i18n.get("menu.settings.never")
		local idle = find(build(), string.format(i18n.get("menu.llm.debounce_label"), "500 ms"))
		helpers.assert_not_nil(idle, "the idle-time row shows the default delay")
		local choice = find(idle.menu, never)
		helpers.assert_not_nil(choice, "the idle-time choices include Never")
		helpers.assert_true(not choice.checked)
		choice.fn()
		helpers.assert_eq(storage.get("llm.trigger.debounce_ms"), -1)
		helpers.assert_eq(settings.get("debounce_ms"), -1)
		local after = find(build(), string.format(i18n.get("menu.llm.debounce_label"), never))
		helpers.assert_not_nil(after, "the idle-time row names Never once chosen")
		helpers.assert_true(find(after.menu, never).checked)
		restore()
	end)
end)






-- ====================================================
-- ====================================================
-- ======= 2/ Shared Automatic Trigger Commands =======
-- ====================================================
-- ====================================================

--- Reads independent combinations without deriving expectations from setters.
--- @return table corpus
local function trigger_corpus()
	local file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/automatic_trigger_controls.json"), "rb"))
	local raw = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(raw))
end

--- Exercises real menu projection and the manifest-backed durable setting owner.
--- @param options table Fixture settings, current admission and writer refusal.
--- @param body function Assertions outside production callback guards.
local function with_trigger_menu(options, body)
	local corpus = trigger_corpus()
	local initial = {["llm.future_trigger_parameter"] = 42, ["llm.profiles.num_predictions"] = options.count or 1}
	for index, row in ipairs(corpus.rows) do initial["llm.trigger." .. row.native] = options.states[index] end
	initial["llm.enabled"], initial["llm.models.selected"] = true, options.backend or "ollama"
	if options.privacy_states then
		initial["llm.trigger.url_bar_filter_enabled"] = options.privacy_states[1]
		initial["llm.trigger.secure_filter_enabled"] = options.privacy_states[2]
	end
	local settings, storage = load_settings(initial)
	replace("ai.engine.settings.profile_settings", nil)
	local profiles = require("ai.engine.settings.profile_settings")
	local engine
	if options.native_epoch then
		replace("ai.engine.prediction.engine", nil)
		replace("ai.engine.settings.profiles", nil)
		replace("ai.engine.settings.enable_admission", nil)
		engine = require("ai.engine.prediction.engine")
	end
	if options.preference_epoch then storage.generation = function() return options.preference_epoch end end
	local observed = {writes = 0, redraws = 0}
	local write = storage.set
	storage.set = function(path, value)
		observed.writes = observed.writes + 1
		if options.refusal == "false" then return false end
		if options.refusal == "nil" then return nil end
		if options.refusal == "throw" then error("actual trigger writer refused") end
		return write(path, value)
	end
	local many = storage.set_many
	storage.set_many = function(values, source)
		observed.writes = observed.writes + 1
		if options.refusal == "false" then return false end
		if options.refusal == "nil" then return nil end
		if options.refusal == "throw" then error("actual privacy writer refused") end
		if options.before_writer then options.before_writer(storage) end
		return many(values, source)
	end
	if options.label or options.first then
		local renderer = assert(require("menu.engine.renderer").new({
			platform = "linux",
			manifest_path = function() return require("core.fs.engine.paths").shared("menu/_generated/menu_manifest.json") end,
			json_decode = function(raw)
				local root = assert(require("core.text.engine.json").decode(raw))
				if options.label then root.llm_trigger_menu[2].i18n = options.label end
				if options.first then
					local row = table.remove(root.llm_trigger_menu, 2)
					table.insert(root.llm_trigger_menu, 1, row)
				end
				return root
			end,
			i18n = require("core.i18n.engine.i18n"), logger = require("core.logger.engine.shim"),
		}))
		replace("menu.engine.manifest_menu", renderer)
	end
	replace("menu.ui.builder.builder", nil)
	local menu = require("menu.ui.builder.builder").build({
		is_paused = function() return options.paused == true end,
		on_menu_changed = function() observed.redraws = observed.redraws + 1 end,
		llm = {
			is_enabled = function()
				if engine then return engine.is_enabled() end
				return options.enabled ~= false
			end,
			toggle = function() return true end,
			get_models = function() return {} end,
			get_current_model = function() return nil end,
			get_backend = function() return options.backend or "ollama" end,
			streaming_revision = options.epoch_port or not options.missing_epoch and function()
				if options.native_epoch then return engine.streaming_revision() end
				if options.invalid_epoch ~= nil then return options.invalid_epoch end
				return 0
			end or nil,
		},
	})
	local parent
	local function walk(rows)
		for _, row in ipairs(rows or {}) do
			if row.title == require("core.i18n.engine.i18n").get("menu.llm.trigger_menu_title") and type(row.menu) == "table" then parent = row end
			if row.menu then walk(row.menu) end
		end
	end
	walk(menu)
	local ok, err = xpcall(function() body(assert(parent), settings, storage, observed, profiles, engine) end, debug.traceback)
	restore()
	if not ok then error(err, 0) end
end

--- Finds a native check by its expected translated identity.
--- @param parent table Actual trigger submenu.
--- @param key string Canonical translated label key.
--- @return table row
local function trigger_row(parent, key)
	-- A grayed row is drawn « label — reason » (33c0db4fa4 gave the privacy
	-- filters their save_unavailable reason), so the label is its prefix.
	local label = require("core.i18n.engine.i18n").get(key)
	for _, row in ipairs(parent.menu) do
		if type(row.title) == "string" and (row.title == label or row.title:sub(1, #label + 1) == label .. " ") then
			return row
		end
	end
	error("actual trigger menu omitted " .. key)
end

helpers.describe("LLM shared automatic trigger controls", function()
	helpers.it("replays four bool pairs through actual durable controls (shared-automatic-triggers)", function()
		local corpus = trigger_corpus()
		helpers.assert_eq(#corpus.states, 4)
		for _, states in ipairs(corpus.states) do
			for _, count in ipairs(corpus.prediction_counts) do
				for index, expected in ipairs(corpus.rows) do
					with_trigger_menu({states = states, count = count}, function(parent, settings, storage, observed)
						local row = trigger_row(parent, expected.i18n)
						helpers.assert_eq(row.checked or false, states[index])
						helpers.assert_eq(row.disabled or false, false)
						helpers.assert_eq(row.fn(), true)
						helpers.assert_eq(settings.get(expected.native), not states[index])
						settings._reset()
						helpers.assert_eq(settings.get(expected.native), not states[index], "restart resolves acknowledged sparse value")
						helpers.assert_eq(storage.get("llm.future_trigger_parameter"), 42)
						local neighbor = corpus.rows[index == 1 and 2 or 1]
						helpers.assert_eq(settings.get(neighbor.native), states[index == 1 and 2 or 1])
						helpers.assert_eq(observed.writes, 1)
						helpers.assert_eq(observed.redraws, 1)
					end)
				end
			end
		end
	end)

	helpers.it("takes shared labels and reordering into actual projection (shared-automatic-triggers)", function()
		local corpus = trigger_corpus()
		with_trigger_menu({states = {false, true}, label = corpus.alternate_i18n, first = true}, function(parent, _, _, observed)
			helpers.assert_eq(parent.menu[1].title, require("core.i18n.engine.i18n").get(corpus.alternate_i18n))
			helpers.assert_true(parent.menu[2].menu ~= nil, "numeric debounce provider follows the reordered shared check")
			helpers.assert_eq(observed.writes, 0)
		end)
	end)

	helpers.it("reads current values, commits while paused and refuses stale commands after master withdrawal (shared-automatic-triggers)", function()
		for _, expected in ipairs(trigger_corpus().rows) do
			local options = {states = {false, false}, count = 2}
			with_trigger_menu(options, function(parent, settings, storage, observed, profiles)
				local row = trigger_row(parent, expected.i18n)
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq(profiles.set("num_predictions", 1), true)
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq(settings.get(expected.native), false, "held callback toggles the effective current bool")
				options.paused = true
				helpers.assert_eq(row.fn(), true, "a pause stops typing, not configuration (EDD-1)")
				helpers.assert_eq(settings.get(expected.native), true)
				options.paused = false
				local writes, redraws = observed.writes, observed.redraws
				options.enabled = false
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(observed.writes, writes)
				helpers.assert_eq(observed.redraws, redraws)
				helpers.assert_eq(storage.get("llm.future_trigger_parameter"), 42)
			end)
		end
	end)

	helpers.it("never redraws or publishes refused writes including thrown native errors (shared-automatic-triggers)", function()
		for _, expected in ipairs(trigger_corpus().rows) do
			for _, mode in ipairs({"false", "nil", "throw"}) do
				with_trigger_menu({states = {false, false}, refusal = mode}, function(parent, settings, storage, observed)
					local ok, receipt = pcall(trigger_row(parent, expected.i18n).fn)
					if mode == "throw" then helpers.assert_eq(ok, false) else helpers.assert_eq(ok, true); helpers.assert_eq(receipt, false) end
					helpers.assert_eq(settings.get(expected.native), false)
					helpers.assert_eq(storage.get("llm.trigger." .. expected.native), false)
					helpers.assert_eq(storage.get("llm.future_trigger_parameter"), 42)
					helpers.assert_eq(observed.writes, 1)
					helpers.assert_eq(observed.redraws, 0)
				end)
			end
		end
	end)
end)


--- Reads the independent privacy declarations and boolean pairs.
--- @return table corpus
local function privacy_corpus()
	local file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/privacy_trigger_controls.json"), "rb"))
	local bytes = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(bytes))
end

helpers.describe("Shared privacy trigger native owners", function()
	helpers.it("publishes every bool pair sparsely, preserves neighbors and refuses repeated held callbacks (shared-privacy-triggers)", function()
		local corpus = privacy_corpus()
		helpers.assert_eq(#corpus.states, 4)
		for _, states in ipairs(corpus.states) do
			for _, count in ipairs(corpus.prediction_counts) do
				for index, expected in ipairs(corpus.rows) do
					with_trigger_menu({states = {false, false}, privacy_states = states, count = count}, function(parent, settings, storage, observed)
						local row = trigger_row(parent, expected.i18n)
						helpers.assert_eq(row.checked or false, states[index])
						helpers.assert_eq(row.disabled or false, false)
						helpers.assert_eq(row.fn(), true)
						helpers.assert_eq(settings.get(expected.linux), not states[index])
						settings._reset()
						helpers.assert_eq(settings.get(expected.linux), not states[index])
						local neighbor = corpus.rows[index == 1 and 2 or 1]
						helpers.assert_eq(settings.get(neighbor.linux), states[index == 1 and 2 or 1])
						helpers.assert_eq(storage.get("llm.future_trigger_parameter"), 42)
						helpers.assert_eq(observed.writes, 1)
						helpers.assert_eq(observed.redraws, 1)
						helpers.assert_eq(row.fn(), false)
						helpers.assert_eq(observed.writes, 1)
					end)
				end
			end
		end
	end)

	helpers.it("commits held privacy commands while paused, read on resume (shared-privacy-triggers)", function()
		for _, expected in ipairs(privacy_corpus().rows) do
			local options = {states = {false, false}, privacy_states = {false, false}}
			with_trigger_menu(options, function(parent, settings)
				local row = trigger_row(parent, expected.i18n)
				options.paused = true
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq(settings.get(expected.linux), true)
			end)
		end
	end)

	for _, condition in ipairs({"master withdrawn", "foreign source", "runtime disagreement"}) do
		helpers.it("refuses held privacy commands after " .. condition .. " (shared-privacy-triggers)", function()
			for _, expected in ipairs(privacy_corpus().rows) do
				local options = {states = {false, false}, privacy_states = {false, false}}
				with_trigger_menu(options, function(parent, settings, storage, observed)
					local row = trigger_row(parent, expected.i18n)
					if condition == "master withdrawn" then options.enabled = false end
					if condition == "foreign source" then
						storage.values["llm.future_trigger_parameter"] = 73
						storage.set("llm.display.show_info_bar", false)
					end
					if condition == "runtime disagreement" then storage.set(expected.path, true) end
					local writes = observed.writes
					helpers.assert_eq(row.fn(), false)
					helpers.assert_eq(observed.writes, writes)
					helpers.assert_eq(observed.redraws, 0)
					helpers.assert_eq(settings.get(expected.linux), false)
					helpers.assert_eq(storage.get("llm.future_trigger_parameter"), condition == "foreign source" and 73 or 42)
				end)
			end
		end)
	end

	helpers.it("keeps all refusal receipts strict and never publishes unknown source changes (shared-privacy-triggers)", function()
		for _, expected in ipairs(privacy_corpus().rows) do
			for _, mode in ipairs({"false", "nil", "throw"}) do
				with_trigger_menu({states = {false, false}, privacy_states = {false, false}, refusal = mode}, function(parent, settings, storage, observed)
					local ok, receipt = pcall(trigger_row(parent, expected.i18n).fn)
					if mode == "throw" then helpers.assert_eq(ok, false) else helpers.assert_eq(ok, true); helpers.assert_eq(receipt, false) end
					helpers.assert_eq(settings.get(expected.linux), false)
					helpers.assert_eq(storage.get(expected.path), false)
					helpers.assert_eq(storage.get("llm.future_trigger_parameter"), 42)
					helpers.assert_eq(observed.writes, 1)
					helpers.assert_eq(observed.redraws, 0)
				end)
			end
			with_trigger_menu({states = {false, false}, privacy_states = {false, false},
				before_writer = function(storage)
					storage.values["llm.future_trigger_parameter"] = 73
					storage.set("llm.display.show_info_bar", false)
				end}, function(parent, settings, storage, observed)
				helpers.assert_eq(trigger_row(parent, expected.i18n).fn(), false)
				helpers.assert_eq(storage.get(expected.path), false)
				helpers.assert_eq(settings.get(expected.linux), false)
				helpers.assert_eq(storage.get("llm.future_trigger_parameter"), 73)
				helpers.assert_eq(observed.redraws, 0)
			end)
		end
	end)
end)


helpers.describe("Shared privacy intent vectors", function()
	helpers.it("replays strict bool types, owner revisions and exact backend identities (shared-privacy-triggers)", function()
		local corpus, policy = privacy_corpus(), require("ai.engine.policy.trigger_policy")
		for _, vector in ipairs(corpus.vectors) do
			local expected, current = {}, {}
			for key, value in pairs(corpus.snapshot) do expected[key], current[key] = value, value end
			expected.owner = {}
			current.owner = expected.owner
			for key, value in pairs(vector.current or {}) do current[key] = value end
			for _, key in ipairs(vector.missing or {}) do current[key] = nil end
			if vector.new_owner then current.owner = {} end
			local actual = policy.intent(expected, current)
			helpers.assert_eq(actual.admitted, vector.admitted, vector.name)
			helpers.assert_eq(actual.value, vector.value, vector.name)
		end
	end)
end)


helpers.describe("Privacy callback native epoch retirement", function()
	helpers.it("retires held callbacks across a real pause and resume without changing canonical bytes (shared-privacy-triggers)", function()
		for _, expected in ipairs(privacy_corpus().rows) do
			local options = {states = {false, false}, privacy_states = {false, false}, native_epoch = true}
			with_trigger_menu(options, function(parent, settings, storage, observed, _, engine)
				local row = trigger_row(parent, expected.i18n)
				local revision = storage.generation()
				local _, before = storage.get_many({expected.path})
				local core = engine.streaming_revision()
				options.paused = true
				engine.on_pause_change(true)
				options.paused = false
				engine.on_pause_change(false)
				helpers.assert_true(engine.streaming_revision() > core)
				helpers.assert_eq(storage.generation(), revision)
				local _, after = storage.get_many({expected.path})
				helpers.assert_eq(after.content, before.content)
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(observed.writes, 0)
				helpers.assert_eq(observed.redraws, 0)
				helpers.assert_eq(settings.get(expected.linux), false)
			end)
		end
	end)

	helpers.it("retires held callbacks across actual master withdrawal and readmission (shared-privacy-triggers)", function()
		with_trigger_menu({states = {false, false}, privacy_states = {false, false}, native_epoch = true,
			backend = "api"}, function(parent, settings, storage, observed, _, engine)
			local expected = privacy_corpus().rows[1]
			local row = trigger_row(parent, expected.i18n)
			local core = engine.streaming_revision()
			helpers.assert_eq(engine.disable(), true)
			helpers.assert_eq(engine.is_enabled(), false)
			helpers.assert_eq(engine.enable(), true)
			helpers.assert_eq(engine.is_enabled(), true)
			helpers.assert_true(engine.streaming_revision() > core)
			local writes = observed.writes
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(observed.writes, writes)
			helpers.assert_eq(observed.redraws, 0)
			helpers.assert_eq(settings.get(expected.linux), false)
			helpers.assert_eq(storage.get("llm.future_trigger_parameter"), 42)
		end)
	end)

	helpers.it("keeps core and preference epochs independent at the floating point boundary (shared-privacy-triggers)", function()
		with_trigger_menu({states = {false, false}, privacy_states = {false, false}, native_epoch = true,
			preference_epoch = 9007199254740992}, function(parent, _, storage, observed, _, engine)
			local row = trigger_row(parent, privacy_corpus().rows[1].i18n)
			local core = engine.streaming_revision()
			engine.cancel()
			helpers.assert_eq(engine.streaming_revision(), core + 1)
			helpers.assert_eq(storage.generation(), 9007199254740992)
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(observed.writes, 0)
			helpers.assert_eq(observed.redraws, 0)
		end)
	end)

	helpers.it("refuses missing or invalid native epochs without a fallback (shared-privacy-triggers)", function()
		local cases = {{missing_epoch = true}, {invalid_epoch = "1"}, {invalid_epoch = -1},
			{invalid_epoch = 0.5}, {invalid_epoch = math.huge}, {invalid_epoch = 0 / 0},
			{epoch_port = setmetatable({}, {__call = function() return 0 end})}}
		for _, value in ipairs(cases) do
			value.states, value.privacy_states = {false, false}, {false, false}
			with_trigger_menu(value, function(parent, _, _, observed)
				local row = trigger_row(parent, privacy_corpus().rows[1].i18n)
				helpers.assert_eq(row.disabled, true)
				-- A row grayed with its reason carries nothing to run (33c0db4fa4).
				helpers.assert_nil(row.fn)
				helpers.assert_eq(observed.writes, 0)
				helpers.assert_eq(observed.redraws, 0)
			end)
		end
	end)
end)

helpers.describe("joined resident AI application context", function()
	local function context()
		return { app_id = "code", title = "Owned document", native_identity = "x11:123:42" }
	end
	helpers.it("uses the joined owner context instead of a different legacy foreground application (llm-global-context)", function()
		with_url_request({ app = "firefox", url = true, privacy_guard = function() return false end,
			privacy_context = context }, function(observed)
			helpers.assert_eq(observed.chats, 1, "the actual joined editor owner admits this request")
			helpers.assert_eq(observed.windows, 0, "a joined owner cannot be replaced by an unrelated window lookup")
			helpers.assert_eq(observed.probes, 0)
		end)
	end)
	for _, kind in ipairs({ "unknown", "scalar", "missing app", "missing title", "missing native identity", "throw" }) do
		helpers.it("refuses " .. kind .. " joined context without a legacy fallback (llm-global-context)", function()
			with_url_request({ app = "code", privacy_guard = function() return false end,
				privacy_context = function()
					if kind == "unknown" then return nil end
					if kind == "scalar" then return "code" end
					if kind == "throw" then error("controlled joined context failure") end
					local current = context()
					current[({ ["missing app"] = "app_id", ["missing title"] = "title", ["missing native identity"] = "native_identity" })[kind]] = nil
					return current
				end }, function(observed)
					helpers.assert_eq(observed.chats, 0)
					helpers.assert_eq(observed.windows, 0, "unknown joined ownership must not fall back to native window labels")
				end)
		end)
	end
	helpers.it("refuses a joined context callback that cancels its originating request (llm-global-context)", function()
		local engine
		with_url_request({ app = "code", privacy_guard = function() return false end,
			before = function(current) engine = current end,
			privacy_context = function() engine.cancel(); return context() end }, function(observed)
			helpers.assert_eq(observed.chats, 0)
			helpers.assert_eq(observed.windows, 0)
		end)
	end)
end)


helpers.describe("LLM trigger settings: applications the trigger never runs in", function()
	helpers.it("keeps trigger exclusions when a caller mutates a returned list (trigger-apps-alias)", function()
		local settings, storage = load_settings()
		assert(settings.set_disabled_apps({ "bank" }))
		local exposed = settings.get("disabled_apps")
		exposed[1] = nil
		local disabled, stored = settings.is_app_disabled("bank"), storage.get("llm.trigger.disabled_apps")
		restore()
		helpers.assert_true(disabled, "mutating a returned list cannot turn predictions back on")
		helpers.assert_eq(stored, { "bank" })
	end)

	helpers.it("owns direct trigger exclusion input independently after persistence (trigger-apps-alias)", function()
		local settings = load_settings()
		local candidate = { "bank" }
		assert(settings.set("disabled_apps", candidate))
		candidate[1] = nil
		local disabled = settings.is_app_disabled("bank")
		restore()
		helpers.assert_true(disabled, "caller-owned edits cannot change the committed runtime list")
	end)
	helpers.it("refuses sparse exclusion edits without erasing protected applications (trigger-apps-sparse)", function()
		local settings, storage = load_settings()
		assert(settings.set_disabled_apps({ "firefox", "bank" }))
		local edited = { [1] = "firefox", [3] = "bank" }
		local accepted = settings.set_disabled_apps(edited)
		local still_disabled, stored = settings.is_app_disabled("bank"), storage.get("llm.trigger.disabled_apps")
		restore()
		helpers.assert_eq(accepted, false)
		helpers.assert_true(still_disabled, "a missing list index cannot silently remove an exclusion")
		helpers.assert_eq(stored, { "firefox", "bank" })
	end)

	helpers.it("refuses a non-array whose entry count matches its Lua length (trigger-apps-sparse)", function()
		local settings = load_settings()
		local malformed = { "firefox", nil, "bank", "terminal" }
		malformed[0] = "editor"
		local accepted = settings.set("disabled_apps", malformed)
		restore()
		helpers.assert_eq(accepted, false, "a count equal to #value does not prove a dense array")
	end)
	helpers.it("trigger-apps: stores normalized distinct identifiers and matches the focused application", function()
		local settings, storage = load_settings()
		helpers.assert_eq(settings.disabled_apps(), {})
		helpers.assert_eq(settings.is_app_disabled("firefox"), false)
		helpers.assert_true(settings.set_disabled_apps({ "Firefox", "org.gnome.Terminal", "firefox.exe" }))
		helpers.assert_eq(settings.disabled_apps(), { "firefox", "org.gnome.terminal" })
		helpers.assert_eq(storage.get("llm.trigger.disabled_apps"), { "firefox", "org.gnome.terminal" })
		helpers.assert_true(settings.is_app_disabled("FIREFOX"))
		helpers.assert_true(settings.is_app_disabled("org.gnome.Terminal"))
		helpers.assert_eq(settings.is_app_disabled("kate"), false)
		helpers.assert_eq(settings.is_app_disabled(nil), false)
		helpers.assert_true(settings.set_disabled_apps({}))
		helpers.assert_true(not storage.has("llm.trigger.disabled_apps"), "the neutral value stays sparse")
		restore()
	end)

	helpers.it("trigger-apps: an unusable identifier or a refused write changes nothing", function()
		local settings = load_settings()
		helpers.assert_eq(settings.set_disabled_apps({ "firefox", "" }), false)
		helpers.assert_eq(settings.disabled_apps(), {})
		restore()
		local failing = load_settings({}, true)
		helpers.assert_eq(failing.set_disabled_apps({ "firefox" }), false)
		helpers.assert_eq(failing.is_app_disabled("firefox"), false)
		restore()
	end)

	helpers.it("trigger-apps: a hand-edited list that is not normalized is outdated, not half-read", function()
		local settings = load_settings({ ["llm.trigger.disabled_apps"] = { "Firefox" } })
		helpers.assert_eq(settings.disabled_apps(), {}, "the shipped empty list applies")
		restore()
	end)
end)
