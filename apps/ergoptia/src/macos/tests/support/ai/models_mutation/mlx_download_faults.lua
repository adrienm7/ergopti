--- tests/support/ai/models_mutation/mlx_download_faults.lua

--- ==============================================================================
--- MODULE: MLX Download Fault Injection
--- DESCRIPTION:
--- Runs one download scenario over the journalled world, injects one fault at one
--- named effect (a cancel, a PAUSE, a caller that left, a retry, a task or timer
--- that ends right there, a raised or empty answer), lets everything left
--- pending arrive, and summarises what the user and the caller ended up with.
---
--- FEATURES & RATIONALE:
--- 1. The fault is named by the effect text and its occurrence, so a case stays
---    on its step when unrelated effects are added.
--- 2. The summary keeps the effects a person or the caller can notice (notices,
---    results, tasks, signals, timers armed, window, slots) and drops the file
---    traffic, so an expected table reads as the story of the download.
--- ==============================================================================

local world_support = require("tests.support.ai.models_mutation.mlx_download_world")

local M = {}

local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local PID_LINE = "__DLPID__:4242\n"
local PROGRESS = "__BYTES__:500000000\n__FILECOUNT__:2\n"
local SECOND_EXIT = "/tmp/hs_mlx_dl_4322.log.exit"
local LINE_LIMIT = 160
local DRAIN_ROUNDS = 25

local KEPT = { "@", "notify ", "success ", "cancelled ", "terminal ", "task new", "task start",
	"task terminate", "signal ", "requirement ", "server start", "remove ", "window complete",
	"window show", "timer arm", "log error", "icon ", "resume " }





-- =============================
-- =============================
-- ======= 1/ Scenarios ========
-- =============================
-- =============================

--- Runs one step; a step the fault made impossible is skipped.
local function step(action) pcall(action) end

--- Starts a download and lets its launcher report the detached process.
local function launch(world)
	step(function() world.pull() end)
	step(function() world.task("launcher").emit(PID_LINE, "") end)
	step(function() world.task("launcher").finish(0, "", "") end)
end

local SCENARIOS = {}

--- A download that succeeds and hands its model to the server.
function SCENARIOS.succeeds(world)
	launch(world)
	step(function() world.task("tail").emit(PROGRESS, "") end)
	step(function() world.files[world_support.EXIT] = "0"; world.fire(3) end)
	step(function() world.server.success("done") end)
end

--- A download whose stall timer fires once early and once past the limit.
function SCENARIOS.stalls(world)
	launch(world)
	step(function() world.now = 1100; world.fire(30) end)
	step(function() world.now = 2000; world.fire(30) end)
end

--- A download the user restarts from its window, which then succeeds.
function SCENARIOS.retried(world)
	launch(world)
	step(function() world.window.on_retry() end)
	step(function() world.on[SIGNAL] = world_support.exits(72); world.fire(0.05) end)
	step(function() world.task("tail").finish(15, "", "") end)
	step(function() world.fire(0.25) end)
	step(function() world.fire(0.05) end)
	step(function() world.task("launcher").emit(PID_LINE, "") end)
	step(function() world.task("launcher").finish(0, "", "") end)
	step(function() world.files[SECOND_EXIT] = "0"; world.fire(3) end)
end

--- A download taken back after a reload, which succeeds.
function SCENARIOS.reattached(world)
	step(function() world.reattach() end)
	step(function() world.task("tail").emit(PROGRESS, "") end)
	step(function() world.fire(3) end)
	step(function() world.files[world_support.EXIT] = "0"; world.fire(3) end)
end

--- A download taken back after a reload, whose tail ends and whose process failed.
function SCENARIOS.reattached_failing(world)
	step(function() world.reattach() end)
	step(function() world.task("tail").finish(0, "", "") end)
	step(function() world.files[world_support.EXIT] = "1"; world.fire(0.5) end)
end





-- ==============================
-- ==============================
-- ======= 2/ Faults ============
-- ==============================
-- ==============================

local ACTIONS = {}

function ACTIONS.cancel(world) return world.window.on_cancel() end

function ACTIONS.pause(world)
	if world.pause then return world.pause() end
	return world.obj.pause_reattached_download()
end

function ACTIONS.retry(world) return world.window.on_retry() end

--- Ends every running task with a clean exit, right there.
function ACTIONS.finish(world)
	for _, task in ipairs(world.tasks) do
		if task.running then task.finish(0, "", "") end
	end
end

--- Delivers the oldest armed timer, right there.
function ACTIONS.fire(world)
	for _, handle in ipairs(world.timers) do
		if handle.timer ~= nil and handle.fired ~= true then
			handle.fired, handle.timer = true, nil
			return handle.callback()
		end
	end
end

--- Replaces the effect's own answer by the fault, or performs the action first.
local function inject(world, mark, fault, seen)
	local count, original, done = {}, world.event, false
	world.event = function(text, ...)
		count[text] = (count[text] or 0) + 1
		if done or text .. "#" .. count[text] ~= mark then return original(text, ...) end
		done = true
		world.journal[#world.journal + 1] = text
		if fault == "raise" then error("injected fault", 0) end
		if fault == "nil" then return nil end
		local result = table.pack(pcall(ACTIONS[fault], world))
		seen[#seen + 1] = "@" .. fault .. " " .. tostring(result[1]) .. " "
			.. tostring(result[1] and result[2] or "")
		return world.answer(text, ...)
	end
end

--- Settles one native timer and runs its observers.
local function settle(handle)
	handle.timer = nil
	local observers = handle.observers
	handle.observers = {}
	for _, observer in ipairs(observers) do pcall(observer) end
end

--- Delivers or settles the first pending timer; answers whether one was pending.
local function drain_timer(world)
	for _, handle in ipairs(world.timers) do
		if handle.timer ~= nil then
			local due = handle.fired ~= true
			handle.fired = true
			settle(handle)
			if due then pcall(handle.callback) end
			return true
		end
	end
	return false
end

--- Lets every task, timer and server answer still pending arrive.
local function drain(world, seen)
	world.on[SIGNAL] = world_support.exits(72)
	world_support.stops(world, "tail")
	world_support.stops(world, "launcher")
	local served = false
	for _ = 1, DRAIN_ROUNDS do
		local acted = false
		for _, task in ipairs(world.tasks) do
			if task.running then
				acted = true
				pcall(task.finish, 15, "", "")
			end
		end
		acted = drain_timer(world) or acted
		if world.server and not served then
			served, acted = true, true
			pcall(world.server.success, "ok")
		end
		if not acted then break end
	end
	if world.plan.reattach then
		local ok, resumed = pcall(world.obj.resume_reattached_download)
		seen[#seen + 1] = "resume " .. tostring(ok and resumed)
	end
end





-- ==============================
-- ==============================
-- ======= 3/ Summary ===========
-- ==============================
-- ==============================

--- Answers whether a journal line is one a person or the caller can notice.
local function noticeable(line)
	for _, prefix in ipairs(KEPT) do
		if line:sub(1, #prefix) == prefix then return true end
	end
	return false
end

--- Appends the noticeable lines of one block of text.
local function keep(summary, text)
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		if noticeable(line) then
			local limit = line:sub(1, 8) == "task new" and 60 or LINE_LIMIT
			summary[#summary + 1] = (line:match("^(.-) | /bin") or line):sub(1, limit)
		end
	end
end

--- Runs one case and returns its summary.
--- @param plan table World plan.
--- @param scenario string Scenario name.
--- @param mark string Effect text and occurrence, as "text#n".
--- @param fault string Action name, "raise" or "nil".
--- @return table summary Noticeable lines, then the task slots and armed timers.
function M.run(plan, scenario, mark, fault)
	local summary = {}
	world_support.run(plan, function(world)
		local seen = {}
		inject(world, mark, fault, seen)
		SCENARIOS[scenario](world)
		drain(world, seen)
		for _, line in ipairs(seen) do keep(summary, line) end
		keep(summary, table.concat(world.take(), "\n"))
		summary[#summary + 1] = world.slots() .. " armed=" .. world.armed()
	end)
	return summary
end

return M
