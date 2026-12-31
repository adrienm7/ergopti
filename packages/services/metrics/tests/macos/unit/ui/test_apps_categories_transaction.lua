--- tests/unit/metrics/ui/test_apps_categories_transaction.lua

--- ==============================================================================
--- MODULE: Metrics Apps Category Persistence Transaction Tests
--- DESCRIPTION:
--- Drives the real category editor over the classified FileSystem contract.
--- Unsafe source identities must never become an empty map, and no dashboard
--- state may publish before the symlink-revalidating atomic writer commits.
--- ==============================================================================

local helpers = require("tests.helpers")
local WarningContract = require("tests.support.dialog_warning_contract")
local CategoryStore = require("metrics.engine.apps.category_store")
local CATEGORY_OWNERS = {
	"hs",
	"tests.stubs.hs",
	"hs.fs",
	"hs.json",
	"metrics.ui.metrics_apps",
	"core.ui.ui.builder",
	"core.logger.engine.logger",
	"core.ui.engine.dialog_util",
	"core.fs.adapters.file_system",
	"settings.engine.paths",
	"core.events.timer_scheduler",
	"metrics.engine.journal.log_manager",
	"core.ui.adapters.webview_result",
	"platform.focus.running_application",
	"core.ui.adapters.own_window",
	"core.fs.engine.native_path",
}

-- The driver folder of an installed app is inside its read-only bundle, and
-- has no data folder: the categories belong to the configuration folder.
local DRIVER_DIR = "/Applications/Ergoptia.app/Contents/Resources/" .. require("core.text._generated.repo_paths").ids["ergoptia.macos"]
local CONFIG_DIR = "/virtual/ergopti/"
local TARGET_PATH = CONFIG_DIR .. "app_categories.json"
local INITIAL_JSON = '{"Example":{"score":0,"type":"Old"}}'

--- Runs a callback with category-file adapter calls virtualized and observed.
--- Direct access to the category pathname throws so an io.open regression is
--- causal and cannot silently bypass the status stub.
--- @param spec table Read sequence, initial bytes, and write result.
--- @param callback function Receives module, state, chooser callbacks, logs.
local function with_category_store_owned(spec, callback)
	local original_open = io.open
	local state = {
		target = spec.initial or INITIAL_JSON,
		config_dir = CONFIG_DIR,
		exists = spec.initial_status ~= "absent",
		read_calls = 0,
		writes = 0,
		ui_pushes = 0,
	}
	local chooser_callbacks = {}
	local logs = {}

	io.open = function(path, mode)
		if path == TARGET_PATH then
			error("category persistence bypassed core.fs.adapters.file_system in mode " .. tostring(mode))
		end
		return original_open(path, mode)
	end

	package.loaded["core.fs.adapters.file_system"] = {
		read_with_status = function(path)
			helpers.assert_eq(path, TARGET_PATH)
			state.read_calls = state.read_calls + 1
			local observation = spec.read_sequence and spec.read_sequence[state.read_calls] or nil
			local status = observation and observation.status
				or (state.exists and (spec.read_status or "ok") or "absent")
			local detail = observation and observation.detail or spec.read_detail
			if status == "ok" then return state.target, "ok" end
			return nil, status, detail or status
		end,
		write = function(path, payload)
			helpers.assert_eq(path, TARGET_PATH)
			state.writes = state.writes + 1
			if spec.external_before_publish then
				state.target = spec.external_before_publish
				state.exists = true
			end
			if spec.write_result == false then return false end
			state.target = payload
			state.exists = true
			return true
		end,
		write_if_unchanged = function(path, payload, expected_source)
			helpers.assert_eq(path, TARGET_PATH)
			state.writes = state.writes + 1
			if spec.external_before_publish then
				state.target = spec.external_before_publish
				state.exists = true
			end
			if spec.write_result == false then return false end
			local current_status = state.exists and "ok" or "absent"
			if type(expected_source) ~= "table" or expected_source.status ~= current_status then
				return false
			end
			if current_status == "ok" and expected_source.content ~= state.target then
				return false
			end
			state.target = payload
			state.exists = true
			return true
		end,
	}

	local noop = function() end
	package.loaded["core.logger.engine.logger"] = {
		debug = noop, trace = noop, done = noop, info = noop, start = noop, success = noop,
		warn = function(_log, format_string, ...)
			logs[#logs + 1] = string.format(format_string, ...)
		end,
		error = function(_log, format_string, ...)
			logs[#logs + 1] = string.format(format_string, ...)
		end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		text_prompt = function(_title, _prompt, _prior, confirm, _cancel)
			if spec.during_prompt then spec.during_prompt(state) end
			return confirm, spec.score_input or "1"
		end,
		alert = noop,
	}
	state.warnings = WarningContract.attach(package.loaded["core.ui.engine.dialog_util"])
	local previous_modules = {}
	for _, name in ipairs({ "hs.fs", "core.events.timer_scheduler", "metrics.engine.journal.log_manager",
			"settings.engine.paths" }) do
		previous_modules[name] = { value = package.loaded[name] }
	end
	package.loaded["settings.engine.paths"] = { get_config_dir = function() return state.config_dir end }
	package.loaded["hs.fs"] = { dir = function() return function() end, {} end }
	package.loaded["core.events.timer_scheduler"] = {
		after = function() return { timer = {} }, true end,
		cancel = function(handle) handle.timer = nil; return true end,
	}
	package.loaded["metrics.engine.journal.log_manager"] = { on_ingest_done = function() return true end }
	package.loaded["core.ui.ui.builder"] = {
		show_webview = function()
			return {
				show = function(self) return self end,
				bringToFront = function(self) return self end,
				hswindow = function() return nil end,
				delete = function() end,
				evaluateJavaScript = function(self)
					state.ui_pushes = state.ui_pushes + 1
					return self
				end,
			}
		end,
	}

	local chooser = {
		new = function(on_choice)
			chooser_callbacks[#chooser_callbacks + 1] = on_choice
			local object = {}
			function object:placeholderText(_value) return self end
			function object:choices(_values) return self end
			function object:searchSubText(_enabled) return self end
			function object:show() return self end
			return object
		end,
	}
	local metrics = helpers.load_with_stubs("metrics.ui.metrics_apps", {
		configdir = DRIVER_DIR,
		chooser = chooser,
		application = { find = function() return nil end },
		image = {},
	})

	local ok, result = xpcall(function()
		helpers.assert_true(metrics.show(), "category publication requires a real active dashboard owner")
		return callback(metrics, state, chooser_callbacks, logs)
	end, debug.traceback)

	io.open = original_open
	package.loaded["metrics.ui.metrics_apps"] = nil
	package.loaded["core.ui.ui.builder"] = nil
	package.loaded["core.ui.engine.dialog_util"] = nil
	package.loaded["core.logger.engine.logger"] = nil
	package.loaded["core.fs.adapters.file_system"] = nil
	for name, prior in pairs(previous_modules) do package.loaded[name] = prior.value end
	if not ok then error(result, 0) end
	return result
end

--- Owns the native/global and cache lifetime even if fixture construction fails.
--- @param spec table Fixture controls.
--- @param callback function Business scenario, forwarded unchanged.
--- @return ... results Original scenario return values.
local function with_category_store(spec, callback)
	local incoming_open = io.open
	local outcome = table.pack(xpcall(function()
		return helpers.with_stub_scope(CATEGORY_OWNERS, function()
			return with_category_store_owned(spec, callback)
		end)
	end, debug.traceback))
	io.open = incoming_open
	if not outcome[1] then error(outcome[2], 0) end
	return table.unpack(outcome, 2, outcome.n)
end

--- Opens the real category picker and selects a replacement category when the
--- production loader allowed the chooser to exist.
--- @param metrics table Real metrics_apps module.
--- @param callbacks function[] Captured chooser callbacks.
local function attempt_edit(metrics, callbacks)
	metrics.prompt_category("Example", "Old", 0)
	if callbacks[1] then callbacks[1]({ _kind = "pick", _value = "New" }) end
end





-- ================================================
-- ================================================
-- ======= 1/ Read Ownership Is Fail-Closed =======
-- ================================================
-- ================================================

helpers.describe("metrics_apps categories: concurrent edit", function()
	helpers.it("preserves a category changed while the score prompt is open", function()
		local changed = '{"Example":{"score":2,"type":"Concurrent"}}'
		with_category_store({ during_prompt = function(state) state.target = changed end }, function(metrics, state, callbacks)
			attempt_edit(metrics, callbacks)
			helpers.assert_eq(state.target, changed)
		end)
	end)
	helpers.it("refuses a configuration folder change during confirmation", function()
		with_category_store({ during_prompt = function(state) state.config_dir = "/virtual/other/" end },
			function(metrics, state, callbacks)
				attempt_edit(metrics, callbacks)
				helpers.assert_eq(state.target, INITIAL_JSON)
				helpers.assert_eq(state.writes, 0)
			end)
	end)

	helpers.it("preserves a category changed while the rename prompt is open", function()
		local changed = '{"Example":{"score":2,"type":"Concurrent"}}'
		with_category_store({ during_prompt = function(state) state.target = changed end }, function(metrics, state, callbacks)
			metrics.prompt_category("Example", "Old", 0)
			callbacks[1]({ _kind = "rename" })
			callbacks[2]({ text = "Old" })
			helpers.assert_eq(state.target, changed)
		end)
	end)

end)

helpers.describe("metrics_apps categories: unsafe input is never treated as empty", function()
	for _, case in ipairs({
		{ label = "EACCES", read_status = "error", read_detail = "permission denied" },
		{ label = "dangling symlink", read_status = "error", read_detail = "dangling target" },
		{ label = "directory", read_status = "error", read_detail = "not a regular file" },
		{ label = "corrupt JSON", read_status = "ok", initial = "{PRIVATE-CORRUPT-CATEGORY" },
	}) do
		helpers.it(case.label .. " preserves exact bytes and publishes no editor", function()
			with_category_store(case, function(metrics, state, callbacks, logs)
				local before = state.target
				attempt_edit(metrics, callbacks)
				helpers.assert_eq(#callbacks, 0,
					"a category editor must not open over state it failed to own")
				helpers.assert_eq(state.target, before,
					"read failure must preserve the user's exact committed category bytes")
				helpers.assert_eq(state.read_calls, 1,
					"the editor must consume one classified adapter snapshot")
				helpers.assert_eq(state.writes, 0,
					"unsafe input must never reach the publication boundary")
				helpers.assert_true(#logs > 0,
					"read refusal must be visible in the file logger")
			end)
		end)
	end

	helpers.it("(app-categories-outside-bundle) the dashboard reads and writes the configuration folder", function()
		-- dev.152 read hs.configdir .. "/data/app_categories.json": inside an
		-- installed app that folder is missing, every read was an error, and
		-- « Temps sur les applications » refused to render anything.
		with_category_store({ initial_status = "absent" }, function(metrics, state, callbacks, logs)
			attempt_edit(metrics, callbacks)
			helpers.assert_true(state.read_calls >= 1, "the editor read the category file")
			helpers.assert_eq(#callbacks, 1, "a first run with no category file opens the editor")
			helpers.assert_eq(state.writes, 1, "the first category is written beside config.toml")
			helpers.assert_eq(#logs, 0, "a missing category file is no error")
		end)
	end)

	helpers.it("a proven absence can create the first category file", function()
		with_category_store({ initial_status = "absent" }, function(metrics, state, callbacks, _logs)
			attempt_edit(metrics, callbacks)
			helpers.assert_eq(#callbacks, 1)
			helpers.assert_eq(state.writes, 1)
			helpers.assert_true(state.target:find('"type":"New"', 1, true) ~= nil)
			helpers.assert_eq(state.ui_pushes, 1)
		end)
	end)
end)





-- ======================================================
-- ======================================================
-- ======= 2/ Save Publication Is One Transaction =======
-- ======================================================
-- ======================================================

helpers.describe("metrics_apps categories: failed publication exposes no candidate", function()
	for _, failure in ipairs({ "write", "close", "rename" }) do
		helpers.it(failure .. " failure preserves disk and suppresses UI success", function()
			with_category_store({ write_result = false }, function(metrics, state, callbacks, logs)
				local before = state.target
				attempt_edit(metrics, callbacks)
				helpers.assert_eq(#callbacks, 1, "a valid source must expose one picker")
				helpers.assert_eq(state.target, before,
					failure .. " failure must preserve the previous committed file")
				helpers.assert_eq(state.writes, 1,
					failure .. " failure must reach the atomic adapter exactly once")
				helpers.assert_eq(state.ui_pushes, 0,
					failure .. " failure must not publish a success refresh")
				helpers.assert_true(#logs > 0,
					failure .. " failure must be visible in the file logger")
			end)
		end)
	end

	helpers.it("a retarget between source snapshots refuses the mutation before write", function()
		with_category_store({ read_sequence = {
			{ status = "ok" },
			{ status = "error", detail = "symlink identity changed" },
		} }, function(metrics, state, callbacks, logs)
			local before = state.target
			attempt_edit(metrics, callbacks)
			helpers.assert_eq(#callbacks, 1,
				"the first committed snapshot may expose the picker")
			helpers.assert_eq(state.read_calls, 2,
				"the accepted choice must re-read before building its mutation")
			helpers.assert_eq(state.writes, 0,
				"a changed source identity must never reach publication")
			helpers.assert_eq(state.target, before)
			helpers.assert_eq(state.ui_pushes, 0)
			helpers.assert_true(#logs > 0)
		end)
	end)

	helpers.it("a retarget refused by the writer preserves disk and UI state", function()
		with_category_store({ write_result = false }, function(metrics, state, callbacks, _logs)
			local before = state.target
			attempt_edit(metrics, callbacks)
			helpers.assert_eq(state.read_calls, 2)
			helpers.assert_eq(state.writes, 1)
			helpers.assert_eq(state.target, before)
			helpers.assert_eq(state.ui_pushes, 0)
		end)
	end)

	helpers.it("an external edit after the mutation read wins byte-for-byte", function()
		local external = '{"Example":{"score":2,"type":"External"}}'
		with_category_store({ external_before_publish = external },
			function(metrics, state, callbacks, _logs)
				attempt_edit(metrics, callbacks)
				helpers.assert_eq(state.read_calls, 2,
					"the chosen edit must derive from one fresh classified snapshot")
				helpers.assert_eq(state.writes, 1)
				helpers.assert_eq(state.target, external,
					"the external winner must survive byte-for-byte")
				helpers.assert_eq(state.ui_pushes, 0,
					"a rejected stale edit must publish no dashboard success")
			end)
	end)

	helpers.it("(app-category-store) an edit upgrades the previous flat layout and keeps every other category", function()
		local flat = '{"Example":{"score":0,"type":"Old"},"Other":{"score":2,"type":"Kept"}}'
		with_category_store({ initial = flat }, function(metrics, state, callbacks, _logs)
			attempt_edit(metrics, callbacks)
			helpers.assert_eq(state.writes, 1)
			local saved = assert(CategoryStore.decode(state.target, require("core.text.engine.json").decode))
			helpers.assert_eq(saved.legacy, false, "the file is rewritten in the shared versioned layout")
			helpers.assert_eq(saved.apps, {
				Example = { type = "New", score = 1 },
				Other = { type = "Kept", score = 2 },
			})
		end)
	end)

	helpers.it("(app-category-store) a document the codec refuses is never replaced", function()
		-- Blank category: valid JSON, invalid entry. Reading it as empty would let the next
		-- edit overwrite every category the user has.
		local invalid = '{"Example":{"score":0,"type":""}}'
		with_category_store({ initial = invalid }, function(metrics, state, callbacks, logs)
			attempt_edit(metrics, callbacks)
			helpers.assert_eq(#callbacks, 0)
			helpers.assert_eq(state.writes, 0)
			helpers.assert_eq(state.target, invalid)
			helpers.assert_true(#logs > 0)
		end)
	end)

	helpers.it("success commits bytes before one UI refresh", function()
		with_category_store({}, function(metrics, state, callbacks, _logs)
			attempt_edit(metrics, callbacks)
			helpers.assert_eq(state.writes, 1,
				"the target must be published through one atomic adapter call")
			helpers.assert_true(state.target:find('"type":"New"', 1, true) ~= nil,
				"the committed file must contain the accepted category")
			helpers.assert_eq(state.ui_pushes, 1,
				"the dashboard may refresh exactly once after disk commit")
		end)
	end)
end)

helpers.describe("metrics warning native signature", function()
	helpers.it("presents an invalid score warning without saving the category", function()
		-- The shared value check's refusal names the declared range (value-validation):
		-- a word, past the maximum, a fraction past it written with a comma and a
		-- hexadecimal string. A blank answer returns to the unedited score (PCK-13).
		for _, input in ipairs({ "abc", "3", "2,5", "0x1" }) do
			with_category_store({ score_input = input }, function(metrics, state, callbacks)
				local before = state.target
				attempt_edit(metrics, callbacks)
				helpers.assert_eq(state.warnings.shown, {
					{ "dialog.value_check.title", "dialog.value_check.range_decimal", "button.ok" },
				}, "Invalid scores must show their warning through the native message/button contract")
				helpers.assert_eq(state.warnings.refused, 0)
				helpers.assert_eq(state.target, before)
				helpers.assert_eq(state.writes, 0)
				helpers.assert_eq(state.ui_pushes, 0)
			end)
		end
	end)
end)

return true
