--- tests/unit/gestures/engine/actions/window_switch_worker_rig.lua

--- ==============================================================================
--- MODULE: Window Switch Worker Rig
--- DESCRIPTION:
--- Runs the production worker chunk in this process. The programs it runs, the
--- files it shares with its parent, its clock, its arguments and its exit are
--- stand-ins, so a case reads the exit status and the files the parent would.
--- ==============================================================================

local M = {}

local Fs = require("tests.unit.gestures.engine.actions.window_switch_fs")
local Packets = require("tests.unit.gestures.engine.actions.window_switch_packets")
local Shell = require("core.process.adapters.shell_runner")

M.DIRECTORY = "/owned/switch"
M.DISPLAY = ":111.0"
M.DIGEST = string.rep("0123456789abcdef", 4)
M.NAMES = { "initial", "acknowledged", "request", "permit", "digest" }

local function classify(command)
	if command:find("windowactivate", 1, true) then return "activate" end
	if command:find("sha256sum", 1, true) then return "digest" end
	return "query"
end

--- The shell the worker runs its programs through, answering from the rig.
local function stand_in_shell(rig)
	local counts = { query = 0 }
	return {
		quote = Shell.quote,
		exec_checked = function(command)
			if rig.execute then return rig.execute(command) end
			local kind = classify(command)
			rig.commands[#rig.commands + 1] = { kind = kind, text = command }
			if kind == "digest" then return rig.digest_answer() end
			if kind == "activate" then return rig.activate_answer() end
			counts.query = counts.query + 1
			local packet = rig.queries[counts.query]
			if type(packet) == "function" then return packet() end
			return packet ~= nil, packet or ""
		end,
	}
end

--- Gives the worker a clock it advances by sleeping, while the parent answers.
local function add_clock(rig)
	local fs = rig.fs
	local native = fs.native
	native.hrtime = function() return rig.clock end
	native.sleep = function(ms)
		rig.sleeps[#rig.sleeps + 1] = ms
		assert(#rig.sleeps < 2000, "the worker never stopped waiting")
		rig.clock = rig.clock + ms * 1000000
		local request = fs.nodes[rig.path("request")]
		if request and request.bytes:match("^READY %d\n$") then
			local answer = rig.parent(request.bytes, #rig.sleeps)
			if answer then fs.nodes[rig.path("permit")].bytes = answer end
		end
	end
	return native
end

--- Runs the worker chunk over the stand-ins.
--- @return number|nil status Exit status it asked for.
local function run_chunk(rig, native, shell)
	local fakes = {
		["luv"] = native,
		["core.lifecycle.engine.compat.utf8"] = {
			install = function() rig.utf8_installs = (rig.utf8_installs or 0) + 1 end,
		},
		["core.process.adapters.shell_runner"] = shell,
		["core.process.engine.system_commands"] = {
			init = function(deps) rig.initialised[#rig.initialised + 1] = deps end,
			production_deps = function() return "production dependencies" end,
			path = rig.program_path or function(name) return "/trusted/" .. name end,
		},
	}
	local status = nil
	local env = setmetatable({
		arg = rig.args,
		os = setmetatable({
			getenv = function(name) return rig.env[name] end,
			exit = function(code) status = code end,
		}, { __index = os }),
		require = function(name) return fakes[name] or require(name) end,
		loadfile = function(path)
			rig.loaded_loader = path
			return function()
				return { install = function(...) rig.installed[#rig.installed + 1] = { n = select("#", ...), ... } end }
			end
		end,
	}, { __index = _G })
	local path = assert(package.searchpath("shortcuts.adapters.window_switch_worker", package.path))
	assert(loadfile(path, "t", env))()
	return status
end

--- Builds a worker run.
--- @param stage string "snapshot" or "focus".
--- @return table rig Set fields, then call rig.run().
function M.new(stage)
	local fs = Fs.new()
	local rig = { fs = fs, commands = {}, env = { DISPLAY = M.DISPLAY }, sleeps = {}, clock = 0,
		installed = {}, initialised = {} }
	local nodes = { fs.put(M.DIRECTORY, "directory") }
	for _, name in ipairs(M.NAMES) do nodes[#nodes + 1] = fs.put(M.DIRECTORY .. "/" .. name) end
	rig.records = {}
	for index, node in ipairs(nodes) do rig.records[index] = node.dev .. ":" .. node.ino end

	function rig.path(name) return M.DIRECTORY .. "/" .. name end
	function rig.text(name) return fs.nodes[rig.path(name)].bytes end
	function rig.put_text(name, bytes) fs.nodes[rig.path(name)].bytes = bytes end

	rig.args = { stage, rig.path(stage == "snapshot" and "initial" or "acknowledged"), rig.path("initial"),
		M.DISPLAY, rig.path("request"), rig.path("permit"), rig.path("digest"), "",
		table.concat(rig.records, ","), M.DIRECTORY, package.path }
	if stage == "focus" then
		rig.put_text("initial", Packets.INITIAL)
		rig.put_text("digest", "NONE\n")
	end

	-- What each program answers, in order of the calls of its kind.
	rig.queries = stage == "snapshot" and { Packets.INITIAL }
		or { Packets.INITIAL, Packets.INITIAL, Packets.FINAL }
	rig.digest_answer = function() return true, M.DIGEST .. "  -\n" end
	rig.activate_answer = function() return true, "" end
	-- The parent: it answers a READY request while the worker sleeps.
	rig.parent = function(request) return "PERMIT " .. request:match("^READY (%d)\n$") .. "\n" end

	--- @return number Commands of one kind the worker ran.
	function rig.ran(kind)
		local count = 0
		for _, command in ipairs(rig.commands) do if command.kind == kind then count = count + 1 end end
		return count
	end

	local shell, native = stand_in_shell(rig), add_clock(rig)

	--- Runs the worker chunk.
	--- @return number|nil status Exit status it asked for.
	function rig.run() return run_chunk(rig, native, shell) end

	return rig
end

return M
