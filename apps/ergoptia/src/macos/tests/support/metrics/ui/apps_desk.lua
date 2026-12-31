--- tests/support/metrics/ui/apps_desk.lua

--- ==============================================================================
--- MODULE: Apps Dashboard Desk
--- DESCRIPTION:
--- Runs the real application time dashboard over a controllable desk: timers
--- fire when the scenario says, the page answers each script, choosers and
--- prompts are answered by hand, and the category file and disk cache live in
--- memory. A scenario reads back what the user would see.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

local CONFIG_DIR = "/virtual/config/"
local CACHE_MARK = "ergopti_metrics_apps_cache"
M.DAY = "2026-09-01"

local OWNERS = {
	"hs", "tests.stubs.hs", "hs.fs", "hs.json", "metrics.ui.metrics_apps",
	"core.ui.ui.builder", "core.logger.engine.logger", "core.ui.engine.dialog_util",
	"core.fs.adapters.file_system", "settings.engine.paths", "core.events.timer_scheduler",
	"metrics.engine.journal.log_manager", "metrics.engine.reader.sqlite_reader",
	"metrics.engine.context_tracker", "apps.engine.picker", "core.ui.adapters.webview_result",
	"platform.focus.running_application", "core.ui.adapters.own_window", "core.fs.engine.native_path",
	"metrics.engine", "metrics.ui.menu.stored_minutes",
}

--- Records every log line with its level, formatted as the file would hold it.
local function install_logger(desk)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "success" }) do
		desk.logs[level] = {}
		logger[level] = function(_, template, ...)
			if desk.on_log then desk.on_log(level, template) end
			local lines = desk.logs[level]
			lines[#lines + 1] = string.format(template, ...)
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
end

--- A scheduler whose timers fire only when the scenario runs them.
local function install_scheduler(desk)
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, fn)
			local handle = { timer = {} }
			local entry = { delay = delay, fn = fn, handle = handle }
			if desk.on_after then
				local answer = table.pack(desk.on_after(entry))
				if answer.n > 0 then return table.unpack(answer, 1, answer.n) end
			end
			desk.timers[#desk.timers + 1] = entry
			return handle, true
		end,
		cancel = function(handle)
			if desk.cancel_refused then return false end
			handle.timer = nil
			return true
		end,
	}
end

--- The daily goal, as the menu's preferences hold it.
local function install_goal(desk)
	desk.goal = 120
	package.loaded["metrics.engine"] = { minutes = function(leaf)
		helpers.assert_eq(leaf, "goal_minutes")
		return desk.goal
	end }
	package.loaded["metrics.ui.menu.stored_minutes"] = { store = function(_, leaf, minutes)
		helpers.assert_eq(leaf, "goal_minutes")
		if desk.goal_refused then return false end
		desk.goal = minutes
		return true
	end }
end

--- The category file and the disk cache, held in memory.
local function install_files(desk)
	package.loaded["settings.engine.paths"] = { get_config_dir = function() return desk.config_dir end }
	package.loaded["core.fs.adapters.file_system"] = {
		read_with_status = function(path, on_error)
			if desk.on_read then desk.on_read(path, on_error) end
			local content = desk.categories
			if path:find(CACHE_MARK, 1, true) then content = desk.cache end
			if content == nil then return nil, "absent" end
			return content, "ok"
		end,
		write_if_unchanged = function(_, payload)
			if desk.write_refused then return false end
			desk.category_writes = desk.category_writes + 1
			desk.categories = payload
			return true
		end,
	}
end

--- The dialogs: prompts take the scripted answers in order.
local function install_dialogs(desk)
	package.loaded["core.ui.engine.dialog_util"] = {
		text_prompt = function(title, prompt, default, ok, cancel)
			desk.prompts[#desk.prompts + 1] = { title = title, prompt = prompt, default = default }
			local answer = table.remove(desk.answers, 1) or { cancel = true }
			if answer.during then answer.during(desk) end
			if answer.cancel then return cancel, default end
			return ok, answer.text
		end,
		block_alert = function(title, message)
			desk.alerts[#desk.alerts + 1] = { title = title, message = message }
		end,
	}
end

--- The native window and its page.
local function install_builder(desk)
	package.loaded["core.ui.ui.builder"] = {
		get_app_geometry = function() return { width = 640, height = 480 } end,
		force_focus = function() desk.focus_requests = desk.focus_requests + 1; return true end,
		show_webview = function(options)
			local view = { options = options, deleted = 0 }
			function view:show()
				if desk.show_raises then error("show refused") end
				return self
			end
			function view:hswindow() return desk.native_window end
			function view:delete()
				if desk.delete_refused then error("native deletion refused") end
				self.deleted = self.deleted + 1
				options.on_close()
			end
			function view:evaluateJavaScript(code, done)
				if desk.evaluate then return desk.evaluate(self, code, done) end
				desk.evaluations[#desk.evaluations + 1] = { code = code, done = done }
				return self
			end
			desk.views[#desk.views + 1] = view
			if desk.during_create then desk.during_create(options) end
			return view
		end,
	}
end

--- The store: the log manager, the reader, the open interval and the picker.
local function install_store(desk)
	package.loaded["metrics.engine.journal.log_manager"] = {
		on_ingest_done = function(listener)
			if desk.subscribe then return desk.subscribe(listener) end
			desk.ingest = listener
			desk.subscriptions = desk.subscriptions + 1
			return true
		end,
		get_sqlite_path = function() return "/virtual/db.sqlite" end,
		get_db_rev = function() return desk.revision end,
	}
	package.loaded["metrics.engine.reader.sqlite_reader"] = {
		read_manifest = function()
			desk.manifest_reads = desk.manifest_reads + 1
			return desk.manifest, desk.complete
		end,
	}
	package.loaded["metrics.engine.context_tracker"] = desk.tracker or {
		is_initialized = function() return true end,
		get_active_app_snapshot = function() return desk.open_interval end,
	}
	package.loaded["apps.engine.picker"] = {
		discover_apps = function(done) desk.discovery = done end,
	}
end

local function install_chooser(desk)
	return {
		new = function(on_choice)
			if desk.chooser_factory then return desk.chooser_factory(on_choice) end
			local chooser = { on_choice = on_choice, deleted = 0 }
			function chooser:placeholderText(value) self.placeholder = value; return self end
			function chooser:choices(value) self.items = value; return self end
			function chooser:searchSubText() return self end
			function chooser:show()
				if desk.chooser_show_raises then error("cannot present") end
				return self
			end
			function chooser:delete()
				if desk.chooser_delete_refused then error("cannot delete") end
				self.deleted = self.deleted + 1
			end
			desk.choosers[#desk.choosers + 1] = chooser
			return chooser
		end,
	}
end

--- Running applications: desk.icons maps a name to the data URL of its icon.
local function hs_overrides(desk)
	return {
		fs = {
			dir = function()
				if desk.assets_missing then return nil end
				return function() end, {}
			end,
			attributes = function()
				if desk.store_missing then return nil end
				return { mode = "file" }
			end,
		},
		chooser = install_chooser(desk),
		focus = function() end,
		screen = { mainScreen = function()
			return { frame = function() return { x = 0, y = 0, w = 1400, h = 900 } end }
		end },
		window = { focusedWindow = function() return desk.focused_window end },
		application = { runningApplications = function()
			local apps = {}
			for name in pairs(desk.icons) do
				apps[#apps + 1] = {
					name = function() desk.icon_lookups = desk.icon_lookups + 1; return name end,
					kind = function() return 1 end,
					bundleID = function() return name end,
				}
			end
			return apps
		end },
		image = { imageFromAppBundle = function(name)
			return { setSize = function() end, encodeAsURLString = function()
				if type(desk.icons[name]) == "function" then return desk.icons[name]() end
				return desk.icons[name] or nil
			end }
		end },
		webview = { usercontent = { new = function()
			if desk.usercontent then return desk.usercontent() end
			return { setCallback = function(self, receiver)
				if desk.on_set_callback then desk.on_set_callback(receiver) end
				desk.bridge = receiver or desk.bridge
				if receiver == nil then desk.released = desk.released + 1 end
				return self
			end }
		end } },
	}
end

--- A fresh desk holding one day of history for one application.
local function new_desk()
	return {
		config_dir = CONFIG_DIR, categories = '{"Code":{"score":1,"type":"Work"}}', cache = nil,
		category_writes = 0, cache_writes = {}, timers = {}, evaluations = {}, views = {}, choosers = {},
		prompts = {}, answers = {}, alerts = {}, logs = {}, icons = {}, icon_lookups = 0,
		revision = 1, complete = true, manifest_reads = 0, subscriptions = 0, released = 0,
		focus_requests = 0, manifest = { [M.DAY] = { Code = { app_time_ms = 1000 } } },
	}
end

--- Captures the disk cache the dashboard writes, leaving other files alone.
local function intercept_cache_writes(desk, original_open)
	return function(path, mode)
		if not tostring(path):find(CACHE_MARK, 1, true) then return original_open(path, mode) end
		local file = {}
		function file:write(body)
			if desk.cache_write then return desk.cache_write(self, body) end
			desk.cache_writes[#desk.cache_writes + 1] = body
			return self
		end
		function file:close() return true end
		return file
	end
end

--- Runs every timer pending now; timers they arm wait for the next turn.
local function turn(desk)
	local pending = desk.timers
	desk.timers = {}
	for _, entry in ipairs(pending) do
		entry.handle.timer = nil
		entry.fn()
	end
	return #pending
end

--- Answers each pending script as a ready page would.
local function answer(desk)
	local answered = 0
	while desk.answered < #desk.evaluations do
		desk.answered = desk.answered + 1
		local evaluation = desk.evaluations[desk.answered]
		local result = true
		if desk.page then
			result = desk.page(evaluation.code)
		elseif evaluation.code:sub(1, 7) == "typeof " then
			result = "function"
		end
		evaluation.done(result)
		answered = answered + 1
	end
	return answered
end

local function attach_controls(desk)
	desk.answered = 0
	desk.turn = function() return turn(desk) end
	desk.answer = function() return answer(desk) end
	--- Runs timers and page answers until nothing is left to do.
	desk.settle = function()
		for _ = 1, 500 do
			if turn(desk) + answer(desk) == 0 then return end
		end
		error("the desk never settled", 2)
	end
	desk.send = function(body) desk.bridge({ body = body }) end
	desk.choose = function(choice, index) desk.choosers[index or #desk.choosers].on_choice(choice) end
	desk.view = function() return desk.views[#desk.views] end
end

--- Loads the dashboard over a fresh desk, without opening it.
--- @param scenario function Receives the module and the desk.
--- @param spec table|nil Fields laid over the desk before loading.
function M.load(scenario, spec)
	return helpers.with_stub_scope(OWNERS, function()
		local desk = new_desk()
		for key, value in pairs(spec or {}) do desk[key] = value end
		attach_controls(desk)
		local original_open = io.open
		io.open = intercept_cache_writes(desk, original_open)
		local ok, err = xpcall(function()
			install_logger(desk)
			install_scheduler(desk)
			install_files(desk)
			install_dialogs(desk)
			install_builder(desk)
			install_store(desk)
			local module = helpers.load_with_stubs("metrics.ui.metrics_apps", hs_overrides(desk))
			-- The dashboard asks for these two at the time it needs them.
			install_goal(desk)
			scenario(module, desk)
		end, debug.traceback)
		io.open = original_open
		if not ok then error(err, 0) end
	end)
end

--- Opens the dashboard over a fresh desk and runs the scenario.
function M.open(scenario, spec)
	return M.load(function(module, desk)
		helpers.assert_eq(module.show(), true, "the dashboard opens")
		scenario(module, desk)
	end, spec)
end

--- Reads the JSON.parse arguments of one script.
local function parsed_arguments(code)
	local values, from = {}, 1
	while true do
		local start = code:find('JSON.parse("', from, true)
		if not start then return values end
		local open = start + #"JSON.parse("
		local cursor = open + 1
		while code:sub(cursor, cursor) ~= '"' do
			cursor = cursor + (code:sub(cursor, cursor) == "\\" and 2 or 1)
		end
		values[#values + 1] = Json.decode(Json.decode(code:sub(open, cursor)))
		from = cursor + 1
	end
end

--- Every data publication the page received, oldest first.
--- @return table[] publications { manifest, categories, icons, code }.
function M.publications(desk)
	local out = {}
	for _, evaluation in ipairs(desk.evaluations) do
		if evaluation.code:find("window.publishMetricsAppsData(", 1, true) == 1 then
			local values = parsed_arguments(evaluation.code)
			out[#out + 1] = { manifest = values[1], categories = values[2], icons = values[3], code = evaluation.code }
		end
	end
	return out
end

--- The category maps pushed to the page after an edit.
function M.category_pushes(desk)
	local out = {}
	for _, evaluation in ipairs(desk.evaluations) do
		if evaluation.code:find("window.publishMetricsAppsCategories(", 1, true) == 1 then
			out[#out + 1] = parsed_arguments(evaluation.code)[1]
		end
	end
	return out
end

--- Whether one line of a level holds the given text.
function M.logged(desk, level, text)
	for _, line in ipairs(desk.logs[level]) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

return M
