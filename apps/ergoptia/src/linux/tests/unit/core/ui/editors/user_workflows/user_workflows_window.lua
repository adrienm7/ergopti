--- tests/unit/core/ui/editors/user_workflows/user_workflows_window.lua

--- ==============================================================================
--- MODULE: User Workflows Window Fixture (Linux)
--- DESCRIPTION:
--- The workflow editor's bridge over the real editor host and the real workflow
--- owner, with a config folder in memory. The page side is played as WebKitGTK
--- does it: a message arrives as the JSON text the page posts, with the epoch of
--- its window, and a push is read back from the script the window evaluates.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local OwnerContract = require("tests.lua.workflows.workflow_owner_contract")
local Paths = require("core.fs.engine.paths")

local M = {}

M.FILE = "/cfg/workflows.json"

--- @param relative string A path under _shared/.
--- @return table
local function shared_json(relative)
	local file = assert(io.open(Paths.shared(relative), "rb"))
	local text = file:read("*a")
	file:close()
	return assert(Json.decode(text))
end

--- The real workflow owner over a config folder in memory.
--- @return table owner
--- @return table world { files, … }
function M.owner()
	return OwnerContract.harness(shared_json("shortcuts/data/workflows/steps.json"),
		shared_json("shortcuts/data/actions/send_keys.json"), {})
end

--- The JSON of a workflows document, one workflow for each id.
--- @param ... string Workflow ids.
--- @return string
function M.document(...)
	local workflows = {}
	for index, id in ipairs({ ... }) do
		workflows[index] = '{"id":"' .. id .. '","name":"' .. id .. '","origin":"local","steps":[]}'
	end
	return '{"schema_version":1,"workflows":[' .. table.concat(workflows, ",") .. "]}"
end

--- The window manager's double: one window at a time, told apart by its epoch.
local function manager_double(window)
	return {
		current_epoch = function(app)
			window.asked_epoch_of = app
			return window.epoch
		end,
		show = function(app)
			window.shown[#window.shown + 1] = app
			if window.show_result == false then return false end
			if not window.epoch then
				window.last_epoch = window.last_epoch + 1
				window.epoch = window.last_epoch
			end
			return window.show_result
		end,
		hide = function(app)
			window.hidden[#window.hidden + 1] = app
			window.closed_by_user()
			return true
		end,
		eval_js = function(app, script)
			window.scripts[#window.scripts + 1] = { app = app, script = script }
			return true
		end,
	}
end

--- The gesture catalogue's double: two actions run, one does not.
local function gestures_double()
	local kinds = { open_url = "address" }
	return {
		get_action_names = function() return { "select_all", "broken", "open_url" } end,
		is_runnable = function(id) return id ~= "broken" end,
		get_action_parameter_spec = function(id) return kinds[id] end,
	}
end

--- The ports of one window; the case reads what it did from the same table.
local function new_window()
	local window = { epoch = nil, last_epoch = 0, shown = {}, hidden = {}, scripts = {}, commands = {}, disk = {},
		show_result = true, logger = helpers.make_logger_stub(), logged = {} }
	for _, level in ipairs({ "info", "warn", "error" }) do
		window.logger[level] = function(source, format, ...)
			window.logged[#window.logged + 1] = level .. " " .. source .. " " .. string.format(format, ...)
		end
	end
	window.owner, window.world = M.owner()
	window.workflows = { owner = function() return window.owner end }
	-- The daemon's own module; a window handed other workflows never asks it for its owner.
	window.daemon_workflows = {
		owner = function()
			window.asked_daemon = true
			return window.owner
		end,
		abort_all = function() return window.owner.abort_all() end,
	}
	window.state = {
		webview_manager = manager_double(window), gestures = gestures_double(), workflows = window.workflows,
		i18n = { get = function(key) return "<" .. key .. ">" end },
		shell = {
			quote = function(value) return "'" .. value .. "'" end,
			exec_checked = function(command)
				window.commands[#window.commands + 1] = command
				return window.picked ~= nil, window.picked and window.picked .. "\n" or ""
			end,
		},
		modal = function(run) return run() end,
		file_system = {
			read_with_status = function(path)
				if window.unreadable == path then return window.disk[path], "error" end
				return window.disk[path], window.disk[path] and "ok" or "absent"
			end,
			write = function(path, text)
				if window.disk_full then return false end
				window.disk[path] = text
				return true
			end,
		},
	}
	return window
end

--- Adds what a user and the page do in the window.
local function add_gestures(window, bridge)
	--- Posts one message of the page, as the text it sends.
	function window.post(text, epoch)
		return bridge.on_message(text, window.state, { app_name = "user_workflows", epoch = epoch or window.epoch })
	end
	--- Closes the window as the manager does it, whoever asked.
	function window.closed_by_user()
		local epoch = window.epoch
		window.epoch = nil
		if bridge.on_window_closed then bridge.on_window_closed(epoch) end
	end
	--- The payloads the page received for one of its functions.
	function window.received(name)
		local found = {}
		for _, push in ipairs(window.scripts) do
			local called, payload = push.script:match("^if%(window%.([%a]+)%) window%.[%a]+%((.*)%)$")
			if called == name then found[#found + 1] = Json.decode(payload) end
		end
		return found
	end
	--- Whether a line of the log holds a text.
	function window.has_logged(text)
		for _, line in ipairs(window.logged) do if line:find(text, 1, true) then return true end end
		return false
	end
end

--- Runs one case over a fresh bridge, then puts every module back.
--- @param run function (bridge, window)
--- @param modules table|nil Module name -> double, for the services the window opens itself.
function M.with_window(run, modules)
	local window = new_window()
	local doubles = { ["core.logger.engine.shim"] = window.logger, ["shortcuts.engine.workflows"] = window.daemon_workflows }
	for name, double in pairs(modules or {}) do doubles[name] = double end
	local names = { "shortcuts.ui.user_workflows_bridge", "shortcuts.engine.workflows.editor_host" }
	for name in pairs(doubles) do names[#names + 1] = name end
	local saved = {}
	for _, name in ipairs(names) do
		saved[name] = package.loaded[name]
		package.loaded[name] = doubles[name]
	end
	local ok, failure = xpcall(function()
		local bridge = require("shortcuts.ui.user_workflows_bridge")
		add_gestures(window, bridge)
		run(bridge, window)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

return M
