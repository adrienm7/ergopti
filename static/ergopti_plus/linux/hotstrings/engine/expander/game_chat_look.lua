--- hotstrings/engine/expander/game_chat_look.lua

--- ==============================================================================
--- MODULE: Game Chat Look (Linux)
--- DESCRIPTION:
--- The chat detection of game mode and chat mode: while a listed game with a reference
--- (layout.game_chat_vision) has the focus, looks every
--- layout.game_chat_vision_interval_ms (paced by the shared tracker) at the region of its window
--- where its chat box opens and tells the owner (modules/keymap/game_keys_focus.lua)
--- when the screen says the chat opened or closed. The policy (region,
--- confirmations, grace, refusals, pace) is the shared
--- layouts/engine/emulation/game_chat_vision.lua; this module only runs it.
---
--- FEATURES & RATIONALE:
--- 1. Only the game window is read: the region is computed inside its frame
---    and captured through the window's own drawable
---    (platform/system/vision/screen_vision.lua capture_window_part), so an
---    XWayland game is seen under Wayland too and no other window ever is.
--- 2. A refusal (a native Wayland window, a missing X connection, a region past
---    the pixel cap, an unreadable reference) stops the looks for that game,
---    is logged once and kept for the menu's greyed row; the chat key keeps
---    working alone.
--- 3. One one-shot timer, re-armed with the shared pace after each look, so a
---    slow look delays the next rather than piling them up.
--- 4. Every collaborator is a port (M.new), so tests drive it with fake
---    captures and matches.
--- ==============================================================================

local GameChat = require("layouts.engine.emulation.game_chat")
local Vision = require("layouts.engine.emulation.game_chat_vision")
local Logger = require("core.logger.engine.shim")

local M = {}

local LOG = "keymap.game_chat_look"

-- The folder of the references under the configuration folder (the manifest's
-- layout.game_chat_vision comment names it), from the shared vision rules.
M.FOLDER = require("layouts.engine.emulation.game_chat_vision").FOLDER

-- The template id of the reference in a match request.
local TEMPLATE_ID = require("layouts.engine.emulation.game_chat_vision").TEMPLATE_ID

local REQUIRED_PORTS = { "settings", "limits", "state", "now_ms", "after", "window", "frame", "capture",
	"template", "match", "threshold", "visible" }

--- A look loop.
--- @param ports table {
---   settings = fn() -> game_chat_vision.lua resolve result,
---   limits = fn() -> game_chat_vision.lua limits,
---   state = fn() -> the machine's state (game_chat.lua),
---   now_ms = fn() -> milliseconds,
---   after = fn(ms, callback) -> timer { stop = fn() },
---   window = fn(app) -> the game's X window id, or nil and a reason (nil reason: no window yet),
---   frame = fn(window) -> { x, y, width, height } or nil and a reason,
---   capture = fn(window, part, callback(image|nil, reason)),
---   template = fn(ref) -> the reference's gray image, or nil and a reason,
---   match = fn(image, template, callback(hit|nil)), template = { id, image, threshold, capture_scale },
---   threshold = fn() -> the default match threshold,
---   visible = fn(visible) the screen asks for chat mode (true) or game mode (false) }
--- @return table look { update, key_changed, settings_changed, stop, refused, running }
function M.new(ports)
	if type(ports) ~= "table" then error("game_chat_look.new needs its ports", 2) end
	for _, name in ipairs(REQUIRED_PORTS) do
		if type(ports[name]) ~= "function" then error("game_chat_look.new needs the port " .. name, 2) end
	end
	local look = {}
	local app, ref, tracker, timer, limits = nil, nil, nil, nil, nil
	-- Game identity -> the reason its looks stopped, until its settings change.
	local refused = {}

	local function cancel()
		if timer ~= nil then
			timer.stop()
			timer = nil
		end
	end

	local function stop_with(reason)
		cancel()
		if app ~= nil and refused[app] == nil then
			refused[app] = reason
			Logger.warn(LOG, "Chat detection stopped for %s: %s. The chat key alone switches the mode.",
				tostring(app), tostring(reason))
		end
		tracker = nil
	end

	local schedule

	local function finish(started, visible)
		local now = ports.now_ms()
		local outcome = Vision.observe(tracker, ports.state(), { visible = visible }, now, limits)
		if outcome.visible ~= nil then
			Logger.info(LOG, "The screen shows the chat of %s %s.", tostring(app), outcome.visible and "open" or "closed")
			ports.visible(outcome.visible)
		end
		local elapsed = now - started
		local before = tracker.interval_ms
		local delay = Vision.next_delay(tracker, elapsed, limits)
		Logger.debug(LOG, "Chat look in %s: %s in %d ms.", tostring(app), visible and "seen" or "not seen", elapsed)
		if delay ~= before then
			Logger.info(LOG, "Chat looks in %s now every %d ms (a look took %d ms).", tostring(app), delay, elapsed)
		end
		schedule(delay)
	end

	-- One look: the window, its region, the capture, the match.
	local function look_once()
		timer = nil
		if tracker == nil then return end
		local started = ports.now_ms()
		local window, window_reason = ports.window(app)
		if window == nil then
			if window_reason ~= nil then return stop_with(window_reason) end
			return schedule(tracker.interval_ms)
		end
		local frame, frame_reason = ports.frame(window)
		if frame == nil then return stop_with(frame_reason or "no_foreground_window") end
		local rect, region_reason = Vision.region(ref, frame, limits)
		if rect == nil then return stop_with(region_reason) end
		local template, template_reason = ports.template(ref)
		if template == nil then return stop_with(template_reason or "template_unreadable") end
		local part = { x = rect.x - frame.x, y = rect.y - frame.y, width = rect.width, height = rect.height }
		ports.capture(window, part, function(image, capture_reason)
			if tracker == nil then return end
			if image == nil then
				Vision.observe(tracker, ports.state(), { reason = capture_reason or "capture_unavailable" },
					ports.now_ms(), limits)
				return stop_with(capture_reason or "capture_unavailable")
			end
			-- The reference was drawn on this session's screen: its scale is the capture's.
			ports.match(image, { id = TEMPLATE_ID, image = template, threshold = ref.threshold or ports.threshold(),
				capture_scale = image.display_scale }, function(hit)
				if tracker == nil then return end
				finish(started, hit ~= nil)
			end)
		end)
	end

	schedule = function(delay)
		cancel()
		if tracker == nil then return end
		timer = ports.after(delay, look_once)
	end

	--- Follows the game in front and its state: looks run in game mode and chat
	--- mode of a game with a reference, and stop anywhere else.
	--- @param focused string|nil The application's identity.
	--- @param state string The machine's state.
	function look.update(focused, state)
		if state ~= GameChat.GAME and state ~= GameChat.CHAT then
			if tracker ~= nil then Logger.debug(LOG, "Chat looks stopped (%s).", tostring(state)) end
			cancel()
			tracker, app, ref = nil, focused, nil
			return
		end
		if focused == app and tracker ~= nil then return end
		cancel()
		tracker, app, ref = nil, focused, nil
		if refused[focused] ~= nil then return end
		local called, settings = pcall(ports.settings)
		if not called then
			Logger.error(LOG, "The chat detection settings could not be read: %s.", tostring(settings))
			return
		end
		ref = Vision.ref_for(settings, "linux", focused)
		if ref == nil then return end
		local ok, reason = Vision.detector_ok(ref)
		if not ok then return stop_with(reason) end
		limits = ports.limits()
		tracker = Vision.new(settings.interval_ms)
		Logger.info(LOG, "Chat looks started in %s every %d ms.", tostring(focused), settings.interval_ms)
		schedule(tracker.interval_ms)
	end

	--- The keys changed the mode: the screen is not trusted for the grace.
	function look.key_changed()
		if tracker ~= nil then Vision.key_changed(tracker, ports.now_ms(), limits) end
	end

	--- The references changed (a menu edit): every game is looked at afresh.
	function look.settings_changed()
		refused = {}
		local focused = app
		cancel()
		tracker, ref = nil, nil
		app = nil
		look.update(focused, ports.state())
	end

	--- Stops the looks (pause, shutdown).
	function look.stop()
		cancel()
		tracker, app, ref = nil, nil, nil
	end

	--- Why the looks of a game stopped, nil while they run or never ran.
	--- @param game string|nil
	--- @return string|nil reason
	function look.refused(game)
		return game ~= nil and refused[game] or nil
	end

	--- Whether a look is scheduled.
	--- @return boolean
	function look.running()
		return timer ~= nil
	end

	return look
end

return M
