--- _shared/layouts/engine/emulation/game_chat_vision.lua

--- ==============================================================================
--- MODULE: Game Chat Vision (Shared)
--- DESCRIPTION:
--- The chat detection of game mode and chat mode (maintainer idea of 2026-12-07): seeing
--- a game's open chat box corrects a chat state the keys lost, the chat closed
--- by the game itself or opened with the mouse. The chat key stays the instant
--- trigger (a look comes too late for the first keystrokes); a look only
--- corrects. macOS and Linux run this module; Windows runs its twin in
--- modules/keymap/keylayout/game_chat_vision.ahk, and both replay
--- _shared/tests/corpus/layouts/game_chat_vision_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. One reference per game (layout.game_chat_vision): a PNG of its open chat
---    box and the region of the game window it was drawn in, as fractions of
---    the window, so a moved or resized window keeps its region. Only that
---    region of the game window is ever captured.
--- 2. A deterministic template match through the screen vision service; the
---    detector is named in the reference so another one (an AI model) can be
---    added later, and an unknown one is refused, never guessed.
--- 3. A bounded cost: a look that takes longer than the budget doubles the
---    wait before the next one up to a cap, and the wait comes back to the
---    chosen interval once looks are cheap again; a region larger than the cap
---    in pixels is refused. A refusal (fullscreen capture, a missing
---    permission, the Wayland portal) stops the looks for that game and is
---    shown with its reason: the chat key keeps working alone.
--- 4. No flicker: several looks in a row must agree, and right after the keys
---    changed the mode the screen is not trusted for a grace period (the game
---    draws or erases its chat box late).
--- ==============================================================================

local ConfigKeys = require("settings.engine.keys")
local GameKeys = require("layouts.engine.emulation.game_keys")
local GameChat = require("layouts.engine.emulation.game_chat")

local M = {}

local KEY = ConfigKeys.KEY
local LEAF = ConfigKeys.LEAF

-- The detectors a reference may name; the template match is the only one built.
M.DETECTOR_TEMPLATE = "template"
M.DETECTORS = { [M.DETECTOR_TEMPLATE] = true }

-- The folder of the chat references under the configuration folder, and the
-- template id a match request names the reference by, on every driver.
M.FOLDER = "game_chat"
M.TEMPLATE_ID = "chat"

-- The refusals this module adds to the screen vision service's own reasons.
M.REASON_REGION_TOO_LARGE = "region_too_large"
M.REASON_DETECTOR_UNAVAILABLE = "detector_unavailable"
M.REASON_OUTSIDE_WINDOW = "outside_window"

--- The limits of the looks, from the timings registry ([screen_vision]).
--- @param timings table A driver's timings accessor { ms, count }.
--- @return table limits { budget_ms, max_interval_ms, grace_ms, confirmations, max_region_px }
function M.limits(timings)
	return {
		budget_ms = timings.ms("screen_vision", "game_chat_vision_budget_ms"),
		max_interval_ms = timings.ms("screen_vision", "game_chat_vision_max_interval_ms"),
		grace_ms = timings.ms("screen_vision", "game_chat_vision_grace_ms"),
		confirmations = timings.count("screen_vision", "game_chat_vision_confirmations"),
		max_region_px = timings.count("screen_vision", "game_chat_vision_max_region_px"),
	}
end

local function fraction(value, positive)
	if type(value) ~= "number" or value ~= value or value < 0 or value > 1 then return false end
	return not positive or value > 0
end

--- Whether a value is a game's reference.
--- @param ref any
--- @return boolean
function M.valid_ref(ref)
	if type(ref) ~= "table" then return false end
	if type(ref.image) ~= "string" or not ref.image:match("^[%w%._%-]+%.png$") then return false end
	if not (fraction(ref.x) and fraction(ref.y) and fraction(ref.width, true) and fraction(ref.height, true)) then
		return false
	end
	if ref.x + ref.width > 1 + 1e-9 or ref.y + ref.height > 1 + 1e-9 then return false end
	if ref.threshold ~= nil and (type(ref.threshold) ~= "number" or ref.threshold < 0.5 or ref.threshold > 1) then
		return false
	end
	if ref.detector ~= nil and type(ref.detector) ~= "string" then return false end
	return true
end

--- Resolves the vision settings of one parsed configuration, without effects.
--- @param config table Parsed config.toml.
--- @param default_for function (path) -> the manifest default.
--- @param report function|nil (segments, detail) Called for an outdated leaf.
--- @return table settings { apps = identity -> reference, interval_ms }
function M.resolve(config, default_for, report)
	if type(config) ~= "table" or type(default_for) ~= "function" then
		error("The game chat vision needs a parsed configuration and the manifest defaults.")
	end
	local layout = type(config.layout) == "table" and config.layout or {}
	local apps = layout[LEAF.GAME_CHAT_VISION]
	if apps ~= nil then
		local valid = type(apps) == "table"
		if valid then
			for app, ref in pairs(apps) do
				if type(app) ~= "string" or app == "" or not M.valid_ref(ref) then valid = false end
			end
		end
		if not valid then
			if report then report({ "layout", LEAF.GAME_CHAT_VISION }, "the table holds something other than games to references") end
			apps = nil
		end
	end
	local entry = nil
	for _, feature in ipairs(require("settings.engine.features.manifest_data").features) do
		if feature.path == KEY.LAYOUT_GAME_CHAT_VISION_INTERVAL_MS then entry = feature end
	end
	if entry == nil then error("The manifest declares no layout.game_chat_vision_interval_ms.") end
	-- Any whole number between the menu's first and last presets.
	local presets = entry.preset_values
	local interval = layout[LEAF.GAME_CHAT_VISION_INTERVAL_MS]
	local allowed = type(interval) == "number" and interval == math.floor(interval)
		and interval >= presets[1] and interval <= presets[#presets]
	if interval ~= nil and not allowed then
		if report then report({ "layout", LEAF.GAME_CHAT_VISION_INTERVAL_MS }, "the value is not one of the intervals") end
	end
	if not allowed then interval = default_for(KEY.LAYOUT_GAME_CHAT_VISION_INTERVAL_MS) end
	local copy = {}
	for app, ref in pairs(apps or default_for(KEY.LAYOUT_GAME_CHAT_VISION)) do
		local item = {}
		for field, value in pairs(ref) do item[field] = value end
		copy[app] = item
	end
	return { apps = copy, interval_ms = interval }
end

--- The reference of a game, whatever case it was stored in off macOS.
--- @param settings table M.resolve's result.
--- @param platform string
--- @param app string|nil
--- @return table|nil ref
function M.ref_for(settings, platform, app)
	local key = GameKeys.app_key(platform, app)
	if key == nil then return nil end
	if settings.apps[key] ~= nil then return settings.apps[key] end
	if platform == "macos" then return nil end
	for name, ref in pairs(settings.apps) do
		if name:lower() == key then return ref end
	end
	return nil
end

--- Saves or removes a game's chat reference through a driver's publisher:
--- the one rule both Lua drivers' preferences apply.
--- @param settings table M.resolve's result.
--- @param platform string
--- @param app string The game's identity.
--- @param ref table|nil Its reference; nil stops detecting its chat.
--- @param publish function values -> boolean, the driver's preference write.
--- @param logger table The driver's logger.
--- @param log string The caller's log tag.
--- @return boolean committed
function M.set_reference(settings, platform, app, ref, publish, logger, log)
	local ok, values = pcall(M.write_values, settings, platform, app, ref)
	if not ok then
		logger.error(log, "Refused chat reference for %s: %s.", tostring(app), tostring(values))
		return false
	end
	return publish(values)
end

--- The game table after a game's reference is set or removed.
--- @param settings table M.resolve's result.
--- @param platform string
--- @param app string
--- @param ref table|nil nil removes the game's reference.
--- @return table values path -> value
function M.write_values(settings, platform, app, ref)
	local key = GameKeys.app_key(platform, app)
	if key == nil then error("A game identity is required to set its chat reference.") end
	if ref ~= nil and not M.valid_ref(ref) then error("Not a chat reference.") end
	local apps = {}
	for name, value in pairs(settings.apps) do
		if (platform == "macos" and name ~= key) or (platform ~= "macos" and name:lower() ~= key) then
			apps[name] = value
		end
	end
	if ref ~= nil then apps[key] = ref end
	return { [KEY.LAYOUT_GAME_CHAT_VISION] = apps }
end

--- The PNG file name of a game's reference: its identity with every character
--- outside letters, digits, dot, dash and underscore replaced.
--- @param platform string
--- @param app string
--- @return string
function M.image_name(platform, app)
	local key = GameKeys.app_key(platform, app)
	if key == nil then error("A game identity is required to name its chat reference.") end
	return (key:gsub("[^%w%._%-]", "_")) .. ".png"
end

--- The reference of a region the user drew over the game window.
--- @param selection table { x, y, width, height } in screen pixels.
--- @param frame table The game window { x, y, width, height } in screen pixels.
--- @param image string The PNG file name.
--- @return table|nil ref nil when the region is not inside the window.
--- @return string|nil reason
function M.ref_of_selection(selection, frame, image)
	if type(selection) ~= "table" or type(frame) ~= "table" or frame.width <= 0 or frame.height <= 0
		or selection.width <= 0 or selection.height <= 0 then
		return nil, M.REASON_OUTSIDE_WINDOW
	end
	if selection.x < frame.x or selection.y < frame.y or selection.x + selection.width > frame.x + frame.width
		or selection.y + selection.height > frame.y + frame.height then
		return nil, M.REASON_OUTSIDE_WINDOW
	end
	return {
		image = image,
		x = (selection.x - frame.x) / frame.width,
		y = (selection.y - frame.y) / frame.height,
		width = selection.width / frame.width,
		height = selection.height / frame.height,
	}
end

--- The screen rectangle of a reference's region in the game window as it is
--- now, slightly enlarged so a box drawn a few pixels off still matches, and
--- never outside the window.
--- @param ref table
--- @param frame table The game window { x, y, width, height } in screen pixels.
--- @param limits table M.limits's result.
--- @return table|nil rect { x, y, width, height } in whole pixels.
--- @return string|nil reason
function M.region(ref, frame, limits)
	if type(frame) ~= "table" or frame.width <= 0 or frame.height <= 0 then return nil, M.REASON_OUTSIDE_WINDOW end
	local margin_x = math.floor(ref.width * frame.width * 0.25 + 0.5)
	local margin_y = math.floor(ref.height * frame.height * 0.25 + 0.5)
	local left = math.max(frame.x, math.floor(frame.x + ref.x * frame.width + 0.5) - margin_x)
	local top = math.max(frame.y, math.floor(frame.y + ref.y * frame.height + 0.5) - margin_y)
	local right = math.min(frame.x + frame.width,
		math.floor(frame.x + (ref.x + ref.width) * frame.width + 0.5) + margin_x)
	local bottom = math.min(frame.y + frame.height,
		math.floor(frame.y + (ref.y + ref.height) * frame.height + 0.5) + margin_y)
	local rect = { x = left, y = top, width = right - left, height = bottom - top }
	if rect.width <= 0 or rect.height <= 0 then return nil, M.REASON_OUTSIDE_WINDOW end
	if rect.width * rect.height > limits.max_region_px then return nil, M.REASON_REGION_TOO_LARGE end
	return rect
end

--- Whether a reference's detector exists here.
--- @param ref table
--- @return boolean ok
--- @return string|nil reason
function M.detector_ok(ref)
	local detector = ref.detector or M.DETECTOR_TEMPLATE
	if M.DETECTORS[detector] then return true end
	return false, M.REASON_DETECTOR_UNAVAILABLE
end

-- The text of each refusal the menu shows: this module's own, the screen
-- vision service's shared with the anti-sleep, the Windows fullscreen one;
-- any other reads as the screen being unreadable.
local REASON_KEYS = {
	capture_permission_missing = "keepawake.reason.capture_permission_missing",
	capture_unavailable = "keepawake.reason.capture_unavailable",
	capture_fullscreen = "platform_reason.game_chat_vision_fullscreen",
	capture_refused = "menu.layout.game_chat_vision_reason.capture_refused",
	capture_empty = "menu.layout.game_chat_vision_reason.capture_empty",
	capture_wayland_region = "menu.layout.game_chat_vision_reason.capture_wayland_region",
	[M.REASON_REGION_TOO_LARGE] = "menu.layout.game_chat_vision_reason.region_too_large",
	[M.REASON_DETECTOR_UNAVAILABLE] = "menu.layout.game_chat_vision_reason.detector_unavailable",
	[M.REASON_OUTSIDE_WINDOW] = "menu.layout.game_chat_vision_outside",
}
M.REASON_FULLSCREEN = "capture_fullscreen"

--- The locale key of a refusal's text.
--- @param reason string
--- @return string key
function M.reason_key(reason)
	return REASON_KEYS[reason] or REASON_KEYS.capture_unavailable
end

--- A new tracker for the game in front.
--- @param interval_ms number The chosen interval.
--- @return table tracker
function M.new(interval_ms)
	if type(interval_ms) ~= "number" or interval_ms <= 0 then error("The game chat vision needs its interval.") end
	return { base_ms = interval_ms, interval_ms = interval_ms, seen = 0, unseen = 0, quiet_until = 0, refused = nil }
end

--- The keys changed the mode: the screen is not trusted for the grace.
--- @param tracker table
--- @param now number Milliseconds.
--- @param limits table
function M.key_changed(tracker, now, limits)
	tracker.quiet_until = now + limits.grace_ms
	tracker.seen, tracker.unseen = 0, 0
end

--- One look's outcome.
--- @param tracker table
--- @param state string The machine's state (GameChat.GAME, CHAT or NONE).
--- @param look table { visible = boolean } or { reason = string } for a refusal.
--- @param now number Milliseconds.
--- @param limits table
--- @return table outcome { visible = boolean|nil (the mode the screen asks for,
---   nil for none), stop = reason|nil (no more looks for this game) }
function M.observe(tracker, state, look, now, limits)
	if type(look) ~= "table" then error("A look needs its outcome.") end
	if look.reason ~= nil then
		tracker.refused = look.reason
		return { stop = look.reason }
	end
	if look.visible == true then
		tracker.seen, tracker.unseen = tracker.seen + 1, 0
	else
		tracker.seen, tracker.unseen = 0, tracker.unseen + 1
	end
	if now < tracker.quiet_until or state ~= GameChat.GAME and state ~= GameChat.CHAT then return {} end
	if state == GameChat.GAME and tracker.seen >= limits.confirmations then return { visible = true } end
	if state == GameChat.CHAT and tracker.unseen >= limits.confirmations then return { visible = false } end
	return {}
end

--- The wait before the next look, after one that took elapsed_ms.
--- @param tracker table
--- @param elapsed_ms number
--- @param limits table
--- @return number wait_ms
function M.next_delay(tracker, elapsed_ms, limits)
	if elapsed_ms > limits.budget_ms then
		tracker.interval_ms = math.min(tracker.interval_ms * 2, limits.max_interval_ms)
	elseif tracker.interval_ms > tracker.base_ms then
		tracker.interval_ms = math.max(tracker.base_ms, math.floor(tracker.interval_ms / 2))
	end
	return tracker.interval_ms
end

return M
