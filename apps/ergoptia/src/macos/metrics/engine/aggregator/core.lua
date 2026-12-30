--- metrics/engine/aggregator/core.lua

--- ==============================================================================
--- MODULE: Aggregator Core — Constants, Helpers, Batch Management
--- DESCRIPTION:
--- Exports all timing constants, pure helper utilities, per-tick batch
--- management, and the N-gram context accessors used by the aggregator
--- sub-modules. This module owns the mutable state singleton via
--- aggregator/state.lua (Lua module cache guarantees a single shared table).
---
--- MIRRORS: windows/metrics/engine/walker/walker_core.ahk
--- ==============================================================================

local M = {}

local hs      = hs
local utf8    = utf8
local JsonCodec = require("core.fs.adapters.json_codec")
local Logger  = require("core.logger.engine.logger")
local Paths   = require("core.fs.engine.paths")
local Timings = require("core.timing.engine.timings")
local KUtils    = require("metrics.engine.utils")
local AggHelper = require("metrics.engine.aggregator.helpers")
local Walker    = require("metrics.engine.walker.walker")
local LOG       = "keystats.aggregator"
local media_policy = nil
local media_policy_loading, media_policy_handle = false, nil

--- Loads the reviewed media catalogue for admitted raw replay only.
---@return table policy
function M.media_policy()
	if media_policy then return media_policy end
	assert(not media_policy_loading and media_policy_handle == nil, "Media catalogue preparation or cleanup remains pending")
	media_policy_loading = true
	local opened, file = pcall(io.open, Paths.shared("layouts/data/keycodes/metrics_media_keys.json"), "r")
	if not opened then error("Media catalogue acquisition failed", 0) end
	if not file then media_policy_loading = false; error("Media catalogue is unavailable", 0) end
	media_policy_handle = file -- Retain the exact acquired handle before read or close.
	local read, content = pcall(file.read, file, "*a")
	local closed, accepted = pcall(file.close, file)
	if not closed or accepted ~= true then error("Media catalogue cleanup remains pending", 0) end
	media_policy_handle, media_policy_loading = nil, false
	assert(read and type(content) == "string", "Media catalogue read failed")
	local catalogue, decode_error = JsonCodec.decode(content)
	assert(not decode_error and type(catalogue) == "table", "Media catalogue is invalid")
	media_policy = require("metrics.engine.media.store").policy(catalogue)
	return media_policy
end

local S = require("metrics.engine.aggregator.state")





-- ============================
-- ============================
-- ======= 1/ Constants =======
-- ============================
-- ============================

-- The keystroke-timing thresholds below come from the shared cross-driver
-- registry ([keystats]) so the AHK and macOS keystatss classify identically.
--- Threshold separating "active typing" from "thinking pauses".
local THINK_PAUSE_THRESHOLD_MS = Timings.ms("keystats", "think_pause_ms")

--- A pause longer than this between keystrokes breaks N-gram continuity.
local MAX_KEYSTROKE_DELAY_MS = Timings.ms("keystats", "max_keystroke_delay_ms")

--- A "burst" closes when the inter-keydown gap exceeds this.
local BURST_GAP_MS = Timings.ms("keystats", "burst_gap_ms")

--- A "session" closes when the inter-keydown gap exceeds this (5 min).
local SESSION_GAP_MS = Timings.ms("keystats", "session_gap_ms")

--- Auto-repeat detection threshold (macOS auto-repeat fires every ~30 ms).
local AUTO_REPEAT_MAX_DELAY_MS = Timings.ms("keystats", "auto_repeat_max_delay_ms")

--- Tap vs hold threshold for kc_hold tracking.
local HOLD_THRESHOLD_MS = Timings.ms("keystats", "hold_threshold_ms")

--- Emergency-only fallback used when the shared azerty.json catalogue cannot
--- be read/parsed, so a transient I/O failure degrades streak-tracking
--- accuracy instead of crashing the aggregator. It names every AggHelper.CONTENT_KCS.
local FALLBACK_KC_TO_FINGER = {
	[0]="r_pinky",[1]="r_ring",[2]="r_mid",[3]="r_idx",[4]="l_idx",[5]="r_idx",
	[6]="r_ring",[7]="r_mid",[8]="r_idx",[9]="r_idx",[10]="r_pinky",[11]="r_idx",
	[12]="r_pinky",[13]="r_ring",[14]="r_mid",[15]="r_idx",[16]="l_idx",[17]="r_idx",
	[18]="r_pinky",[19]="r_ring",[20]="r_mid",[21]="r_idx",[22]="l_idx",[23]="r_idx",
	[24]="l_pinky",[25]="l_ring",[26]="l_idx",[27]="l_pinky",[28]="l_mid",[29]="l_pinky",[30]="l_pinky",
	[31]="l_ring",[32]="l_idx",[33]="l_pinky",[34]="l_mid",[35]="l_pinky",
	[37]="l_ring",[38]="l_idx",[39]="l_pinky",[40]="l_mid",[41]="l_pinky",[42]="l_pinky",
	[43]="l_mid",[44]="l_pinky",[45]="l_idx",[46]="l_idx",[47]="l_ring",[50]="r_pinky",
}

--- Reads the shared azerty.json keycode catalogue (the same file the JS
--- typing-heatmap's KEYCODE_DATA is generated from, DC-1) and returns a
--- {kc=finger} lookup restricted to AggHelper.CONTENT_KCS, or nil on failure.
--- @return table<number,string>|nil
local function load_shared_kc_to_finger()
	local path = Paths.shared("layouts/data/keycodes/azerty.json")
	if type(path) ~= "string" or path == "" then return nil end
	local fh = io.open(path, "r")
	if not fh then return nil end
	local content = fh:read("*a")
	fh:close()
	if type(content) ~= "string" or content == "" then return nil end
	-- Strip a leading UTF-8 BOM before native JSON decoding.
	if content:sub(1, 3) == "\239\187\191" then content = content:sub(4) end
	local data, decode_error = JsonCodec.decode(content)
	if decode_error or type(data) ~= "table" or type(data.keys) ~= "table" then return nil end

	local wanted = {}
	for _, kc in ipairs(AggHelper.CONTENT_KCS) do wanted[kc] = true end

	local out = {}
	for _, entry in ipairs(data.keys) do
		if type(entry) == "table" and wanted[entry.kc] and type(entry.finger) == "string" then
			out[entry.kc] = entry.finger
		end
	end
	return out
end

--- macOS virtual-keycode → finger column, derived from the shared azerty.json
--- catalogue instead of a hand-copied literal (DC-1). Restricted to AggHelper.CONTENT_KCS.
local KC_TO_FINGER = load_shared_kc_to_finger()
if not KC_TO_FINGER or next(KC_TO_FINGER) == nil then
	Logger.warn(LOG, "Shared azerty.json keycode catalogue unreadable — using emergency fallback finger map.")
	KC_TO_FINGER = FALLBACK_KC_TO_FINGER
end

-- What events.lua, physical.lua and sql.lua read.
M.HOLD_THRESHOLD_MS     = HOLD_THRESHOLD_MS
M.TITLE_CAP_PER_APP_DAY = AggHelper.TITLE_CAP_PER_APP_DAY
M.KC_TO_FINGER          = KC_TO_FINGER

--- The shared walker (_shared/metrics/engine/walker/walker.lua), keyed on the macOS
--- virtual keycode a typed keystroke carries in meta.kc.
M.walker = Walker.new({
	timings = {
		max_keystroke_delay_ms   = MAX_KEYSTROKE_DELAY_MS,
		think_pause_ms           = THINK_PAUSE_THRESHOLD_MS,
		burst_gap_ms             = BURST_GAP_MS,
		session_gap_ms           = SESSION_GAP_MS,
		auto_repeat_max_delay_ms = AUTO_REPEAT_MAX_DELAY_MS,
	},
	finger_of = function(_char, meta)
		return type(meta.kc) == "number" and KC_TO_FINGER[meta.kc] or nil
	end,
})





-- =========================
-- =========================
-- ======= 2/ Guards =======
-- =========================
-- =========================

--- Guards public functions against being called before M.init().
--- @param func_name string Name of the calling function for the error log.
--- @return boolean False if not yet initialized.
function M.require_init(func_name)
	if not S.initialized then
		Logger.error(LOG, "'%s' called before M.init() — module non-functional.", func_name)
		return false
	end
	return true
end

--- Returns today's "YYYY-MM-DD" date string.
--- @return string Current date.
function M.today()
	return os.date("%Y-%m-%d")
end





-- ===================================
-- ===================================
-- ======= 3/ Batch Management =======
-- ===================================
-- ===================================

--- Ensure S.agg_batch is ready; called lazily from walk functions.
function M.ensure_batch()
	if not S.agg_batch then S.agg_batch = AggHelper.new_batch() end
end

--- Public reset used by M.init and by the log manager on day rollover.
function M.reset_batch()
	S.agg_batch = AggHelper.new_batch()
end

--- True when any leaf delta remains after a flush attempt. Nested ngram maps
--- keep empty table shells, so this intentionally walks to scalar leaves.
---@return boolean
function M.has_pending_batch()
	local function has_value(value)
		if type(value) ~= "table" then return true end
		for _, child in pairs(value) do
			if has_value(child) then return true end
		end
		return false
	end
	return type(S.agg_batch) == "table" and has_value(S.agg_batch)
end

--- Return the ngram context table so the log manager can serialise it.
--- @return table The live S.ngram_ctx table (may be nil before first event).
function M.get_ngram_ctx()
	return S.ngram_ctx
end

--- Restore the ngram context from a decoded JSON table (called on startup).
--- @param ctx table Previously serialised context, or {} on a fresh start.
function M.set_ngram_ctx(ctx)
	S.ngram_ctx = (type(ctx) == "table") and ctx or {}
end

--- Reset the ngram context (called on day rollover).
function M.reset_ngram_ctx()
	S.ngram_ctx = {}
end

--- Temporarily select the device partition written by flush(). Cache recovery
--- replays one device at a time; keeping this setter here avoids duplicating
--- the walker for foreign ledgers while preserving normal live ingestion.
---@param device_id string
function M.set_device_id(device_id)
	if type(device_id) == "string" and device_id ~= "" then
		S.device_id = device_id
	end
end

--- Return the active aggregate partition. Exposed so cache recovery can restore
--- the local device after a multi-device replay.
---@return string|nil
function M.get_device_id()
	return S.device_id
end





-- ===============================
-- ===============================
-- ======= 4/ Walk Helpers =======
-- ===============================
-- ===============================

--- Delegates to the shared keystats/utils module.
function M.gc(tbl, k, default)
	return KUtils.gc(tbl, k, default)
end

--- Delegates to the shared keystats/aggregator_helpers module.
function M.get_app_ctx(app)
	if not S.ngram_ctx then S.ngram_ctx = {} end
	return AggHelper.get_app_ctx(S.ngram_ctx, app)
end

--- Delegates to the shared keystats/aggregator_helpers module.
function M.bump_app_day(date_str, app, field, value)
	AggHelper.bump_app_day(S.agg_batch, date_str, app, field, value)
end





-- ================================
-- ================================
-- ======= 5/ Burst Helpers =======
-- ================================
-- ================================

--- Delegates to the shared keystats/aggregator_helpers module.
function M.finalize_burst(date_str, app, b)
	AggHelper.finalize_burst(S.agg_batch, date_str, app, b, AggHelper.MIN_BURST_FOR_CPM)
end

return M
