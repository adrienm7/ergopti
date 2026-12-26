--- tests/support/gestures/mac_host.lua

--- ==============================================================================
--- MODULE: Modeled Mac For The System Actions
--- DESCRIPTION:
--- Runs the real gestures.engine.system_actions over a Mac kept in a table. Its
--- six programs (osascript, open, kill, chmod, xattr, pmset) read their arguments
--- as the real ones do and change the table, so a test states what became of the
--- user's windows, files, disks and microphone, and what the log and the notices
--- said when an action was refused.
---
--- FEATURES & RATIONALE:
--- 1. A command runs when mac.settle() lets it, like the asynchronous process it
---    is; a pause can come first.
--- 2. An unknown program does not start and an unknown argument fails, so a wrong
---    path or option never looks like a success.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppleScript = require("tests.support.gestures.applescript_model")

local M = {}

M.OWN_BUNDLE = "fr.ergopti.ergoptia"
M.NEW_FILE_NAME = "Untitled note"

local OWNED = {
	"gestures.engine.system_actions", "gestures.engine.actions_aux_owner", "clipboard.adapters.clipboard",
	"shortcuts.adapters.mouse_control", "core.fs.adapters.file_system", "onboarding.adapters.tcc_grant",
	"platform.focus.window_info", "core.ui.engine.notifications", "core.i18n.engine.i18n",
	"core.logger.engine.logger",
}





-- ===========================
-- ===========================
-- ======= 1/ Programs =======
-- ===========================
-- ===========================

local PROGRAMS = {}

PROGRAMS["/usr/bin/osascript"] = function(mac, args)
	local recompilable = args[1] == "-ss"
	local at = recompilable and 2 or 1
	if args[at] ~= "-e" or #args ~= at + 1 then return false, "", "usage: osascript" end
	local ok, answer = AppleScript.run(mac, args[at + 1], recompilable)
	return ok, ok and answer or "", ok and "" or answer
end

PROGRAMS["/usr/bin/pmset"] = function(mac, args)
	if args[1] ~= "displaysleepnow" or #args ~= 1 then return false, "", "usage: pmset" end
	mac.displays = "asleep"
	return true, "", ""
end

PROGRAMS["/bin/kill"] = function(mac, args)
	if args[1] ~= "-KILL" or #args ~= 2 then return false, "", "usage: kill" end
	for index, process in ipairs(mac.processes) do
		if tostring(process.pid) == args[2] then
			table.remove(mac.processes, index)
			return true, "", ""
		end
	end
	return false, "", "No such process"
end

PROGRAMS["/usr/bin/open"] = function(mac, args)
	local option = args[1]
	if option ~= "-a" and option ~= "-b" and option ~= "-R" or not args[2] or args[2] == "" then
		return false, "", "usage: open"
	end
	mac.opened[#mac.opened + 1] = table.concat(args, " ")
	return true, "", ""
end

--- Changes every file named after the first `fixed` arguments.
local function change_files(mac, args, fixed, change)
	for index = fixed + 1, #args do
		local file = mac.files[args[index]]
		if not file then return false, "", args[index] .. ": No such file or directory" end
		change(file)
	end
	return true, "", ""
end

PROGRAMS["/bin/chmod"] = function(mac, args)
	if args[1] ~= "+x" or #args < 2 then return false, "", "usage: chmod" end
	return change_files(mac, args, 1, function(file) file.executable = true end)
end

PROGRAMS["/usr/bin/xattr"] = function(mac, args)
	if args[1] ~= "-r" or args[2] ~= "-d" or #args < 4 then return false, "", "usage: xattr" end
	return change_files(mac, args, 3, function(file) file[args[3]] = nil end)
end





-- ==========================
-- ==========================
-- ======= 2/ Doubles =======
-- ==========================
-- ==========================

--- The owner of the asynchronous processes.
local function process_owner(mac)
	return {
		register_pause_listener = function(id, listener)
			assert(type(id) == "string" and id ~= "", "a pause listener needs an identity")
			mac.pause = listener
		end,
		has_pending = function(parent) return mac.unsettled[parent] == true end,
		run = function(executable, args, label, callback, parent)
			mac.asked[#mac.asked + 1] = { label = label, parent = parent }
			if not PROGRAMS[executable] or mac.refuse_start then return false end
			mac.waiting[#mac.waiting + 1] = function()
				if mac.answers then return callback(table.unpack(table.remove(mac.answers, 1), 1, 3)) end
				callback(PROGRAMS[executable](mac, args))
			end
			return true
		end,
	}
end

--- The logger double: every line kept as text with its level.
local function logger(mac)
	local Logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
		Logger[level] = function(source, format, ...)
			mac.log[#mac.log + 1] = { source = source, level = level, text = string.format(format, ...) }
		end
	end
	return Logger
end

--- Installs every double of a Mac.
local function install(mac)
	package.loaded["core.logger.engine.logger"] = logger(mac)
	package.loaded["core.i18n.engine.i18n"] = { get = function(key)
		return key == "system_actions.new_text_file_name" and M.NEW_FILE_NAME or key
	end }
	package.loaded["core.ui.engine.notifications"] = { notify = function(message, body, kind)
		assert(kind == "info" and body == nil, "these notices only inform")
		if mac.refuse_notices then return mac.refuse_notices, "notices are off" end
		mac.notices[#mac.notices + 1] = message
		return true
	end }
	package.loaded["gestures.engine.actions_aux_owner"] = process_owner(mac)
	package.loaded["clipboard.adapters.clipboard"] = { restore = function(saved)
		if mac.refuse_clipboard then return false end
		mac.clipboard = saved
		return true
	end }
	package.loaded["shortcuts.adapters.mouse_control"] = {
		screen_frame_under_cursor = function() return mac.screen end,
		setPos = function(x, y)
			if mac.refuse_pointer then return false end
			mac.pointer = { x = x, y = y }
			return true
		end,
	}
	package.loaded["core.fs.adapters.file_system"] = { create_if_absent = function(path, content)
		mac.tried = mac.tried + 1
		if mac.refuse_files then return false, "error", mac.refuse_files end
		if mac.files[path] then return false, "exists" end
		mac.files[path] = { content = content }
		return true, "created"
	end }
	package.loaded["onboarding.adapters.tcc_grant"] = { bundle_id = function()
		if mac.nameless then return nil, mac.nameless end
		return M.OWN_BUNDLE
	end }
	package.loaded["platform.focus.window_info"] = { application_bundle_id = function(pid)
		for _, process in ipairs(mac.processes) do
			if process.pid == pid then return process.bundle_id end
		end
	end }
end

--- Adds the reads and moves of a test to a Mac.
local function add_reads(mac)
	--- Lets every waiting command run, those they start included.
	function mac.settle()
		while #mac.waiting > 0 do table.remove(mac.waiting, 1)() end
	end
	--- The texts logged at one level.
	function mac.lines(level)
		local texts = {}
		for _, line in ipairs(mac.log) do
			if line.level == level then texts[#texts + 1] = line.text end
		end
		return texts
	end
	--- The only line of a level, which must name every given word.
	function mac.says(level, ...)
		local lines = mac.lines(level)
		helpers.assert_eq(#lines, 1, "one " .. level .. " line, not " .. table.concat(lines, " | "))
		for _, word in ipairs({ ... }) do helpers.assert_contains(lines[1], word) end
	end
	--- Whether an application still runs.
	function mac.runs(bundle_id)
		for _, process in ipairs(mac.processes) do
			if process.bundle_id == bundle_id then return true end
		end
		return false
	end
	--- Brings one application to the front, starting it when it does not run.
	function mac.bring_front(pid, bundle_id)
		for _, process in ipairs(mac.processes) do process.frontmost = false end
		table.insert(mac.processes, { pid = pid, bundle_id = bundle_id, frontmost = true, visible = true, windows = {} })
	end
end

--- Runs `body` with a fresh system actions module on a Mac.
--- @param body function fn(System, mac)
--- @param state table|nil What this Mac starts with, over an empty one.
function M.run(body, state)
	local mac = {
		processes = {}, disks = {}, selection = {}, folder = "/Users/ana/Desktop/", input_volume = 70,
		dark = false, trash = { "old.txt" }, displays = "awake", opened = {}, files = {}, tried = 0,
		screen = { x = 100, y = 50, w = 800, h = 600 }, clipboard = "copied",
		asked = {}, waiting = {}, unsettled = {}, notices = {}, log = {},
	}
	for key, value in pairs(state or {}) do mac[key] = value end
	add_reads(mac)
	helpers.with_fresh_modules(OWNED, function()
		install(mac)
		body(require("gestures.engine.system_actions"), mac)
	end)
end

return M
