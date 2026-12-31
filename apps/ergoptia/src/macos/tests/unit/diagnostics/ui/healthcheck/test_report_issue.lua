--- tests/unit/diagnostics/ui/healthcheck/test_report_issue.lua

--- ==============================================================================
--- MODULE: Diagnostics Page Actions And Report A Bug (macOS)
--- DESCRIPTION:
--- The diagnostics page asks, the host does (ui.healthcheck.report.perform):
--- copy the report, save it as a Markdown file under the logs folder and
--- reveal it, report it on GitHub (copy the report, then open the bug form
--- with that whole report prefilled, the browser last so the form keeps the
--- focus), open a folder it collected or a settings page the schema declares.
--- Whatever the page sent, the home folder and the account name reach neither
--- the clipboard, the file nor the URL (report-bug-flow). Debug > Report a bug
--- runs that report action on a fresh snapshot, without the window.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")
local Json = require("core.text.engine.json")
local Share = require("diagnostics.engine.healthcheck.share")

local HOME = "/Users/jdoe"
local LOGS = HOME .. "/" .. AppDirs.macos.relative
local NAME = "ergopti-diagnostics-macos-2026-09-24T10_00_00Z.md"
local REPORT = "# Ergoptia diagnostics\n\nconfig_dir: /Users/jdoe/" .. AppDirs.config.macos_relative .. " (jdoe)\n"

--- Reads a shared JSON document.
--- @param rel string Path under common/.
--- @return table
local function shared_json(rel)
	local fh = assert(io.open(helpers.shared(rel), "rb"))
	local data = Json.decode(fh:read("*a"))
	fh:close()
	return data
end

--- The documents a host works from, read from their single sources.
--- @return table
local function documents()
	local schema = shared_json("diagnostics/data/schema.json")
	-- The host fills the product names when it loads the export strings (snapshot.load_config).
	schema.export_strings = require("core.i18n.engine.product_names").fill_catalogue(shared_json("core/i18n/data/locales/en.json"))
	return {
		schema     = schema,
		templates  = shared_json("diagnostics/data/issue_templates.json"),
		redaction  = shared_json("diagnostics/data/redaction.json"),
		repository = shared_json("updater/data/defaults.json").github,
	}
end

--- Loads the report module with every side effect recorded.
--- @return table Report, table calls, table overrides
local function load_report()
	helpers.load_with_stubs("core.logger.engine.logger")
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["diagnostics.ui.healthcheck.report"] = nil
	local Report = require("diagnostics.ui.healthcheck.report")
	local calls = { copy = {}, save = {}, reveal = {}, open = {}, open_url = {}, make_dir = {} }
	local overrides = {
		identity = function() return { home = HOME, user = "jdoe" } end,
		copy = function(text) calls.copy[#calls.copy + 1] = text; return true end,
		save = function(dir, name, text)
			calls.save[#calls.save + 1] = { dir = dir, name = name, text = text }
			return dir .. "/" .. name
		end,
		reveal = function(path) calls.reveal[#calls.reveal + 1] = path; return true end,
		make_dir = function(dir) calls.make_dir[#calls.make_dir + 1] = dir; return true end,
		exists = function() return true end,
		open = function(target) calls.open[#calls.open + 1] = target; return true end,
		open_url = function(url) calls.open_url[#calls.open_url + 1] = url; return true end,
		notify = function() return true end,
	}
	-- Every side effect in the order it ran, to prove what runs last
	calls.order = {}
	for name, fn in pairs(overrides) do
		if name ~= "identity" then
			overrides[name] = function(...)
				calls.order[#calls.order + 1] = name
				return fn(...)
			end
		end
	end
	return Report, calls, overrides
end

--- Adapts the existing synchronous effect fixtures to explicit completion.
local function async_effects(overrides)
	local effects = {}
	for key, value in pairs(overrides or {}) do effects[key] = value end
	for _, key in ipairs({ "open", "reveal", "open_url" }) do
		local effect = effects[key]
		if effect then effects[key] = function(target, done)
			done({ ok = effect(target) == true })
			return { cancel = function() end }
		end end
	end
	return effects
end

--- Receives the inline terminal produced by the existing synchronous fixtures.
local function completed_action(Report, action, paths, config, context, overrides, snapshot)
	local result
	Report.perform(action, paths, config, context, async_effects(overrides), snapshot, {
		current = function() return true end,
		complete = function(receipt) result = receipt end,
	})
	assert(result ~= nil, "The synchronous fixture must complete inline")
	return result
end

-- Direct injections and the timing reader's native path consumer form one fixture.
local NATIVE_MODULES = {
	"core.process.adapters.shell_runner", "core.events.timer_scheduler", "diagnostics.ui.healthcheck.report",
	"core.logger.engine.logger", "core.timing.engine.timings", "core.fs.engine.paths",
}

--- Keeps the complete asynchronous fixture body under one restoration boundary.
--- @param body function Construction, callbacks and assertions.
local function with_native_opener(body)
	return helpers.with_stub_scope(NATIVE_MODULES, body)
end

--- Runs one native-opener subject with its complete fixture lifetime.
local function native_case(name, body)
	helpers.it(name, function() return with_native_opener(body) end)
end

--- Captures the native opener without opening any desktop application.
local function native_opener()
	local Report, calls, overrides = load_report()
	local native = { tasks = {}, timers = {}, callbacks = {}, current = true, errors = {} }
	package.loaded["core.logger.engine.logger"].error = function(_, message, ...)
		native.errors[#native.errors + 1] = string.format(message, ...)
	end
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			if native.timer_throw then error("controlled timer refusal") end
			local timer = { callback = callback, delay = delay }
			native.timers[#native.timers + 1] = timer
			if native.timer_hook then native.timer_hook() end
			return timer, native.timer_refuse ~= true
		end,
		cancel = function(timer) timer.cancelled = true; return true end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(bin, args, done)
			if native.construct_throw then error("controlled construction refusal") end
			if native.construct_refuse then return nil end
			local task = { bin = bin, args = args, done = done, started = false, settled = false, stopped = 0 }
			function task.start()
				task.deadline_count_at_start = #native.timers
				if native.start_throw then error("controlled start refusal") end
				task.started = native.start_refuse ~= true
				if native.start_complete_throw then task.finish(0); error("controlled completed start exception") end
				return task.started
			end
			function task.isSettled() return task.settled end
			function task.onSettled(callback) task.observer = callback; return true end
			function task.terminate()
				task.stopped = task.stopped + 1
				if native.cancel_hook then native.cancel_hook(task) end
				return native.terminate_refuse ~= true, "pending"
			end
			function task.finish(code)
				task.settled = true
				if done then done(code, "", "controlled opener") end
				if task.observer then task.observer() end
			end
			native.tasks[#native.tasks + 1] = task
			return task
		end,
	}
	local function run()
		return Report.perform({ action = "open_path", id = "errors_today" },
			{ errors_today = "/synthetic/errors.log" }, {}, {}, { exists = function() return true end }, nil, {
				current = function() return native.current end,
				complete = function(result) native.callbacks[#native.callbacks + 1] = result end,
			})
	end
	return native, run, Report, calls, overrides
end

helpers.describe("macOS diagnostics native opener completion (macos-opener-terminal)", function()
	native_case("refuses a throwing timing reader before constructing a native capability", function()
		local native, run = native_opener()
		local previous = package.loaded["core.timing.engine.timings"]
		package.loaded["core.timing.engine.timings"] = { sec = function() error("controlled timing admission refusal") end }
		local ok, detail = pcall(run)
		package.loaded["core.timing.engine.timings"] = previous
		helpers.assert_true(ok, tostring(detail))
		helpers.assert_eq(#native.callbacks, 1)
		helpers.assert_eq(native.callbacks[1].ok, false)
		helpers.assert_eq(#native.tasks, 0, "a missing deadline must not pin a prepared native task")
	end)

	native_case("receives exit 23 instead of acknowledging start", function()
		local native, run = native_opener()
		run()
		helpers.assert_eq(#native.callbacks, 0, "native admission cannot complete an action")
		native.tasks[1].finish(23)
		helpers.assert_eq(#native.callbacks, 1, "the genuine terminal reaches the owner")
		helpers.assert_eq(native.callbacks[1].ok, false)
	end)

	native_case("admits the canonical deadline before starting the native opener", function()
		local native, run = native_opener()
		run()
		helpers.assert_eq(#native.timers, 1, "an accepted opener requires its deadline")
		native.timers[1].callback()
		helpers.assert_eq(native.tasks[1].stopped, 1, "deadline retains the exact child for retirement")
		native.tasks[1].finish(0)
		helpers.assert_eq(native.callbacks[1].ok, false, "late exit zero cannot erase the deadline")
	end)

	native_case("cancel fences completion while retaining pending native retirement", function()
		local native, run = native_opener()
		local request = run()
		helpers.assert_true(type(request.cancel) == "function", "the action retains cancellation authority")
		request.cancel()
		helpers.assert_eq(native.tasks[1].stopped, 1)
		native.tasks[1].finish(0)
		helpers.assert_eq(#native.callbacks, 0)
	end)

	native_case("independent current owners retain both concurrent opener children", function()
		local native, run = native_opener()
		run()
		run()
		helpers.assert_eq(native.tasks[1].stopped, 0, "another current owner's opener is not cleanup debt")
		native.tasks[1].finish(0)
		native.tasks[2].finish(23)
		helpers.assert_eq(#native.callbacks, 2)
		helpers.assert_eq(native.callbacks[1].ok, true)
		helpers.assert_eq(native.callbacks[2].ok, false)
	end)

	native_case("cancelling one concurrent opener cannot cancel its independent sibling", function()
		local native, run = native_opener()
		local first = run()
		run()
		first.cancel()
		helpers.assert_eq(native.tasks[1].stopped, 1)
		helpers.assert_eq(native.tasks[2].stopped, 0)
		native.tasks[2].finish(0)
		helpers.assert_eq(#native.callbacks, 1)
	end)
	native_case("an inline terminal followed by start throw logs once without a second outcome", function()
		local native, run = native_opener()
		native.start_complete_throw = true
		run()
		helpers.assert_eq(#native.callbacks, 1)
		helpers.assert_eq(native.callbacks[1].ok, true)
		helpers.assert_eq(#native.errors, 1, "the exception remains observable after terminal success")
		helpers.assert_contains(native.errors[1], "controlled completed start exception")
	end)

	for _, refusal in ipairs({ "timer_refuse", "timer_throw", "construct_refuse", "construct_throw", "start_refuse", "start_throw" }) do
		native_case("native opener admission refuses without hanging: " .. refusal, function()
			local native, run = native_opener()
			native[refusal] = true
			run()
			helpers.assert_eq(#native.callbacks, 1)
			helpers.assert_eq(native.callbacks[1].ok, false)
			if refusal:match("^timer") then helpers.assert_eq(native.tasks[1].started, false) end
		end)
	end

	native_case("deadline exists before native start and uses the shared timing", function()
		local native, run = native_opener()
		run()
		helpers.assert_eq(native.tasks[1].deadline_count_at_start, 1)
		helpers.assert_eq(native.timers[1].delay, require("core.timing.engine.timings").sec("ui", "desktop_open_timeout_ms"))
		native.tasks[1].finish(0)
		helpers.assert_true(native.timers[1].cancelled)
		helpers.assert_eq(native.callbacks[1].ok, true)
	end)

	native_case("timer admission reentry cannot start a retired owner's opener", function()
		local native, run = native_opener()
		native.timer_hook = function() native.current = false end
		run()
		helpers.assert_eq(native.tasks[1].started, false)
		native.tasks[1].finish(0)
		helpers.assert_eq(#native.callbacks, 0)
	end)

	native_case("a duplicate child terminal cannot acknowledge twice", function()
		local native, run = native_opener()
		run()
		native.tasks[1].finish(0)
		native.tasks[1].finish(23)
		helpers.assert_eq(#native.callbacks, 1)
		helpers.assert_eq(native.callbacks[1].ok, true)
	end)

	native_case("retained cleanup retries only a retired child and preserves its successor", function()
		local native, run = native_opener()
		native.terminate_refuse = true
		local first = run()
		first.cancel()
		helpers.assert_eq(native.tasks[1].stopped, 1)
		native.terminate_refuse = false
		run()
		helpers.assert_eq(native.tasks[1].stopped, 2)
		helpers.assert_eq(native.tasks[2].stopped, 0)
		native.tasks[2].finish(0)
		native.tasks[1].finish(23)
		helpers.assert_eq(#native.callbacks, 1)
	end)

	native_case("a timed-out reveal with pending retirement never opens the browser", function()
		local native, _, Report, calls, overrides = native_opener()
		local config = documents()
		local snapshot = { driver = "macos", sections = { versions = { ergopti_version = "2.4.0" } } }
		local doc = Share.document(snapshot, config.schema)
		overrides.reveal = nil
		Report.perform({ action = "report", text = doc.text }, { diagnostics_dir = "/synthetic/diagnostics" },
			config, {}, async_effects(overrides), snapshot, {
				current = function() return true end,
				complete = function(result) native.callbacks[#native.callbacks + 1] = result end,
			})
		native.timers[1].callback()
		helpers.assert_eq(#calls.open_url, 0, "pending cleanup is not a reveal terminal")
		helpers.assert_eq(native.callbacks[1].ok, false)
		native.tasks[1].finish(0)
		helpers.assert_eq(#calls.open_url, 0, "late retirement cannot revive a refused report")
	end)

	native_case("report waits for reveal terminal and preserves its warning-only refusal", function()
		local native, _, Report, calls, overrides = native_opener()
		local config = documents()
		local snapshot = { driver = "macos", sections = { versions = { ergopti_version = "2.4.0" } } }
		local doc = Share.document(snapshot, config.schema)
		overrides.reveal = nil
		Report.perform({ action = "report", text = doc.text }, { diagnostics_dir = "/synthetic/diagnostics" },
			config, {}, async_effects(overrides), snapshot, {
				current = function() return true end,
				complete = function(result) native.callbacks[#native.callbacks + 1] = result end,
			})
		helpers.assert_eq(#calls.copy, 1)
		helpers.assert_eq(#calls.save, 1)
		helpers.assert_eq(#calls.open_url, 0, "browser must wait for the exact reveal receipt")
		helpers.assert_eq(#native.callbacks, 0)
		native.tasks[1].finish(23)
		helpers.assert_eq(#calls.open_url, 1, "failed reveal retains the existing warning policy")
		helpers.assert_eq(native.callbacks[1].ok, true)
	end)

end)

helpers.describe("native opener fixture restoration", function()
	helpers.it("restores exact native modules and global state after an assertion throws", function()
		local saved, saved_hs = {}, rawget(_G, "hs")
		for _, name in ipairs(NATIVE_MODULES) do saved[name] = package.loaded[name] end
		local ok, detail = pcall(with_native_opener, function()
			native_opener()
			error("controlled native-opener assertion failure")
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(detail), "controlled native-opener assertion failure")
		for _, name in ipairs(NATIVE_MODULES) do
			helpers.assert_true(rawequal(package.loaded[name], saved[name]), "exact module restored after throw: " .. name)
		end
		helpers.assert_true(rawequal(rawget(_G, "hs"), saved_hs), "the prior native stub owner is restored")
	end)
end)

--- Decodes one percent-encoded query parameter of a URL.
--- @param url string
--- @param key string
--- @return string|nil
local function query_value(url, key)
	local raw = url:match("[?&]" .. key .. "=([^&]*)")
	if raw == nil then return nil end
	return (raw:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

--- The snapshot's paths section of the fixture.
--- @return table
local function paths()
	return {
		config_dir = HOME .. "/" .. AppDirs.config.macos_relative,
		logs_dir = LOGS,
		diagnostics_dir = LOGS .. "/diagnostics",
	}
end

local function host_snapshot(long)
	local snapshot = { schema_version = 2, driver = "macos", generated_at = "2026-09-24T10:00:00Z",
		sections = { versions = { ergopti_version = "2.4.0" }, system = { os = "macOS 15.1" },
			hardware = { arch = "arm64" }, issues = { recent = REPORT } },
		probes = { github_api = { state = "error", cleanup = "pending", ms = 1 } } }
	if long then
		snapshot.retired_probes = {}
		for index = 1, 300 do
			snapshot.retired_probes[index] = { probes = { github_api = { state = "timeout", cleanup = "unknown", ms = index } } }
		end
		-- The readable report counts the retired runs in one line: many changed
		-- settings are what makes it longer than the link
		snapshot.sections.configuration = { items = {} }
		for index = 1, 300 do
			snapshot.sections.configuration.items[index] = { setting = "gestures.swipe_" .. index, type = "text", value = "9" }
		end
	end
	return snapshot
end

local function approved_text(long)
	local config = documents()
	return Share.document(host_snapshot(long), config.schema,
		require("core.i18n.engine.i18n").get(config.schema.share_policy.notice_key)).text
end

--- Performs one action as the bridge does.
--- @param action table
--- @return table result, table calls
local function perform(action, adjust)
	local Report, calls, overrides = load_report()
	if adjust then adjust(overrides) end
	local context = Report.redaction_context(overrides)
	local snapshot = host_snapshot(type(action.text) == "string" and #action.text > documents().templates.max_url_bytes)
	if action.action == "copy" or action.action == "save" or action.action == "report" then
		local request = {}
		for key, value in pairs(action) do request[key] = value end
		request.text = approved_text(type(action.text) == "string" and #action.text > documents().templates.max_url_bytes)
		action = request
	end
	return completed_action(Report, action, paths(), documents(), context, overrides, snapshot), calls
end

helpers.describe("healthcheck page actions (report-bug-flow)", function()
	helpers.it("report copies, then opens the bug form with the whole report, all redacted (report-bug-flow)", function()
		local result, calls = perform({ action = "report", text = REPORT, fields = {
			version = "2.4.0", os = "macOS 15.1 (/Users/jdoe)", driver = "macos",
		} })
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(#calls.copy, 1)
		helpers.assert_eq(calls.copy[1], approved_text(false))
		helpers.assert_eq(result.path, calls.reveal[1], "the complete local attachment is returned")

		local url = calls.open_url[1]
		helpers.assert_eq(query_value(url, "os"), "macOS 15.1 (arm64)", "the real system name, version and architecture")
		local repo = documents().repository
		local prefix = "https://github.com/" .. repo.owner .. "/" .. repo.repo .. "/issues/new?template=bug_report.yml&version=2.4.0&driver=macOS&os=macOS%2015.1%20%28arm64%29&diagnostics="
		helpers.assert_eq(url:sub(1, #prefix), prefix, "the canonical bug URL: identity, then the compact report")
		local prefilled = query_value(url, "diagnostics")
		helpers.assert_eq(prefilled, Share.document(host_snapshot(false), documents().schema, "").fields.diagnostics,
			"the form receives the compact report, which fits the budget")
		helpers.assert_true(prefilled:find("# Ergoptia diagnostics", 1, true) == 1, "it is the report")
		helpers.assert_true(not prefilled:find("```json", 1, true), "the JSON block stays out of the URL")
		helpers.assert_eq(query_value(url, "driver"), "macOS", "the Driver dropdown option")
		helpers.assert_true(not url:find("jdoe", 1, true), "the URL carries no account name: " .. url)
		helpers.assert_true(not url:find("%2FUsers%2F", 1, true), "the URL carries no home folder: " .. url)
	end)

	-- The report used to be saved and revealed in Finder too: the reveal
	-- finished after the browser opened, so Finder took the focus from the
	-- form (report-focus)
	helpers.it("report saves its attachment and opens the browser last (report-focus)", function()
		local _, calls = perform({ action = "report", text = REPORT, fields = { driver = "macos" } })
		helpers.assert_eq(#calls.save, 1, "a report saves the complete local attachment")
		helpers.assert_eq(#calls.reveal, 1, "the attachment is revealed before the browser")
		helpers.assert_eq(#calls.open, 0, "a report opens no folder")
		helpers.assert_eq(calls.order, { "copy", "save", "reveal", "open_url" }, "the browser opens last, after the clipboard and local attachment")
	end)

	helpers.it("report cuts a long report in the URL and keeps it whole in the clipboard (report-bug-flow)", function()
		local long = REPORT .. string.rep("line of diagnostics é\n", 2000)
		local result, calls = perform({ action = "report", text = long, fields = { version = "2.4.0", driver = "macos" } })
		helpers.assert_eq(result.ok, true)
		local templates = documents().templates
		helpers.assert_eq(#calls.copy[1] > templates.max_url_bytes, true, "the fixture exceeds the URL budget")
		local url = calls.open_url[1]
		helpers.assert_true(#url <= templates.max_url_bytes, "the URL fits its budget")
		helpers.assert_eq(query_value(url, "version"), "2.4.0", "only validated host identity is prefilled")
		local prefilled = query_value(url, "diagnostics")
		local note = documents().schema.export_strings[documents().schema.share_policy.truncated_note_key]
		helpers.assert_true(prefilled ~= nil and prefilled:find("# Ergoptia diagnostics", 1, true) == 1, "the compact report prefills the form")
		helpers.assert_true(prefilled:sub(-#(documents().templates.truncation_marker .. "\n\n" .. note)) == documents().templates.truncation_marker .. "\n\n" .. note,
			"a cut report ends with the marker and the note saying where the complete report is")
		helpers.assert_true(not prefilled:find("```json", 1, true), "the JSON block stays out of the URL")
		helpers.assert_eq(calls.save[1].text, calls.copy[1], "the saved attachment preserves the whole report")
	end)

	-- GitHub refuses an issue body over 65,536 characters; the pasted report is
	-- bounded under it, at whole lines, and the saved file keeps everything
	helpers.it("report bounds a very large report on the clipboard and saves it whole (report-body-budget)", function()
		local snapshot = host_snapshot(false)
		snapshot.sections.configuration = { items = {} }
		for index = 1, 800 do
			snapshot.sections.configuration.items[index] = { setting = string.format("gestures.swipe_%04d", index),
				type = "text", value = "9" }
		end
		local text = Share.document(snapshot, documents().schema, "").text
		local Report, calls, overrides = load_report()
		local result = completed_action(Report, { action = "report", text = text, fields = { driver = "macos" } },
			paths(), documents(), Report.redaction_context(overrides), overrides, snapshot)
		local templates = documents().templates
		helpers.assert_true(#text > templates.full_report_max_bytes, "the fixture exceeds the pasted report budget")
		helpers.assert_eq(result.ok, true)
		local pasted = calls.copy[1]
		helpers.assert_true(#pasted <= templates.full_report_max_bytes, "the clipboard fits the bug form's body")
		local note = documents().schema.export_strings[documents().schema.share_policy.full_report_cut_note_key]
		local ending = templates.truncation_marker .. "\n\n" .. note
		helpers.assert_eq(pasted:sub(-#ending), ending, "a cut report says the complete one is in the saved file")
		local head = text:sub(1, text:find("\n```json\n", 1, true))
		helpers.assert_eq(pasted:sub(1, #head), head, "every readable line is kept before the JSON block goes")
		helpers.assert_true(not pasted:find("```json", 1, true), "an opened block it cannot hold is dropped whole")
		helpers.assert_eq(calls.save[1].text, text, "the saved attachment keeps the whole report")
	end)

	helpers.it("report stops before the browser when the clipboard refuses (report-bug-flow)", function()
		local result, calls = perform({ action = "report", text = REPORT, fields = { driver = "macos" } },
			function(overrides) overrides.copy = function() return false end end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(#calls.save, 0, "nothing is saved")
		helpers.assert_eq(#calls.open_url, 0, "the form never opens without its report")
	end)

	helpers.it("repeated report saves use the exclusive file owner without replacing the first", function()
		local previous_fs = package.loaded["core.fs.adapters.file_system"]
		local previous_attributes = hs.fs.attributes
		local files = {}
		package.loaded["core.fs.adapters.file_system"] = { create_if_absent = function(path, text)
			if files[path] ~= nil then return false, "exists" end
			files[path] = text
			return true, "created"
		end }
		hs.fs.attributes = function() return "directory" end
		local ok, first, second, first_bytes = pcall(function()
			local Report, _, overrides = load_report()
			hs.fs.attributes = function() return "directory" end
			overrides.save = nil
			local config, snapshot = documents(), host_snapshot(false)
			local document = Share.document(snapshot, config.schema, require("core.i18n.engine.i18n").get(config.schema.share_policy.notice_key))
			local action = { action = "save", text = document.text, name = document.name }
			local context = Report.redaction_context(overrides)
			local one = completed_action(Report, action, paths(), config, context, overrides, snapshot)
			if not one.path then return one, nil, nil end
			files[one.path] = files[one.path] .. "\nuser annotation\n"
			local two = completed_action(Report, action, paths(), config, context, overrides, snapshot)
			return one, two, files[one.path]
		end)
		package.loaded["core.fs.adapters.file_system"] = previous_fs
		hs.fs.attributes = previous_attributes
		helpers.assert_true(ok)
		helpers.assert_eq(first.ok, true, tostring(first.error))
		helpers.assert_eq(second.ok, true)
		helpers.assert_true(first.path ~= second.path)
		helpers.assert_true(first_bytes:find("user annotation", 1, true) ~= nil)
	end)

	for _, kind in ipairs({ "directory", "link" }) do
		helpers.it("skips a report name already occupied by a " .. kind, function()
			local Report, _, overrides = load_report()
			overrides.save = nil
			local previous_fs, previous_attributes, previous_link = package.loaded["core.fs.adapters.file_system"],
				hs.fs.attributes, hs.fs.symlinkAttributes
			local attempted = {}
			hs.fs.attributes = function() return "directory" end
			hs.fs.symlinkAttributes = function(path)
				if path == LOGS .. "/diagnostics/" .. NAME then return { mode = kind } end
				return nil
			end
			package.loaded["core.fs.adapters.file_system"] = { create_if_absent = function(path)
				attempted[#attempted + 1] = path
				if path == LOGS .. "/diagnostics/" .. NAME then return false, "error" end
				return true, "created"
			end }
			local ok, result = pcall(function()
				local config, snapshot = documents(), host_snapshot(false)
				local doc = Share.document(snapshot, config.schema, require("core.i18n.engine.i18n").get(config.schema.share_policy.notice_key))
				return completed_action(Report, { action = "save", text = doc.text, name = doc.name }, paths(),
					config, Report.redaction_context(overrides), overrides, snapshot)
			end)
			package.loaded["core.fs.adapters.file_system"] = previous_fs
			hs.fs.attributes, hs.fs.symlinkAttributes = previous_attributes, previous_link
			helpers.assert_true(ok)
			helpers.assert_eq(result.ok, true)
			helpers.assert_eq(#attempted, 1)
			helpers.assert_true(attempted[1] ~= LOGS .. "/diagnostics/" .. NAME)
		end)
	end

	helpers.it("save writes the redacted report under the diagnostics folder and reveals it", function()
		local result, calls = perform({ action = "save", text = REPORT, name = NAME })
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(#calls.copy, 0, "saving leaves the clipboard alone")
		helpers.assert_true(not calls.save[1].text:find(HOME, 1, true), "the file carries no home folder")
		helpers.assert_eq(calls.reveal[1], LOGS .. "/diagnostics/" .. NAME)
	end)

	helpers.it("open_path opens the folder the host collected, creating it first", function()
		local result, calls = perform({ action = "open_path", id = "diagnostics_dir" })
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(calls.make_dir, { LOGS .. "/diagnostics" })
		helpers.assert_eq(calls.open, { LOGS .. "/diagnostics" })
	end)

	helpers.it("open_path refuses a field the snapshot has no value for", function()
		local result, calls = perform({ action = "open_path", id = "crash_dir" })
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(#calls.open, 0)
	end)

	-- Today's errors file exists only once something went wrong today, so
	-- asking to open it earlier is no failure of the program. It was logged as
	-- an ERROR, which created that very file, counted as a session error and
	-- would raise the error dialog (open-missing-file)
	helpers.it("open_path on a file not created yet says so, without an error (open-missing-file)", function()
		local Report, calls, overrides = load_report()
		local logged = {}
		local Logger = package.loaded["core.logger.engine.logger"]
		Logger.error = function(_, message, ...) logged[#logged + 1] = string.format(message, ...) end
		Logger.warn = Logger.error
		overrides.exists = function() return false end
		local result = completed_action(Report, { action = "open_path", id = "errors_today" },
			{ errors_today = LOGS .. "/Ergoptia_errors_2026-09-24.log" }, documents(),
			Report.redaction_context(overrides), overrides)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(result.missing, true, "the page is told the file does not exist yet")
		helpers.assert_eq(#calls.open, 0)
		helpers.assert_eq(#calls.make_dir, 0, "a file is never created")
		helpers.assert_eq(logged, {}, "a file not created yet is neither an error nor a warning")
	end)

	helpers.it("open_settings opens the page the schema declares", function()
		local result, calls = perform({ action = "open_settings", id = "input_monitoring",
			url = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent" })
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(calls.open, { "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent" })
	end)

	helpers.it("refuses to redact without the home folder (report-bug-flow)", function()
		local Report, _, overrides = load_report()
		-- Nothing could remove the home folder, so every path under it would leak
		overrides.identity = function() return { user = "jdoe" } end
		local ok, err = pcall(Report.redaction_context, overrides)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "home folder")
	end)
end)

helpers.describe("healthcheck debug menu reports (report-bug-flow)", function()
	--- Runs Debug > Report a bug over a stubbed core and recorded effects.
	--- @param adjust function|nil Edits the recorded overrides.
	--- @return boolean|nil outcome, table calls, table probe
	local function menu_report_bug(adjust)
		local Report, calls, overrides = load_report()
		if adjust then adjust(overrides) end
		local probe = { window_opened = false }
		package.loaded["diagnostics.ui.healthcheck.core"] = {
			DRIVER = "macos",
			config = documents,
			show_window = function() probe.window_opened = true; return true end,
			run = function(opts)
				probe.run_opts = opts
				local snapshot = host_snapshot(false)
				snapshot.sections.paths = paths()
				return snapshot
			end,
		}
		local completed
		local ok, err = pcall(Report.report_bug, { state = probe }, async_effects(overrides),
			function(value) completed = value end)
		package.loaded["diagnostics.ui.healthcheck.core"] = nil
		helpers.assert_true(ok, tostring(err))
		return completed, calls, probe
	end

	-- The menu row only opened the diagnostics window and never reached GitHub
	-- (menu-report-bug).
	helpers.it("Report a bug copies, saves and opens the prefilled bug form (menu-report-bug)", function()
		local completed, calls, probe = menu_report_bug()
		helpers.assert_eq(completed, true)
		helpers.assert_eq(probe.window_opened, false, "the menu reports without the diagnostics window")
		helpers.assert_true(probe.run_opts.state == probe, "the menu state reaches the features section")
		helpers.assert_eq(calls.order, { "copy", "save", "reveal", "open_url" })
		helpers.assert_eq(calls.copy[1], approved_text(false), "the clipboard holds the approved report")
		helpers.assert_eq(calls.save[1].text, approved_text(false), "the attachment holds the same report")
		local repo = documents().repository
		local prefix = "https://github.com/" .. repo.owner .. "/" .. repo.repo
			.. "/issues/new?template=bug_report.yml&"
		helpers.assert_eq(calls.open_url[1]:sub(1, #prefix), prefix, "not a bare URL: the bug template is selected")
		helpers.assert_eq(query_value(calls.open_url[1], "version"), "2.4.0")
		helpers.assert_eq(query_value(calls.open_url[1], "os"), "macOS 15.1 (arm64)")
		helpers.assert_eq(query_value(calls.open_url[1], "driver"), "macOS", "the Driver dropdown option")
		helpers.assert_true(query_value(calls.open_url[1], "diagnostics") ~= nil, "the compact report prefills the form")
		helpers.assert_true(not calls.open_url[1]:find("jdoe", 1, true), "the URL carries no account name")
	end)

	helpers.it("Report a bug notifies instead of opening the form when the clipboard refuses (menu-report-bug)", function()
		local notified = {}
		local completed, calls = menu_report_bug(function(overrides)
			overrides.copy = function() return false end
			overrides.notify = function(_, _, kind) notified[#notified + 1] = kind; return true end
		end)
		helpers.assert_eq(completed, false)
		helpers.assert_eq(#calls.open_url, 0, "the browser must not open without the report")
		helpers.assert_eq(notified, { "error" })
	end)

	helpers.it("Suggest a feature opens the feature form with the version and the system", function()
		local Report, calls, overrides = load_report()
		package.loaded["diagnostics.ui.healthcheck.core"] = {
			DRIVER = "macos",
			config = documents,
			-- As the real collector does, the versions are the local_state
			-- probe's: a phase A snapshot alone has none (feature-version-unknown)
			run = function(opts)
				local versions = type(opts) == "table" and opts.local_state == true and { ergopti_version = "2.4.0" } or {}
				return { driver = "macos", sections = { versions = versions, system = { os = "macOS 15.1" } } }
			end,
		}
		local completed
		Report.suggest_feature(async_effects(overrides), function(ok) completed = ok end)
		helpers.assert_eq(completed, true)
		package.loaded["diagnostics.ui.healthcheck.core"] = nil
		local repo = documents().repository
		local prefix = "https://github.com/" .. repo.owner .. "/" .. repo.repo
			.. "/issues/new?template=feature_request.yml&"
		helpers.assert_eq(calls.open_url[1]:sub(1, #prefix), prefix)
		helpers.assert_contains(calls.open_url[1], "version=2.4.0")
		helpers.assert_contains(calls.open_url[1], "os=macOS%2015.1")
		helpers.assert_contains(calls.open_url[1], "version=2.4.0&driver=macOS&os=")
		helpers.assert_eq(#calls.copy, 0, "a feature request copies nothing")
	end)

	helpers.it("the field report issue carries the evidence line, the clipboard the redacted report", function()
		local Report, calls, overrides = load_report()
		package.loaded["diagnostics.ui.healthcheck.core"] = {
			DRIVER = "macos",
			config = documents,
			run = function(opts)
				local versions = type(opts) == "table" and opts.local_state == true and { ergopti_version = "2.4.0" } or {}
				return { driver = "macos", sections = { versions = versions, system = { os = "macOS 15.1" } } }
			end,
		}
		local line = "check=field_report verdict=fail request=app-20261124T120000Z pass=1 fail=1 not_run=1"
			.. " field_lease=pass key_accounting=fail"
		local home = overrides.identity().home
		local completed
		Report.report_field_run(line, "Field report\nSaved in: " .. home .. "/Library/fr", async_effects(overrides),
			function(ok) completed = ok end)
		local refused = pcall(Report.report_field_run, "Saved in " .. home, "x", async_effects(overrides), function() end)
		package.loaded["diagnostics.ui.healthcheck.core"] = nil
		helpers.assert_eq(completed, true)
		helpers.assert_true(not refused, "a line outside the evidence grammar never reaches a form")
		helpers.assert_true(not calls.copy[1]:find(home, 1, true), "the clipboard holds the redacted report")
		helpers.assert_contains(calls.copy[1], "Saved in: ")
		local repo = documents().repository
		local prefix = "https://github.com/" .. repo.owner .. "/" .. repo.repo .. "/issues/new?template=bug_report.yml&"
		helpers.assert_eq(calls.open_url[1]:sub(1, #prefix), prefix)
		helpers.assert_eq(query_value(calls.open_url[1], "diagnostics"), line, "the form carries the evidence line")
		helpers.assert_contains(calls.open_url[1], "driver=macOS")
		helpers.assert_true(not calls.open_url[1]:find(home, 1, true), "the URL carries no home folder")
	end)
end)


helpers.describe("closed diagnostic sharing corpus", function()
	helpers.it("excludes synthetic private fields on all driver snapshots", function()
		local corpus = shared_json("tests/corpus/healthcheck/share_vectors.json")
		local config = documents()
		for _, vector in ipairs(corpus.vectors) do
			local document = Share.document(vector.snapshot, config.schema,
				require("core.i18n.engine.i18n").get(config.schema.share_policy.notice_key))
			for _, canary in ipairs(vector.canaries) do
				helpers.assert_true(not document.text:find(canary, 1, true), vector.name)
			end
			local readable = document.text:match("^(.-)```json")
			for _, id in ipairs({ "versions", "hardware", "system", "input", "ai", "permissions", "issues" }) do
				assert(readable:find("## " .. config.schema.export_strings["healthcheck.section." .. id], 1, true), "readable section omitted")
			end
			-- One readable line per probe; the earlier runs are counted, their facts
			-- stay in the JSON block
			assert(readable:find("\nappleevent_transport: timeout (cleanup=pending, native_status=-1744, ms=99)\n", 1, true))
			assert(readable:find("\nretired_runs: " .. #document.snapshot.retired_probes .. "\n", 1, true))
			assert(not readable:find("| --- |", 1, true), "the readable report has no Markdown table")
			helpers.assert_eq(document.snapshot.probes.appleevent_transport.state, "timeout")
			helpers.assert_eq(document.snapshot.probes.appleevent_transport.cleanup, "pending")
			helpers.assert_eq(document.snapshot.probes.appleevent_transport.native_status, -1744)
		end
	end)
end)

helpers.describe("English attachment export boundaries", function()
	helpers.it("does not consult localized labels or copy free private fields", function()
		local config = documents()
		local doc = Share.document(host_snapshot(false), config.schema, "LOCALIZED-EXPORT-CANARY")
		helpers.assert_true(not doc.text:find("LOCALIZED-EXPORT-CANARY", 1, true))
		helpers.assert_contains(doc.text, config.schema.export_strings[config.schema.share_policy.notice_key])
		helpers.assert_true(not doc.text:find(HOME, 1, true))
	end)
	helpers.it("retains clipboard and refuses browser when attachment save fails", function()
		local result, calls = perform({ action = "report", text = REPORT, fields = {} },
			function(overrides) overrides.save = function() return nil, "inert write refusal" end end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(#calls.copy, 1)
		helpers.assert_eq(#calls.reveal, 0)
		helpers.assert_eq(#calls.open_url, 0)
	end)
	helpers.it("browser refusal never claims successful report after saving attachment", function()
		local result, calls = perform({ action = "report", text = REPORT, fields = {} },
			function(overrides) overrides.open_url = function() return false end end)
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(#calls.save, 1)
		helpers.assert_eq(calls.save[1].text, calls.copy[1])
	end)
end)

helpers.describe("default attachment completion", function()
	helpers.it("requires exclusive publication acknowledgement before reveal or browser", function()
		for _, admitted in ipairs({ true, false }) do
			local config, snapshot = documents(), host_snapshot(false)
			local doc = Share.document(snapshot, config.schema, "ignored")
			local Report, calls, overrides = load_report()
			overrides.save = nil
			local previous_fs, previous_attributes = package.loaded["core.fs.adapters.file_system"], hs.fs.attributes
			local writes = 0
			hs.fs.attributes = function() return "directory" end
			package.loaded["core.fs.adapters.file_system"] = { create_if_absent = function(_, text)
				writes = writes + 1
				assert(text == doc.text, "the complete approved text reaches the exclusive owner")
				return admitted, admitted and "created" or "error", "refused"
			end }
			local ok, err = xpcall(function()
				local result = completed_action(Report, { action = "report", text = doc.text, fields = {} },
					paths(), config, Report.redaction_context(overrides), overrides, snapshot)
				helpers.assert_eq(result.ok, admitted)
				helpers.assert_eq(writes, 1)
				helpers.assert_eq(#calls.reveal, admitted and 1 or 0)
				helpers.assert_eq(#calls.open_url, admitted and 1 or 0)
			end, debug.traceback)
			package.loaded["core.fs.adapters.file_system"] = previous_fs
			hs.fs.attributes = previous_attributes
			if not ok then error(err, 0) end
		end
	end)
end)

helpers.describe("stable-metadata report URL", function()
	helpers.it("stable-metadata report URL keeps complete output local and rejects page-derived query fields", function()
		local result, calls = perform({ action = "report", text = REPORT,
			fields = { diagnostics = "private query text", title = "PRIVATE_TITLE", description = "PRIVATE_DESCRIPTION", reproduction = "PRIVATE_REPRODUCTION", version = "9.9.9", os = "private host", driver = "foreign" } })
		helpers.assert_eq(result.ok, true)
		local repo = documents().repository
		local prefix = "https://github.com/" .. repo.owner .. "/" .. repo.repo .. "/issues/new?template=bug_report.yml&version=2.4.0&driver=macOS&os=macOS%2015.1%20%28arm64%29&diagnostics="
		helpers.assert_eq(calls.open_url[1]:sub(1, #prefix), prefix, "the page cannot change the identity")
		helpers.assert_true(query_value(calls.open_url[1], "diagnostics") ~= "private query text", "the host report replaces the page's text")
		helpers.assert_true(not calls.open_url[1]:find("PRIVATE", 1, true), "no page-derived text reaches the URL")
		for _, id in ipairs({ "title", "description", "reproduction", "architecture" }) do helpers.assert_nil(query_value(calls.open_url[1], id)) end
		helpers.assert_eq(calls.save[1].text, calls.copy[1])
		helpers.assert_eq(calls.copy[1], approved_text(false))
		helpers.assert_eq(calls.order, { "copy", "save", "reveal", "open_url" })
	end)
end)

helpers.describe("retained installed-page observations", function()
	helpers.it("keeps useful page outcomes without qualifying suites and refuses stale identity", function()
		local config = documents()
		local rows = {}
		for _, spec in ipairs(config.schema.diagnostic_checks.items) do
			rows[spec.id] = spec.reason and { state = "not_run", scope = spec.scope, reason = spec.reason }
				or { state = "ok", scope = spec.scope, ms = 3 }
		end
		local observed = assert(Share.page_checks(rows, config.schema))
		local snapshot = host_snapshot(false)
		snapshot.export_revision = 1
		local action = { page_check_observations = observed, generated_at = snapshot.generated_at, snapshot_revision = 2 }
		helpers.assert_eq(Share.capture_page_checks(snapshot, action), false)
		helpers.assert_eq(snapshot.page_check_observations, nil)
		action.snapshot_revision = 1
		helpers.assert_eq(Share.capture_page_checks(snapshot, action), true)
		local doc = Share.document(snapshot, config.schema, "PRIVATE_LOCALE")
		helpers.assert_contains(doc.text, "\"installed_page_reported\"")
		helpers.assert_contains(doc.text, "\npage.redaction: ")
		helpers.assert_eq(doc.snapshot.page_check_observations.results.driver_suites.state, "not_run")
		rows.redaction.text = "PRIVATE_TEXT"
		helpers.assert_eq(Share.page_checks(rows, config.schema), nil)
	end)
end)

helpers.describe("closed recent error facts", function()
	helpers.it("keeps observed technical failure codes and excludes every private message", function()
		local config = documents()
		local corpus = shared_json("tests/corpus/healthcheck/recent_error_fact_vectors.json")
		for _, vector in ipairs(corpus.vectors) do
			local original = Json.encode(vector.snapshot)
			local doc = Share.document(vector.snapshot, config.schema, "PRIVATE_LOCALE")
			helpers.assert_eq(doc.snapshot.sections.issues.recent_error_facts, vector.expected)
			for _, canary in ipairs(corpus.canaries) do
				helpers.assert_true(not doc.text:find(canary, 1, true), canary)
			end
			helpers.assert_contains(doc.text, vector.expected.events[1].code)
			helpers.assert_contains(doc.text, "log_observation_only")
			for _, action in ipairs({ "copy", "save", "report" }) do
				local Report, calls, overrides = load_report()
				local outcome = completed_action(Report, { action = action, text = doc.text, name = doc.name, fields = {} },
					paths(), config, Report.redaction_context(overrides), overrides, vector.snapshot)
				helpers.assert_eq(outcome.ok, true, "the real report sink receives the retained fact snapshot")
				if action ~= "save" then helpers.assert_eq(calls.copy[1], doc.text) end
				if action ~= "copy" then helpers.assert_eq(calls.save[1].text, doc.text) end
				for _, canary in ipairs(corpus.canaries) do
					-- The fixed public GitHub scheme is intentional; private identities remain forbidden.
					if canary ~= "https://" then
						for _, url in ipairs(calls.open_url) do helpers.assert_true(not url:find(canary, 1, true), canary) end
					end
				end
			end
			helpers.assert_eq(Json.encode(vector.snapshot), original)
		end
	end)
end)

helpers.describe("redaction context carries the configuration directory (config-dir-masking)", function()
	helpers.it("a hotstring pack name under the configuration directory never reaches a report (config-dir-masking)", function()
		local Report, _, overrides = load_report()
		local dir = HOME .. "/" .. AppDirs.config.macos_relative
		overrides.identity = function() return { home = HOME, user = "jdoe", config_dir = dir } end
		local context = Report.redaction_context(overrides)
		helpers.assert_eq(context.config_dir, dir)
		helpers.assert_eq(
			require("diagnostics.engine.reports.redact").apply("read '" .. dir .. "/hotstrings/my_pack/a.toml'", documents().redaction, context),
			"read '<config>/hotstrings/<name>/<name>'")
	end)
end)

--- Runs one action over the recorded effects to its explicit completion.
local function completed_action_for(Report, action, config, context, overrides, snapshot)
	return completed_action(Report, action, paths(), config, context, overrides, snapshot)
end

helpers.describe("opt-in day log in the report actions (day-log-host)", function()
	local DayLogHost = require("diagnostics.engine.healthcheck.day_log")
	local LOG_TEXT = "2026-09-24 09:00:00:001 [INFO] [A] opened /Users/jdoe/x\n2026-09-24 09:00:01:002 [INFO] [B] token=abcdefghijkl\n"
	local REDACTED = "2026-09-24 09:00:00:001 [INFO] [A] opened ~/x\n2026-09-24 09:00:01:002 [INFO] [B] token=<secret>\n"

	--- A host fixture: the report module over recorded effects, a snapshot and its documents.
	local function fixture()
		local Report, calls, overrides = load_report()
		local config = documents()
		config.day_log = shared_json("diagnostics/data/day_log.json")
		local snapshot = host_snapshot(false)
		local context = Report.redaction_context(overrides)
		local function run(action)
			return completed_action_for(Report, action, config, context, overrides, snapshot)
		end
		local function text(with_log)
			return Share.document(snapshot, config.schema, require("core.i18n.engine.i18n").get(config.schema.share_policy.notice_key),
				with_log).text
		end
		return { calls = calls, config = config, snapshot = snapshot, context = context, run = run, text = text }
	end

	local function read_log(text)
		return function() return { found = true, size = #text, text = text } end
	end

	helpers.it("collecting redacts the log, keeps its text away from the snapshot and records only the closed record (day-log-host)", function()
		local f = fixture()
		local reply = DayLogHost.prepare(f.snapshot, f.config, f.context, read_log(LOG_TEXT))
		helpers.assert_eq(reply.state, "ready")
		helpers.assert_eq(reply.lines, 2)
		helpers.assert_eq(reply.bytes, #REDACTED)
		helpers.assert_eq(f.snapshot.day_log_attachment, { included = true, bytes = #REDACTED, lines = 2 })
		helpers.assert_true(not Json.encode(f.snapshot):find("abcdefghijkl", 1, true), "the snapshot never holds the log")
		DayLogHost.discard(f.snapshot)
		helpers.assert_eq(f.snapshot.day_log_attachment, nil)
	end)

	helpers.it("a log over the cap, an empty one and a missing one are refused with their reason (day-log-host)", function()
		local f = fixture()
		f.config.day_log.max_bytes = 10
		helpers.assert_eq(DayLogHost.prepare(f.snapshot, f.config, f.context, read_log(LOG_TEXT)).state, "too_large")
		helpers.assert_eq(f.snapshot.day_log_attachment, nil)
		f.config.day_log.max_bytes = 4194304
		helpers.assert_eq(DayLogHost.prepare(f.snapshot, f.config, f.context, read_log("")).state, "empty")
		helpers.assert_eq(DayLogHost.prepare(f.snapshot, f.config, f.context,
			function() return { found = false, size = 0, text = "" } end).state, "missing")
	end)

	helpers.it("save writes the log first, then the report, and the report records the log (day-log-host)", function()
		local f = fixture()
		DayLogHost.prepare(f.snapshot, f.config, f.context, read_log(LOG_TEXT))
		local text = f.text(true)
		helpers.assert_true(text:find("\n" .. f.config.schema.export_strings["healthcheck.export.day_log"] .. ": yes (bytes=", 1, true) ~= nil,
			"the report records the attachment")
		local document = Share.document(f.snapshot, f.config.schema,
			require("core.i18n.engine.i18n").get(f.config.schema.share_policy.notice_key), true)
		local result = f.run({ action = "save", text = text, name = document.name, day_log = true })
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(#f.calls.save, 2)
		helpers.assert_eq(f.calls.save[1].name, "ergopti-day-log-macos-2026-09-24T10_00_00Z.log")
		helpers.assert_eq(f.calls.save[1].text, REDACTED)
		helpers.assert_eq(f.calls.save[2].name, document.name)
		helpers.assert_eq(f.calls.save[2].text, text)
	end)

	helpers.it("without the flag nothing about the log is saved or recorded, even when it was prepared (day-log-host)", function()
		local f = fixture()
		DayLogHost.prepare(f.snapshot, f.config, f.context, read_log(LOG_TEXT))
		local text = f.text(false)
		helpers.assert_true(not text:find("day_log_attachment", 1, true), "the report omits the record")
		local result = f.run({ action = "save", text = text, name = "x" })
		helpers.assert_eq(result.ok, true)
		helpers.assert_eq(#f.calls.save, 1)
	end)

	helpers.it("copy never carries the log and an unprepared log is refused before any file is written (day-log-host)", function()
		local f = fixture()
		DayLogHost.prepare(f.snapshot, f.config, f.context, read_log(LOG_TEXT))
		helpers.assert_eq(f.run({ action = "copy", text = f.text(true), day_log = true }).ok, false)
		helpers.assert_eq(#f.calls.copy, 0)
		local g = fixture()
		helpers.assert_eq(g.run({ action = "report", text = g.text(false), fields = {}, day_log = true }).ok, false)
		helpers.assert_eq(#g.calls.save, 0)
		helpers.assert_eq(#g.calls.copy, 0)
	end)

	helpers.it("a collection prepared for another snapshot is never saved (day-log-host)", function()
		local f = fixture()
		DayLogHost.prepare(f.snapshot, f.config, f.context, read_log(LOG_TEXT))
		local other = host_snapshot(false)
		other.day_log_attachment = { included = true, bytes = #REDACTED, lines = 2 }
		helpers.assert_true(not pcall(DayLogHost.file, other, f.config, { driver = "macos" }),
			"the file of an unprepared snapshot is refused")
	end)

	helpers.it("reading the file distinguishes missing, unreadable, too large and read (day-log-host)", function()
		local function fake(size, content)
			return function()
				local handle = {}
				function handle:seek(whence, offset)
					if whence == "end" then return size end
					return offset or 0
				end
				function handle:read() return content end
				function handle:close() return true end
				return handle
			end
		end
		helpers.assert_eq(DayLogHost.read_file("x", 100, function() return nil, "No such file", 2 end).found, false)
		helpers.assert_true(not pcall(DayLogHost.read_file, "x", 100, function() return nil, "Permission denied", 13 end),
			"an unreadable file is an error, not a missing one")
		local big = DayLogHost.read_file("x", 5, fake(6, "abcdef"))
		helpers.assert_eq({ big.found, big.size, big.text }, { true, 6, "" })
		local ok = DayLogHost.read_file("x", 100, fake(3, "abc"))
		helpers.assert_eq({ ok.found, ok.size, ok.text }, { true, 3, "abc" })
		helpers.assert_true(not pcall(DayLogHost.read_file, "x", 100, fake(5, "abc")), "a short read is an error")
	end)
end)
