--- keyboard/engine/runtime/install_step_log.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Step Log
--- DESCRIPTION:
--- The live list of what the remap engine install is doing, for the progress
--- window's log area (field report 2026-12-18: the window showed only
--- « Téléchargement en cours — Préparation… » above a large empty black area,
--- so the user could not tell a slow step from a stuck one). Every step and
--- every action inside a step is one line that starts running, then ends done,
--- failed or cancelled with its duration; the download line carries its bytes
--- and speed; a failed line carries the plain-language reason and the log path.
---
--- FEATURES & RATIONALE:
--- 1. Events In, Lines Out: the model only reads the events of
---    keyboard/engine/runtime/install_progress.lua, so the window, the menu bar
---    and the « step N of M » line all follow the same session.
--- 2. One Running Line: a new step or action ends the one before it as done,
---    so exactly one line is highlighted as the current action.
--- 3. Pure: the clock and the translation are given, so every line is tested
---    without Hammerspoon and in a fixed language.
--- ==============================================================================

local M = {}

--- The states a line can be in, which the window colours.
M.STATE = { RUNNING = "running", DONE = "done", FAILED = "failed", CANCELLED = "cancelled" }

--- The actions an install step reports inside itself (install_progress.NOTES).
M.NOTES = require("keyboard.engine.runtime.install_progress").NOTES

local STATE = M.STATE




-- =====================================
-- =====================================
-- ======= 1/ Internal Helpers =========
-- =====================================
-- =====================================

--- Ends the running line, if any.
--- @param lines table The model's lines.
--- @param state string Terminal state.
--- @param at number Clock seconds.
--- @param reason string|nil Stable failure reason.
local function end_running(lines, state, at, reason)
	for index = #lines, 1, -1 do
		local line = lines[index]
		if line.state == STATE.RUNNING then
			line.state, line.ended, line.reason = state, at, reason
		end
	end
end

--- Formats a byte count as megabytes with one decimal.
--- @param bytes number Byte count.
--- @return string text
local function megabytes(bytes)
	return string.format("%.1f", bytes / 1e6)
end




-- ===============================
-- ===============================
-- ======= 2/ Public API =========
-- ===============================
-- ===============================

--- Creates an empty step log.
--- @param now function fn() -> seconds, a monotonic clock.
--- @return table log { apply(event), transfer(bytes), lines() }.
function M.new(now)
	assert(type(now) == "function", "install_step_log.new(): a clock is required")
	local Events = require("keyboard.engine.runtime.install_progress").EVENT
	local log = {}
	local lines = {}

	--- Applies one install progress event.
	--- @param event table Event of install_progress.
	function log.apply(event)
		assert(type(event) == "table", "install_step_log.apply(): an event is required")
		local at = now()
		if event.kind == Events.STEP then
			end_running(lines, STATE.DONE, at)
			local total = event.transfer and event.transfer.bytes or nil
			lines[#lines + 1] = { kind = "step", name = event.step, state = STATE.RUNNING, started = at,
				total = total, bytes = total and 0 or nil }
		elseif event.kind == Events.NOTE then
			if event.outcome == STATE.RUNNING then
				end_running(lines, STATE.DONE, at)
				lines[#lines + 1] = { kind = "note", name = event.note, state = STATE.RUNNING, started = at }
			else
				local found
				for index = #lines, 1, -1 do
					if lines[index].kind == "note" and lines[index].name == event.note then found = lines[index]; break end
				end
				if found then
					found.state, found.ended = event.outcome, at
				else
					lines[#lines + 1] = { kind = "note", name = event.note, state = event.outcome, started = at, ended = at }
				end
			end
		elseif event.kind == Events.DONE then
			end_running(lines, STATE.DONE, at)
			lines[#lines + 1] = { kind = "outcome", state = STATE.DONE, started = at, ended = at }
		elseif event.kind == Events.FAILED then
			end_running(lines, STATE.FAILED, at, event.reason)
			lines[#lines + 1] = { kind = "outcome", state = STATE.FAILED, started = at, ended = at, reason = event.reason }
		elseif event.kind == Events.CANCELLED then
			end_running(lines, STATE.CANCELLED, at)
		elseif event.kind == Events.RELEASED then
			end_running(lines, STATE.DONE, at)
		end
	end

	--- Records the bytes the running download line received.
	--- @param bytes number Bytes so far.
	function log.transfer(bytes)
		local line = lines[#lines]
		if line and line.state == STATE.RUNNING and line.total and type(bytes) == "number" then
			line.bytes = math.min(bytes, line.total)
			line.measured = now()
		end
	end

	--- A copy of the lines, oldest first.
	--- @return table lines
	function log.lines()
		local copy = {}
		for index, line in ipairs(lines) do
			local entry = {}
			for key, value in pairs(line) do entry[key] = value end
			copy[index] = entry
		end
		return copy
	end

	return log
end

--- Words the lines for the window.
--- @param lines table Output of log.lines().
--- @param now number Clock seconds, for the running line's elapsed time.
--- @param words table { format(key, ...) -> string, step_label(step) -> string,
---   reason(reason) -> string, log_path() -> string }.
--- @return table rendered Array of { state, text }, oldest first.
function M.render(lines, now, words)
	assert(type(words) == "table" and type(words.format) == "function" and type(words.step_label) == "function"
		and type(words.reason) == "function" and type(words.log_path) == "function", "install_step_log.render(): words are required")
	local rendered = {}
	for _, line in ipairs(lines) do
		local text
		if line.kind == "outcome" then
			if line.state == STATE.DONE then text = words.format("karabiner.install_progress.done")
			else text = words.format("karabiner.install_progress.log_hint", words.log_path()) end
		else
			local label = line.kind == "step" and words.step_label(line.name)
				or words.format("karabiner.install_progress.note." .. line.name)
			local elapsed = string.format("%.1f", math.max(0, (line.ended or now) - line.started))
			local duration = words.format("karabiner.install_progress.log.duration", elapsed)
			if line.state == STATE.RUNNING then
				text = words.format("karabiner.install_progress.log.running", label, duration)
				if line.total then
					local spent = math.max((line.measured or now) - line.started, 0.001)
					text = text .. " — " .. words.format("karabiner.install_progress.log.transfer", megabytes(line.bytes or 0),
						megabytes(line.total), megabytes((line.bytes or 0) / spent))
				end
			elseif line.state == STATE.DONE then
				text = words.format("karabiner.install_progress.log.done", label, duration)
			elseif line.state == STATE.FAILED then
				text = words.format("karabiner.install_progress.log.failed", label, duration, words.reason(line.reason))
			else
				text = words.format("karabiner.install_progress.log.cancelled", label, duration)
			end
		end
		rendered[#rendered + 1] = { state = line.state, text = text }
	end
	return rendered
end

return M
