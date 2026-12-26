--- tests/support/ai/models_mutation/downloads/mlx_download_faults.lua

--- ==============================================================================
--- MODULE: MLX Download Fault Injection
--- DESCRIPTION:
--- Runs one download scenario over the journaled world, injects one fault at one
--- named effect (a cancel, a PAUSE, a caller that left, a retry, a task or timer
--- that ends right there, a raised answer), lets everything left
--- pending arrive, and summarizes what the user and the caller ended up with.
---
--- FEATURES & RATIONALE:
--- 1. The fault is named by the effect text and its occurrence, so a case stays
---    on its step when unrelated effects are added.
--- 2. The summary is every journaled effect in order, then the task slots and
---    armed timers, so an expected table reads as the story of the download.
--- ==============================================================================

local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")

local M = {}

local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local PID_LINE = "__DLPID__:4242\n"
local PROGRESS = "__BYTES__:500000000\n__FILECOUNT__:2\n"
local SECOND_EXIT = "/tmp/hs_mlx_dl_4322.log.exit"
local LINE_LIMIT = 160
local DRAIN_ROUNDS = 25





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

--- A download whose process reports a failure.
function SCENARIOS.fails(world)
	launch(world)
	step(function() world.files[world_support.EXIT] = "1"; world.fire(3) end)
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

--- A reattached monitor parked, left to fall behind, then resumed.
function SCENARIOS.resumed(world)
	step(function() world.reattach() end)
	step(function() world.obj.pause_reattached_download() end)
	step(function() world.task("tail").emit("x\n", "") end)
	step(function() world.fire(3) end)
	step(function() world.task("tail").finish(0, "", "") end)
	step(function() world.files[world_support.EXIT] = "0" end)
	step(function() world.obj.resume_reattached_download() end)
	step(function() world.fire(0) end)
	step(function() world.fire(0.05) end)
	step(function() world.fire(3) end)
end

--- A reattached download the user restarts, then cancels.
function SCENARIOS.restarted(world)
	step(function() world.reattach() end)
	step(function() world.window.on_retry() end)
	step(function() world.task("tail").finish(15, "", "") end)
	step(function() world.on[SIGNAL] = world_support.exits(72); world.fire(0.25) end)
	step(function() world.task("launcher").emit(PID_LINE, "") end)
	step(function() world.window.on_cancel() end)
end

--- A reattached download the user cancels.
function SCENARIOS.ended_by_user(world)
	step(function() world.reattach() end)
	step(function() world.window.on_cancel() end)
	step(function() world.fire(0.25) end)
	step(function() world.task("tail").finish(15, "", "") end)
	step(function() world.on[SIGNAL] = world_support.exits(72); world.fire(0.25) end)
end

--- A launcher that reports the process only as it exits, then requests in a row.
function SCENARIOS.late_report(world)
	step(function() world.pull() end)
	step(function() world.task("launcher").finish(0, PID_LINE, "") end)
	step(function() world.pull() end)
	step(function() world.window.on_cancel() end)
	step(function() world.task("tail").emit("__BYTES__:5\n", "") end)
	step(function() world.task("tail").finish(0, "", "") end)
	step(function() world.task("launcher").emit("late\n", "") end)
	step(function() world.pull() end)
end

--- A launcher the system refuses to start.
function SCENARIOS.not_started(world)
	world.on["task start launcher | MLX detached download launcher"] = "false"
	step(function() world.pull() end)
	step(function() world.task("launcher").finish(1, "", "") end)
end

--- A download restarted before its process was reported, then canceled.
function SCENARIOS.restarted_early(world)
	step(function() world.pull() end)
	step(function() world.window.on_retry() end)
	step(function() world.task("launcher").emit(PID_LINE, "") end)
	step(function() world.task("launcher").finish(15, "", "") end)
	step(function() world.fire(0.05) end)
	step(function() world.window.on_cancel() end)
end

--- A launcher that exits with a failure.
function SCENARIOS.launcher_fails(world)
	step(function() world.pull() end)
	step(function() world.task("launcher").finish(9, "out", "err") end)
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

--- The caller stops being current.
function ACTIONS.stale(world) world.current = false end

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

--- Every task streams one more chunk, the newest first.
function ACTIONS.chunk(world)
	for index = #world.tasks, 1, -1 do world.tasks[index].emit("late __BYTES__:7\n", "") end
end

--- A PAUSE, resumed at once for a reattached monitor.
function ACTIONS.bounce(world)
	if not world.plan.reattach then return ACTIONS.pause(world) end
	world.obj.pause_reattached_download()
	return world.obj.resume_reattached_download()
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
		if fault == "false" then return false end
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

--- Appends the lines of one block of text, long ones cut.
local function keep(summary, text)
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		if line ~= "" then summary[#summary + 1] = line:sub(1, LINE_LIMIT) end
	end
end

--- Runs one case and returns its summary.
--- @param plan table World plan.
--- @param scenario string Scenario name.
--- @param mark string Effect text and occurrence, as "text#n".
--- @param fault string Action name, or the effect's answer: "raise", "false" or "nil".
--- @return table summary Journal lines, then the task slots and armed timers.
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
