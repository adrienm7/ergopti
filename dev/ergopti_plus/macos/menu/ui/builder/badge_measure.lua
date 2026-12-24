--- menu/ui/builder/badge_measure.lua

--- ==============================================================================
--- MODULE: Badge Centring Owner
--- DESCRIPTION:
--- Measures the tray menu AppKit really draws and feeds its width back to the
--- header pill (menu/ui/builder/canvas_badge.lua), so the pill is centred on
--- the open menu whatever its rows, font or macOS version.
---
--- FEATURES & RATIONALE:
--- 1. Measured At Opening: a static menu tells nothing when it opens, so while
---    the current content has no confirmed width the tray is published in
---    hs.menubar's callback form (menu/ui/init.lua): AppKit calls it as the menu
---    opens, which arms one read of the open menu's frame a moment later
---    (tray/adapters/menu_window.lua). hs.timer runs in the run loop's common
---    modes, so the read happens while the menu tracks.
--- 2. Never Redrawn Open: the corrected build waits until the menu has closed
---    (on_settled), then rebuilds; an open menu never changes under the pointer.
--- 3. Confirmed Twice: the first build of a content places the pill from the
---    estimate; its measurement places the next build; a second measurement
---    that finds the same width confirms it, and the tray goes back to the
---    static form, which opens instantly. Each content costs two openings at
---    most, once: confirmed widths persist (Storage) across reloads.
--- 4. Fails Loudly: a menu that cannot be read, a width that will not settle,
---    or a record that cannot be stored is an error in the log, and the pill
---    keeps the estimated place for that content until the next session.
--- 5. One Owner: start() and stop() pair; a second start() is refused.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Centre = require("menu.engine.badge_centre")
local Limits = require("menu.engine.badge_centring_limits")
local Json   = require("core.text.engine.json")
local TableUtil = require("core.text.engine.table_util")
local Timings = require("core.timing.engine.timings")

local LOG = "menu.badge_measure"

--- The Storage key of the persisted widths.
M.STORAGE_KEY = Limits.STORAGE_KEY

-- Seconds between AppKit asking for the menu and the read of its window: the
-- window is ordered on screen once the callback has returned.
local MEASURE_DELAY_SEC = Timings.sec("ui", "menu_badge_measure_delay_ms")

-- Seconds between two checks that the measured menu has closed, and how many
-- checks are made before the owner stops waiting (ten minutes).
local CLOSE_POLL_SEC = Timings.sec("ui", "menu_badge_close_poll_ms")
local CLOSE_POLL_LIMIT = Timings.count("ui", "menu_badge_close_poll_limit")

-- Measurements of one content that may disagree before it is refused.
local MAX_ATTEMPTS = Limits.MAX_ATTEMPTS

-- Openings in a row that found no menu window before the content is refused.
local MAX_MISSES = Limits.MAX_MISSES

-- The live owner state, nil while stopped.
local _state = nil





-- ============================
-- ============================
-- ======= 1/ Lifecycle =======
-- ============================
-- ============================

--- Starts measuring the tray menu.
--- @param deps table { storage = { read_exact, set }, window = { root_menu_frame, os_version },
---   menubar = hs.menubar, schedule = { after, every, cancel }, on_settled = function }.
--- @return boolean started
function M.start(deps)
	if _state ~= nil then
		Logger.error(LOG, "Badge centring is already started; the second start is refused.")
		return false
	end
	if type(deps) ~= "table" or type(deps.storage) ~= "table" or type(deps.storage.read_exact) ~= "function"
		or type(deps.storage.set) ~= "function" or type(deps.window) ~= "table"
		or type(deps.window.root_menu_frame) ~= "function" or type(deps.window.os_version) ~= "function"
		or deps.menubar == nil or type(deps.schedule) ~= "table" or type(deps.schedule.after) ~= "function"
		or type(deps.schedule.every) ~= "function" or type(deps.schedule.cancel) ~= "function"
		or type(deps.on_settled) ~= "function" then
		Logger.error(LOG, "Badge centring refused to start: its dependencies are incomplete.")
		return false
	end
	local os_version = deps.window.os_version()
	if type(os_version) ~= "string" then
		Logger.error(LOG, "Badge centring refused to start: the macOS version cannot be read.")
		return false
	end
	local read, text = deps.storage.read_exact(M.STORAGE_KEY)
	local record, why = nil, "unreadable"
	if read then record, why = Centre.decode(text, Json.decode) end
	if record == nil then
		Logger.error(LOG, "The stored tray menu widths are discarded (%s); each content is measured again.", tostring(why))
		record = Centre.new_record()
	end
	_state = {
		deps = deps, os = os_version, record = record, build = nil,
		refused = {}, attempts = {}, misses = {}, last = nil,
		measure_timer = nil, close_timer = nil,
	}
	Logger.info(LOG, "Badge centring started (macOS %s, %d measured content(s)).", os_version,
		TableUtil.count(record.entries))
	return true
end

--- Stops measuring and cancels a pending read.
--- @return boolean stopped
function M.stop()
	if _state == nil then return true end
	local schedule = _state.deps.schedule
	local settled = true
	for _, field in ipairs({ "measure_timer", "close_timer" }) do
		if _state[field] ~= nil then
			if schedule.cancel(_state[field]) == false then settled = false end
			_state[field] = nil
		end
	end
	_state = nil
	if not settled then
		Logger.error(LOG, "Badge centring stopped, but a timer refused its cancellation.")
		return false
	end
	Logger.info(LOG, "Badge centring stopped.")
	return true
end

--- Whether the owner is started.
--- @return boolean started
function M.is_started() return _state ~= nil end





-- ==================================
-- ==================================
-- ======= 2/ Build Interface =======
-- ==================================
-- ==================================

--- The identity of a root content, with the macOS version this owner runs on.
--- @param parts table As badge_centre.signature takes it, without `os`.
--- @return string|nil signature
--- @return string|nil error
function M.signature(parts)
	if _state == nil then return nil, "not_started" end
	if type(parts) ~= "table" then return nil, "incomplete_signature" end
	return Centre.signature({ os = _state.os, font = parts.font, submenu = parts.submenu,
		caption = parts.caption, rows = parts.rows })
end

--- The measured width a build of this content places its pill from.
--- @param signature string|nil
--- @return table|nil entry { menu_w, confirmed }, nil when none applies.
function M.placement(signature)
	if _state == nil or signature == nil or _state.refused[signature] ~= nil then return nil end
	return Centre.lookup(_state.record, signature)
end

--- Records the build the tray is about to show.
--- @param build table { signature, canvas_w, pill_x, pill_w, left, placed_from }.
function M.note_build(build)
	if _state == nil then return end
	_state.build = build
end

--- Whether the next opening must be measured: the tray is then published in
--- the callback form, which tells when it opens.
--- @return boolean wanted
function M.wants_open()
	if _state == nil or _state.build == nil or _state.build.signature == nil then return false end
	local signature = _state.build.signature
	if _state.refused[signature] ~= nil then return false end
	local entry = Centre.lookup(_state.record, signature)
	return not (entry and entry.confirmed and _state.build.placed_from == entry.menu_w)
end





-- ==============================
-- ==============================
-- ======= 3/ Measurement =======
-- ==============================
-- ==============================

--- Refuses a content for this session: its pill keeps the place it has.
--- @param signature string
--- @param why string Closed reason.
local function refuse(signature, why)
	_state.refused[signature] = why
	Logger.error(LOG, "The tray menu cannot be measured (%s); the header pill keeps its estimated place.", why)
end

--- Persists the record.
local function persist()
	local text = Centre.encode(_state.record, Json.encode)
	if _state.deps.storage.set(M.STORAGE_KEY, text) ~= true then
		Logger.error(LOG, "The measured tray menu widths could not be stored; the next session measures again.")
	end
end

--- Waits for the measured menu to close, then hands the owner's result over.
local function wait_for_close()
	local polls = 0
	local state = _state
	local handle, committed
	handle, committed = state.deps.schedule.every(CLOSE_POLL_SEC, function()
		if _state ~= state then return end
		polls = polls + 1
		local frame = state.deps.window.root_menu_frame(state.deps.menubar)
		if frame ~= nil and polls < CLOSE_POLL_LIMIT then return end
		state.deps.schedule.cancel(handle)
		state.close_timer = nil
		if frame ~= nil then
			Logger.error(LOG, "The tray menu stayed open for ten minutes; the header pill is corrected at the next change.")
			return
		end
		Logger.debug(LOG, "Tray menu closed; the header pill is rebuilt.")
		state.deps.on_settled()
	end)
	if committed ~= true then
		Logger.error(LOG, "The tray menu close watch did not start; the header pill is corrected at the next change.")
		return
	end
	state.close_timer = handle
end

--- Reads the open menu and records its width.
--- @param signature string The content the opening showed.
local function measure(signature)
	_state.measure_timer = nil
	local build = _state.build
	if build == nil or build.signature ~= signature then
		Logger.debug(LOG, "The tray menu was rebuilt before its read; the next opening is read.")
		return
	end
	local frame, why = _state.deps.window.root_menu_frame(_state.deps.menubar)
	if frame == nil then
		local misses = (_state.misses[signature] or 0) + 1
		_state.misses[signature] = misses
		if why == "not_open" and misses < MAX_MISSES then
			Logger.warn(LOG, "The tray menu was not open when it was read; it is read at the next opening.")
			return
		end
		refuse(signature, tostring(why))
		_state.deps.on_settled()
		return
	end
	_state.misses[signature] = nil
	if not Centre.plausible_width(frame.w) then
		refuse(signature, "implausible_width")
		_state.deps.on_settled()
		return
	end
	local previous = Centre.lookup(_state.record, signature)
	local confirmed = Centre.confirms(previous, build.placed_from, frame.w)
	local offset = Centre.offset(frame.w, build.left, build.pill_x, build.pill_w)
	local attempts = (_state.attempts[signature] or 0) + 1
	_state.attempts[signature] = attempts
	Centre.store(_state.record, signature, frame.w, confirmed)
	persist()
	_state.last = { signature = signature, menu_w = frame.w, offset = offset, confirmed = confirmed }
	Logger.info(LOG, "Tray menu measured: %.1f pt wide, header pill %.1f pt from its middle (%s).",
		frame.w, offset or 0, confirmed and "confirmed" or "placed again at the next build")
	if confirmed and offset ~= nil and math.abs(offset) > Centre.CENTRED_POINTS then
		Logger.error(LOG, "The header pill stands %.1f pt from the middle of a menu of its measured width.", offset)
	end
	if not confirmed and attempts >= MAX_ATTEMPTS then refuse(signature, "unstable_width") end
	wait_for_close()
end

--- Called by the tray's callback form as AppKit opens the menu: arms one read.
function M.opened()
	if not M.wants_open() or _state.measure_timer ~= nil or _state.close_timer ~= nil then return end
	local signature = _state.build.signature
	local handle, committed = _state.deps.schedule.after(MEASURE_DELAY_SEC, function()
		if _state == nil then return end
		measure(signature)
	end)
	if committed ~= true then
		refuse(signature, "timer_refused")
		return
	end
	_state.measure_timer = handle
end

--- The live centring of the current build, for the field check.
--- @return table observation { state = "stopped"|"unbuilt"|"refused"|"pending"|"confirmed",
---   offset = number|nil, menu_w = number|nil, reason = string|nil }
function M.observation()
	if _state == nil then return { state = "stopped" } end
	local build = _state.build
	if build == nil or build.signature == nil then return { state = "unbuilt" } end
	local signature = build.signature
	if _state.refused[signature] ~= nil then return { state = "refused", reason = _state.refused[signature] } end
	local last = _state.last
	if last ~= nil and last.signature == signature and last.confirmed then
		return { state = "confirmed", offset = last.offset, menu_w = last.menu_w }
	end
	local entry = Centre.lookup(_state.record, signature)
	if entry and entry.confirmed and build.placed_from == entry.menu_w then
		return { state = "confirmed", menu_w = entry.menu_w,
			offset = Centre.offset(entry.menu_w, build.left, build.pill_x, build.pill_w) }
	end
	return { state = "pending" }
end

return M
