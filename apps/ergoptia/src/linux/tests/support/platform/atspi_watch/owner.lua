--- tests/support/platform/atspi_watch/owner.lua

--- ==============================================================================
--- MODULE: Controlled Focus Watch Owner
--- DESCRIPTION:
--- The daemon's side of the focus watch over a scripted worker: a clock the test
--- moves, a pipe the test fills byte by byte, a child that starts, runs and
--- settles when the test says so. Everything the watcher says is recorded.
--- ==============================================================================

local M = {}
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Scope = require("tests.support.platform.atspi_watch.scope")

local LEVELS = { "warn", "info", "success", "error" }
M.FIELD = { role = 61, bus = ":1.7", path = "/field/one" }

--- The pipe ends the watcher owns.
local function pipe(state)
	local transport = { error = state.transport_error }
	function transport.command()
		if state.commandless then error("no interpreter") end
		return "/bin/interpreter", { "worker.lua", "/private/events" }
	end
	function transport.read()
		state.reads = state.reads + 1
		if #state.chunks > 0 then return table.remove(state.chunks, 1) end
		return nil, state.pipe_status
	end
	function transport.request(number, selection)
		state.requests[#state.requests + 1] = { number = number, selection = selection == true }
		if state.pipe_full then return false end
		state.asked = number
		if state.answer then state.answer(number) end
		return true
	end
	function transport.announce_paste(number, length)
		state.pastes[#state.pastes + 1] = { number = number, length = length }
		return not state.pipe_full
	end
	function transport.wait(longest_ms)
		state.waits[#state.waits + 1] = longest_ms
		state.now = state.now + longest_ms
		if state.on_wait then state.on_wait() end
	end
	function transport.close() state.closes = state.closes + 1; return state.close_answer end
	function transport.cleanup() state.cleanups = state.cleanups + 1; return state.cleanup_answer end
	return transport
end

--- The worker's process as the process owner hands it over.
local function process(state)
	local operation = { started = state.started }
	function operation:is_running() return state.running end
	function operation:is_settled() return state.settled end
	function operation:on_settled(callback) state.settle = function() state.settled = true; callback() end end
	function operation:cancel() state.cancels = state.cancels + 1; state.running = false end
	return operation
end

--- Creates a watcher over a scripted worker.
--- @param changes table|nil Overrides of the watcher's options; false drops one.
--- @return table state { watch, now, changes, logs, … }
function M.new(changes)
	local state = { now = 5000, sequence = 0, asked = 0, chunks = {}, reads = 0, requests = {}, waits = {}, changes = {}, said = {}, pastes = {},
		closes = 0, cleanups = 0, cancels = 0, spawns = {}, left = 0, restores = 0, pipe_status = "again",
		started = true, running = true, settled = false, close_answer = true, cleanup_answer = true, restore = { true } }
	local options = {
		now_ms = function() return state.now end,
		create_transport = function()
			if state.pipeless then error("no pipe") end
			if state.pipe_kind then return state.pipe_kind end
			return pipe(state)
		end,
		start_process = function(executable, arguments, wanted, on_exit)
			state.spawns[#state.spawns + 1] = { executable = executable, arguments = arguments, options = wanted }
			state.exit = on_exit
			if state.spawn_error then error("no process") end
			if state.exits_at_once then on_exit() end
			state.settled = false
			return process(state)
		end,
		restore_accessibility = function()
			state.restores = state.restores + 1
			if state.restore_error then error("injected switch failure") end
			return state.restore[1], state.restore[2]
		end,
		on_session_left = function() state.left = state.left + 1 end,
	}
	for name, value in pairs(changes or {}) do options[name] = value or nil end
	state.watch = require("platform.focus.atspi_focus_watch").new(options)

	--- Records every change the watcher tells its listener.
	function state.listen()
		state.watch.on_change(function(snapshot, title)
			state.changes[#state.changes + 1] = { snapshot = snapshot, title = title }
		end)
	end
	--- One frame's line: well formed unless a field says otherwise.
	function state.line(kind, fields)
		state.sequence = state.sequence + 1
		local frame = { kind = kind, sequence = state.sequence, request = state.asked, at_ms = state.now }
		if kind == "snapshot" then
			frame.active_scope = true
			for name, value in pairs(M.FIELD) do frame[name] = value end
		end
		for name, value in pairs(fields or {}) do frame[name] = value end
		return Json.encode(frame) .. "\n"
	end
	--- Puts one frame in the pipe.
	function state.send(kind, fields) state.chunks[#state.chunks + 1] = state.line(kind, fields) end
	--- Starts the watcher and lets its worker report the first field.
	function state.open(ready)
		assert(state.watch.start(), "the scripted worker starts")
		state.send("ready", ready)
		state.send("snapshot")
		assert(state.watch.pump(), "the scripted worker holds its field")
	end
	--- How many lines were logged at each level while a body ran; state.said keeps each one whole.
	function state.logged(body)
		local counts, fields = {}, {}
		for _, level in ipairs(LEVELS) do
			counts[level] = 0
			fields[#fields + 1] = { Logger, level, function(tag, wording, ...)
				counts[level] = counts[level] + 1
				state.said[#state.said + 1] = level .. " " .. tag .. " " .. string.format(wording, ...)
			end }
		end
		Scope.run({ fields = fields }, body)
		return counts
	end
	return state
end

return M
