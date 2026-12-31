--- tests/support/core/network/vscode_extension_disk_fixture.lua

--- ==============================================================================
--- MODULE: VS Code Extension Disk Fixture
--- DESCRIPTION:
--- Loads the VS Code bridge over an in-memory extension folder that records every
--- file operation in order and can refuse any of them, plus the builders of the
--- step lists its installer is expected to follow.
---
--- WHY:
--- The installer is a transaction: what matters is each operation, its order and
--- what follows a refusal. The steps, recovery and content suites compare the same
--- recording, so they share one disk instead of three slightly different ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

local M = {}

local OWNED_MODULES = {
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"core.network.engine.vscode_bridge",
	"core.ui.engine.notifications",
}
local HOME = "/Users/tester"
local ROOT = HOME .. "/.vscode/extensions/hs-caret-bridge-0.0.3/"
local MKDIR_COMMAND = "/bin/mkdir -p '" .. ROOT:sub(1, -2) .. "'"

-- The names on disk keep the slug of the former identity: a journal written before
-- the product was renamed must still be found and replayed
local SLUG = Identifiers.macos_former.launcher_bundle_id:match("^com%.([^.]+)")

M.MKDIR = "mkdir"
M.OLD_PACKAGE = "old package"
M.OLD_EXTENSION = "old extension"

-- Short names of the only files the installer may touch. Any other path appears
-- in full in the recorded steps and fails the comparison.
local NAMES = {
	["package.json"] = "package",
	["package.json." .. SLUG .. "-stage"] = "package.stage",
	["package.json." .. SLUG .. "-backup"] = "package.backup",
	["package.json." .. SLUG .. "-restore"] = "package.restore",
	["extension.js"] = "script",
	["extension.js." .. SLUG .. "-stage"] = "script.stage",
	["extension.js." .. SLUG .. "-backup"] = "script.backup",
	["extension.js." .. SLUG .. "-restore"] = "script.restore",
	["." .. SLUG .. "-extension-transaction"] = "journal",
	["." .. SLUG .. "-extension-transaction-stage"] = "journal.stage",
}





-- ====================================
-- ====================================
-- ======= 1/ Recorded Disk ===========
-- ====================================
-- ====================================

--- Shortens one path to its test name.
--- @param path string Absolute path.
--- @return string name Short name, or the unknown path itself.
local function short(path)
	if path:sub(1, #ROOT) == ROOT then return NAMES[path:sub(#ROOT + 1)] or path end
	return path
end

--- Renders one journal payload.
--- @param package_existed boolean Whether package.json existed.
--- @param script_existed boolean Whether extension.js existed.
--- @return string payload Journal bytes.
function M.journal(package_existed, script_existed)
	return SLUG .. "-vscode-extension-transaction-v1\npackage_existed="
		.. tostring(package_existed) .. "\nextension_existed=" .. tostring(script_existed) .. "\n"
end

--- Builds a logger that keeps the rendered warnings and errors of a rig.
--- @param rig table Rig that owns `lines`, `levels`, `messages` and `log_throws`.
--- @return table logger Logger double.
local function recording_logger(rig)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info" }) do
		logger[level] = function(tag) rig.lines[#rig.lines + 1] = level .. " " .. tag end
	end
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			rig.lines[#rig.lines + 1] = level .. " " .. tag
			rig.levels[#rig.levels + 1] = level
			rig.messages[#rig.messages + 1] = string.format(format, ...)
			if rig.log_throws then
				rig.log_throws = false
				error("log sink lost", 0)
			end
		end
	end
	return logger
end

--- Records one step, then answers its queued reply or behaves natively.
--- @param rig table Rig that owns `steps` and `replies`.
--- @param step string Rendered step.
--- @param default function Native behaviour.
--- @return ... Native results.
local function native(rig, step, default)
	rig.steps[#rig.steps + 1] = step
	local reply = rig.replies[step] and table.remove(rig.replies[step], 1)
	if not reply then return default() end
	if reply.throws then error(reply.throws, 0) end
	return table.unpack(reply, 1, reply.n)
end

--- Builds one recorded handle over an opened file.
--- @param rig table Rig that owns the files.
--- @param name string Short name.
--- @return table handle Handle with the native methods the installer uses.
local function make_handle(rig, name)
	local handle = {}
	function handle:read(format)
		return native(rig, "read " .. format .. " " .. name, function() return rig.files[name] end)
	end
	function handle:write(content)
		return native(rig, "write " .. name, function()
			rig.files[name] = rig.files[name] .. content
			return self
		end)
	end
	function handle:flush()
		return native(rig, "flush " .. name, function() return true end)
	end
	function handle:close()
		return native(rig, "close " .. name, function() return true end)
	end
	return handle
end

--- Builds the four native functions of one recorded folder.
--- @param rig table Rig that owns the files.
--- @return table disk `open`, `remove`, `rename` and `execute` doubles.
local function make_disk(rig)
	local disk = {}
	function disk.open(path, mode)
		local name = short(path)
		return native(rig, "open " .. mode .. " " .. name, function()
			if mode == "rb" and rig.files[name] == nil then
				return nil, path .. ": No such file or directory", 2
			end
			if mode == "wb" then rig.files[name] = "" end
			return make_handle(rig, name)
		end)
	end
	function disk.remove(path)
		local name = short(path)
		return native(rig, "remove " .. name, function()
			if rig.files[name] == nil then return nil, path .. ": No such file or directory", 2 end
			rig.files[name] = nil
			return true
		end)
	end
	function disk.rename(source, destination)
		local from, to = short(source), short(destination)
		return native(rig, "rename " .. from .. " " .. to, function()
			if rig.files[from] == nil then return nil, source .. ": No such file or directory", 2 end
			rig.files[to], rig.files[from] = rig.files[from], nil
			return true
		end)
	end
	function disk.execute(command)
		return native(rig, command == MKDIR_COMMAND and M.MKDIR or command, function() return true end)
	end
	return disk
end

--- Loads a bridge that has never installed anything, as after a reload.
--- @return table bridge Fresh production module.
local function load_bridge()
	local real_getenv = os.getenv
	os.getenv = function(name)
		if name == "HOME" then return HOME end
		return real_getenv(name)
	end
	local ok, bridge = pcall(helpers.load_with_stubs, "core.network.engine.vscode_bridge")
	os.getenv = real_getenv
	if not ok then error(bridge, 0) end
	return bridge
end

--- Loads the bridge over a recorded in-memory folder.
--- @param files table|nil Initial content by short name.
--- @return table rig `files` by short name, `refuse(step, reply)`, `install()`.
function M.load_rig(files)
	local rig = { files = files or {}, levels = {}, messages = {}, lines = {}, notices = 0,
		steps = {}, replies = {} }
	package.loaded["core.logger.engine.logger"] = recording_logger(rig)
	package.loaded["core.ui.engine.notifications"] = {
		notify = function() rig.notices = rig.notices + 1 end,
	}
	local disk = make_disk(rig)
	local bridge = load_bridge()

	--- Queues one reply for the next occurrence of a step.
	--- @param step string Rendered step.
	--- @param reply table `throws`, or a packed list of native results.
	function rig.refuse(step, reply)
		rig.replies[step] = rig.replies[step] or {}
		table.insert(rig.replies[step], reply)
	end

	--- Runs one install over the recorded folder.
	--- @return any result Install result, or the raised error.
	--- @return table steps Steps of this run alone.
	--- @return boolean returned Whether the install returned instead of raising.
	function rig.install()
		rig.steps, rig.levels, rig.messages, rig.lines = {}, {}, {}, {}
		local saved = { io.open, os.execute, os.rename, os.remove }
		io.open, os.execute, os.rename, os.remove = disk.open, disk.execute, disk.rename, disk.remove
		local returned, result = pcall(bridge.install_extension)
		io.open, os.execute, os.rename, os.remove = table.unpack(saved)
		return result, rig.steps, returned
	end

	return rig
end

--- Declares one case whose modules and globals are restored on every outcome.
--- @param name string Case name.
--- @param body function Case body.
function M.case(name, body)
	helpers.it(name, function() helpers.with_stub_scope(OWNED_MODULES, body) end)
end





-- ================================
-- ================================
-- ======= 2/ Step Lists ==========
-- ================================
-- ================================

--- Joins step lists; a plain string counts as a list of one step.
--- @param ... table|string Step lists.
--- @return table steps Joined list.
function M.joined(...)
	local steps = {}
	for _, list in ipairs({ ... }) do
		if type(list) == "string" then list = { list } end
		for _, step in ipairs(list) do steps[#steps + 1] = step end
	end
	return steps
end

--- Lists the steps that read one existing file.
--- @param name string Short name.
--- @return table steps Steps.
function M.reads(name)
	return { "open rb " .. name, "read *a " .. name, "close " .. name }
end

--- Lists the steps that write one file durably.
--- @param name string Short name.
--- @return table steps Steps.
function M.writes(name)
	return { "open wb " .. name, "write " .. name, "flush " .. name, "close " .. name }
end

--- Lists the removal of several files.
--- @param ... string Short names.
--- @return table steps Steps.
function M.removes(...)
	local steps = {}
	for index, name in ipairs({ ... }) do steps[index] = "remove " .. name end
	return steps
end

--- Lists the steps that restore one file from its backup.
--- @param name string Short name of the final file.
--- @return table steps Steps.
function M.restores(name)
	return M.joined(M.reads(name .. ".backup"), M.writes(name .. ".restore"),
		"rename " .. name .. ".restore " .. name)
end

M.ORPHANS = M.removes("package.stage", "package.backup", "package.restore",
	"script.stage", "script.backup", "script.restore", "journal.stage")
M.START = M.joined(M.MKDIR, "open rb journal", M.ORPHANS)
local STAGING = M.joined(M.reads("package"), M.reads("script"), M.writes("package.stage"), M.writes("script.stage"))
M.PUBLICATION = M.joined(M.writes("journal.stage"), "rename journal.stage journal",
	"rename script.stage script", "rename package.stage package", "remove journal")
M.UPDATE = M.joined(STAGING, M.writes("package.backup"), M.writes("script.backup"), M.PUBLICATION,
	M.removes("package.backup", "script.backup"))
M.UP_TO_DATE = M.joined(M.reads("package"), M.reads("script"))

--- Returns the pair of files a fresh install leaves.
--- @return table files The two installed files by short name.
function M.installed_files()
	local rig = M.load_rig()
	helpers.assert_eq(rig.install(), true, "the reference install must succeed")
	return rig.files
end

--- Asserts that the log of the last install names each failed operation.
--- @param rig table Rig.
--- @param fragments table Literal fragments of the messages.
--- @param label string Case label.
function M.assert_logged(rig, fragments, label)
	for _, fragment in ipairs(fragments) do
		helpers.assert_contains(table.concat(rig.messages, "\n"), fragment, label)
	end
end

--- Returns the steps up to and including one step.
--- @param steps table Step list.
--- @param last string Last step to keep.
--- @return table head Leading steps.
function M.through(steps, last)
	local head = {}
	for _, step in ipairs(steps) do
		head[#head + 1] = step
		if step == last then return head end
	end
	error("step absent from the nominal list: " .. last, 0)
end

return M
