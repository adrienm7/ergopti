--- metrics/engine/system/idle_sources.lua

--- ==============================================================================
--- MODULE: Presence Sources (Linux)
--- DESCRIPTION:
--- Tells the shared rule (presence.lua) when the keyboard or a pointer was last
--- used and whether a program keeps the screen on, and hands its verdict to the
--- collector, which stops and resumes the time of the application in front.
---
--- FEATURES & RATIONALE:
--- 1. The input is the daemon's own: every key and every pointer report it reads,
---    typed in an application the statistics leave out or not. Only the instant
---    is kept.
--- 2. A video is known by what players and browsers ask of the desktop. GNOME and
---    the desktops that follow freedesktop answer; the others let a program hold
---    the screen without telling who asks, so a video there ends with the pause.
--- 3. The question is a program of its own and never holds the keyboard's loop.
--- ==============================================================================

local M = {}

local InputActivity = require("core.events.input_activity")
local KeepAwake = require("shortcuts.engine.keep_awake")
local Logger = require("core.logger.engine.shim")
local Minutes = require("metrics.engine.minutes")
local Monotonic = require("core.logger.engine.monotonic")
local Presence = require("metrics.engine.system.presence")
local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local Timings = require("core.timing.engine.timings")
local LEAF = require("settings.engine.keys").LEAF

local LOG = "metrics.idle_sources"

--- Who a desktop has to answer: GNOME's flag 8 is « the session may not go idle ».
local QUESTIONS = {
	{ "org.gnome.SessionManager", "/org/gnome/SessionManager", "org.gnome.SessionManager.IsInhibited", "8" },
	{ "org.freedesktop.PowerManagement", "/org/freedesktop/PowerManagement/Inhibit",
		"org.freedesktop.PowerManagement.Inhibit.HasInhibit" },
}

local _presence, _ticked_ms, _asking = nil, nil, nil

--- Asks each desktop interface in turn, until one says yes.
--- @param answer function (boolean) Whether a program keeps the screen on.
--- @param index integer|nil
local function ask_display(answer, index)
	-- The driver's own anti-sleep mode moves the pointer of the other computers.
	if KeepAwake.is_active() then return answer(true) end
	local question = QUESTIONS[index or 1]
	if not question or not Shell.has_command("gdbus", true) then return answer(false) end
	local args = { "call", "--session", "--dest", question[1], "--object-path", question[2],
		"--method", question[3], question[4] }
	local limits = { timeout_ms = Timings.ms("keystats", "presence_answer_timeout_ms") }
	local started = Shell.run_async(SystemCommands.path("gdbus"), args, limits, function(result)
		if result.exit_code == 0 and result.stdout:find("true", 1, true) then return answer(true) end
		ask_display(answer, (index or 1) + 1)
	end)
	if not started then answer(false) end
end
M._ask_display = ask_display

--- One look at the last input, at most each second.
--- @param collector table The keystats: on_absence(reason, absent, timestamp_ms).
--- @param now_ms number|nil Monotonic instant (the clock's own by default).
function M.daemon_tick(collector, now_ms)
	local now = math.floor(now_ms or Monotonic.now_ms())
	if _ticked_ms and now - _ticked_ms < Timings.ms("keystats", "presence_check_interval_ms") then return end
	_ticked_ms = now
	_presence = _presence or Presence.here(now)
	local pause = Minutes.get(LEAF.IDLE_MINUTES)
	local input_ms = InputActivity.last_input_ms()
	if input_ms then Presence.note_input(_presence, now, now - math.floor(input_ms)) end

	local function settle(at_ms, shown)
		if not Presence.settle(_presence, at_ms, pause, shown) then return end
		Logger.debug(LOG, _presence.away and "Nobody uses the computer; the time stops." or "Somebody is back; the time goes on.")
		collector.on_absence("pause", _presence.away, at_ms)
	end
	if not Presence.must_ask(_presence, now, pause) then return settle(now, false) end
	if _asking then return end
	local asking = {}
	_asking = asking
	M._ask_display(function(shown)
		-- An answer to a question the daemon forgot belongs to nobody.
		if _asking ~= asking then return end
		_asking = nil
		settle(math.floor(now_ms or Monotonic.now_ms()), shown)
	end)
end

--- Test seam: forgets who was there.
function M._reset()
	_presence, _ticked_ms, _asking = nil, nil, nil
	M._ask_display = ask_display
end

return M
