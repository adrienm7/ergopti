--- tests/support/ai/models_mutation/downloads/mlx_download_sequences.lua

--- ==============================================================================
--- MODULE: MLX Download Event Sequences
--- DESCRIPTION:
--- Runs a written sequence of user actions and native deliveries over the
--- journaled world, with faults named by the effect they land on, then lets
--- everything left pending arrive and returns the story of the download.
---
--- FEATURES & RATIONALE:
--- 1. A case is data: the operations, then what to do at one named effect (an
---    answer, or another operation delivered right there).
--- 2. A step the state made impossible is journaled as refused, never skipped
---    in silence.
--- ==============================================================================

local helpers = require("tests.helpers")
local W = require("tests.support.ai.models_mutation.downloads.mlx_download_world")

local M = {}

local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local PID_LINE = "__DLPID__:4242\n"
local PROGRESS = "__BYTES__:500000000\n__FILECOUNT__:2\n"
local DRAIN_ROUNDS = 12
local LINE_LIMIT = 160

--- Settles one native timer and runs its observers.
local function settle(h)
	h.timer = nil
	local obs = h.observers; h.observers = {}
	for _, o in ipairs(obs) do pcall(o) end
end
--- Returns the i-th armed timer that has not fired.
local function pending(world, i)
	local n = 0
	for _, h in ipairs(world.timers) do
		if h.timer ~= nil and h.fired ~= true then n = n + 1; if n == i then return h end end
	end
end
--- Writes the exit file of each download this world can start.
local function exits(world, v)
	for _, n in ipairs({ W.EXIT, "/tmp/hs_mlx_dl_4322.log.exit", "/tmp/hs_mlx_dl_4323.log.exit" }) do world.files[n] = v end
end

local OPS = {}
function OPS.pull(w) return w.pull() end
function OPS.reattach(w) return w.reattach() end
function OPS.reattachnopid(w) return w.reattach({ pid = false }) end
function OPS.reattachnorepo(w) return w.reattach({ repo = false }) end
function OPS.pid(w) return w.task("launcher").emit(PID_LINE, "") end
function OPS.junk(w) return w.task("launcher").emit("junk\n", "oops\n") end
function OPS.lexit0(w) return w.task("launcher").finish(0, "", "") end
function OPS.lexitpid(w) return w.task("launcher").finish(0, PID_LINE, "") end
function OPS.lfail(w) return w.task("launcher").finish(9, "out", "err") end
function OPS.lterm(w) return w.task("launcher").finish(15, "", "") end
function OPS.t0(w) return w.task("tail").finish(0, "", "") end
function OPS.t15(w) return w.task("tail").finish(15, "", "") end
function OPS.progress(w) return w.task("tail").emit(PROGRESS, "") end
function OPS.line(w) return w.task("tail").emit("Fetching 3 files\n__FILECOUNT__:1\n", "") end
function OPS.fire1(w) local h = pending(w, 1); if h then h.fired = true; settle(h); return h.callback() end end
function OPS.fire2(w) local h = pending(w, 2); if h then h.fired = true; settle(h); return h.callback() end end
function OPS.fire3(w) local h = pending(w, 3); if h then h.fired = true; settle(h); return h.callback() end end
function OPS.firelive(w) local h = pending(w, 1); if h then h.fired = true; return h.callback() end end
function OPS.settle(w)
	for _, h in ipairs(w.timers) do if h.timer ~= nil and h.fired then return settle(h) end end
end
function OPS.again(w)
	local t = w.timers
	if #t > 0 then return t[#t].callback() end
end
function OPS.ok(w) exits(w, "0") end
function OPS.ko(w) exits(w, "1") end
function OPS.gone(w) exits(w, nil) end
function OPS.cancel(w) return w.window.on_cancel() end
function OPS.retry(w) return w.window.on_retry() end
function OPS.pause(w) if w.pause then return w.pause() end return w.obj.pause_reattached_download() end
function OPS.rpause(w) return w.obj.pause_reattached_download() end
function OPS.resume(w) return w.obj.resume_reattached_download() end
function OPS.stale(w) w.current = false end
function OPS.fresh(w) w.current = true end
function OPS.srvok(w) if w.server then return w.server.success("ok") end end
function OPS.srvko(w) if w.server then return w.server.failure("no") end end
function OPS.sig72(w) w.on[SIGNAL] = W.exits(72) end
function OPS.sig0(w) w.on[SIGNAL] = W.exits(0) end
function OPS.sig1(w) w.on[SIGNAL] = W.exits(1) end
function OPS.stops(w) W.stops(w, "tail"); W.stops(w, "launcher") end
function OPS.inactive(w) w.window_active = false end
function OPS.session(w) w.session = w.session + 1 end
function OPS.forget(w) w.deps.active_tasks.download_tail = nil end

--- Names what a case does at one occurrence of one effect.
local function fault_at(faults, text, occurrence)
	for _, f in ipairs(faults) do
		if f[1] == text and (f[2] == nil or f[2] == occurrence) then return f[3] end
	end
end

local ANSWERS = {}
ANSWERS["raise"] = function() error("injected fault", 0) end
ANSWERS["false"] = function() return false end
ANSWERS["nil"] = function() return nil end
ANSWERS["refuse"] = function(first)
	if type(first) == "table" and first.observers then
		first.timer = nil
		return first, false
	end
	return false
end

--- A timer armed but not committed: the scheduler keeps the live handle.
ANSWERS["uncommitted"] = function(first) return first, false end
--- A timer the scheduler committed although it had already settled.
ANSWERS["dead"] = function(first)
	if type(first) == "table" and first.observers then first.timer = nil end
	return first, true
end
--- A timer delivered before the scheduler returns its handle.
ANSWERS["sync"] = function(first)
	if type(first) == "table" and first.observers then first.fired = true; first.callback() end
	return first, true
end
--- A timer that settles and delivers before the scheduler returns its handle.
ANSWERS["early"] = function(first)
	if type(first) == "table" and first.observers then first.fired = true; settle(first); first.callback() end
	return first, true
end

--- Whether a fault applies to an effect. A guarded boundary and a log line never
--- fail by themselves: only an operation delivered at that moment can happen there.
local function applies(fault, text)
	if fault == nil then return false end
	if fault:sub(1, 1) == "@" then return true end
	return not (text:match("^before ") or text:match("^after ") or text:match("^log "))
end

--- Replaces the answer of the effects a case names.
local function inject(world, faults, out)
	local original, count, busy = world.answer, {}, {}
	--- Delivers one operation from inside an effect, never from inside itself.
	local function deliver(fault, text)
		if busy[fault] then return end
		busy[fault] = true
		out[#out + 1] = fault .. " at " .. text
		local ok, result = pcall(OPS[fault:sub(2)], world)
		out[#out + 1] = tostring(ok) .. " " .. tostring(ok and result or "")
		busy[fault] = nil
	end
	world.answer = function(text, ...)
		count[text] = (count[text] or 0) + 1
		local fault = fault_at(faults, text, count[text])
		if not applies(fault, text) then return original(text, ...) end
		if ANSWERS[fault] then return ANSWERS[fault](...) end
		deliver(fault, text)
		return original(text, ...)
	end
end

--- Lets every task and timer still pending arrive.
local function drain(world)
	world.on[SIGNAL] = W.exits(72)
	W.stops(world, "tail"); W.stops(world, "launcher")
	for _ = 1, DRAIN_ROUNDS do
		local acted = false
		for _, task in ipairs(world.tasks) do
			if task.running then acted = true; pcall(task.finish, 15, "", "") end
		end
		for _, h in ipairs(world.timers) do
			if h.timer ~= nil then
				local due = h.fired ~= true
				h.fired, acted = true, true
				settle(h)
				if due then pcall(h.callback) end
				break
			end
		end
		if not acted then break end
	end
end

--- Appends the lines of one block of text, long ones cut. Timers of one owner are
--- settled in table order, which changes between processes: each run is sorted.
local function keep(out, lines)
	local run = {}
	local function flush()
		table.sort(run)
		for _, line in ipairs(run) do out[#out + 1] = line end
		run = {}
	end
	for line in (table.concat(lines, "\n") .. "\n"):gmatch("([^\n]*)\n") do
		local text = line:sub(1, LINE_LIMIT):gsub("0x%x+", "0x")
		if text:match("^timer cancel ") or text:match("^timer observe ") then
			run[#run + 1] = text
		elseif text ~= "" then
			flush()
			out[#out + 1] = text
		end
	end
	flush()
end

--- Runs one case.
--- @param case table { plan = world plan, ops = "space separated operations",
---   faults = { { effect text, occurrence or nil for every one, what }, ... } },
---   where what is "raise", "false", "nil", "refuse" or "@operation".
--- @return table lines Operation results, journal, task slots and armed timers.
function M.run(case)
	local out = {}
	local function state(world)
		keep(out, world.take())
		out[#out + 1] = world.slots() .. " armed=" .. world.armed()
	end
	W.run(case.plan, function(world)
		inject(world, case.faults or {}, out)
		for name in case.ops:gmatch("%S+") do
			local ok, result = pcall(assert(OPS[name], name), world)
			out[#out + 1] = name .. " = " .. tostring(ok) .. " " .. tostring(ok and result or "")
		end
		state(world)
		drain(world)
		if case.plan.reattach then
			local ok, resumed = pcall(world.obj.resume_reattached_download)
			out[#out + 1] = "resume " .. tostring(ok and resumed)
		end
		out[#out + 1] = "pull " .. tostring((pcall(world.pull)))
		state(world)
	end)
	return out
end

--- Joins an expected story: lines, or shared runs of lines.
local function join(items)
	local lines = {}
	for _, item in ipairs(items) do
		if type(item) == "table" then
			for _, line in ipairs(item) do lines[#lines + 1] = line end
		else
			lines[#lines + 1] = item
		end
	end
	return table.concat(lines, "\n")
end

--- Declares one test per case.
--- @param cases table { { name, case = see run, expected = lines and runs }, ... }
function M.describe(cases)
	for _, entry in ipairs(cases) do
		helpers.it(entry.name, function()
			helpers.assert_eq(table.concat(M.run(entry.case), "\n"), join(entry.expected))
		end)
	end
end

--- The operations a case can name.
M.OPS = OPS

return M
