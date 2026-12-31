--- metrics/adapters/dock_frame.lua

--- ==============================================================================
--- MODULE: Dock Frame Reader (macOS)
--- DESCRIPTION:
--- Reads where the Dock is drawn, for the WPM widget's default place beside it
--- (wpm_widget_model.dock_placement): the frame of the Dock's tile list, read
--- through Accessibility, in the same top-left-origin coordinates as
--- hs.screen frames.
---
--- FEATURES & RATIONALE:
--- 1. Geometry, not preferences: the Dock's frame already reflects its tile
---    size, orientation and the apps it holds, and an auto-hidden or side Dock
---    shows in the screen's visible frame (no bottom band). Reading the
---    com.apple.dock defaults would need a subprocess on the widget's refresh
---    path and would still not give the Dock's width.
--- 2. Cached per screen geometry: the frame is read again when the screen's
---    full or visible frame changes (another screen, a display reconfiguration,
---    a Dock preference that moves or resizes it) and at most once per
---    [ui] wpm_dock_recheck_ms otherwise (an app added to the Dock widens it).
---    The widget asks only while it is shown, so a hidden widget reads nothing.
--- 3. Bounded: every Accessibility request gives up after
---    [ui] wpm_dock_ax_timeout_ms, so a busy Dock cannot stall the run loop.
--- 4. A failed read is a reason, never a guess: the caller falls back to a
---    place that cannot overlap the Dock and logs why.
--- ==============================================================================

local M = {}

local hs = hs

local RunningApplication = require("platform.focus.running_application")

local DOCK_BUNDLE_ID = require("core.text._generated.identifiers").macos_host.dock_bundle_id
local LIST_ROLE = "AXList"




-- =================================
-- =================================
-- ======= 1/ Accessibility read ===
-- =================================
-- =================================

local function finite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

--- A { x, y, w, h } rectangle from an AXFrame, or from AXPosition and AXSize.
--- @param element userdata The Dock's tile list.
--- @return table|nil frame
local function element_frame(element)
	local frame = element:attributeValue("AXFrame")
	if type(frame) == "table" and finite(frame.x) and finite(frame.y) and finite(frame.w) and finite(frame.h) then
		return { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
	end
	local position, size = element:attributeValue("AXPosition"), element:attributeValue("AXSize")
	if type(position) == "table" and type(size) == "table" and finite(position.x) and finite(position.y)
		and finite(size.w) and finite(size.h) then
		return { x = position.x, y = position.y, w = size.w, h = size.h }
	end
	return nil
end

--- Reads the Dock's tile list frame through Accessibility.
--- @param timeout_s number The Accessibility messaging timeout, in seconds.
--- @return table|nil frame, string|nil reason
local function read_dock_frame(timeout_s)
	local app = RunningApplication.by_bundle_id(DOCK_BUNDLE_ID)
	if not app then return nil, "the Dock is not running" end
	local root = hs.axuielement.applicationElement(app)
	if not root then return nil, "the Dock has no Accessibility element" end
	root:setTimeout(timeout_s)
	for _, child in ipairs(root:attributeValue("AXChildren") or {}) do
		child:setTimeout(timeout_s)
		if child:attributeValue("AXRole") == LIST_ROLE then
			local frame = element_frame(child)
			if not frame then return nil, "the Dock's tile list has no frame" end
			return frame
		end
	end
	return nil, "the Dock has no tile list"
end




-- ====================================
-- ====================================
-- ======= 2/ Cached reader ===========
-- ====================================
-- ====================================

--- Creates a cached Dock frame reader. The caller owns it: one per widget.
--- @param opts table { recheck_s, timeout_s, now, read }
---   recheck_s number — the longest a frame is reused for one screen geometry.
---   timeout_s number — the Accessibility timeout.
---   now fun():number — optional; a monotonic clock in seconds (hs.timer by default).
---   read fun(timeout_s):table|nil,string|nil — optional; the Accessibility read.
--- @return table reader { frame(screen_key), invalidate() }
function M.new(opts)
	assert(type(opts) == "table" and type(opts.recheck_s) == "number" and opts.recheck_s > 0
		and type(opts.timeout_s) == "number" and opts.timeout_s > 0
		and (opts.now == nil or type(opts.now) == "function"),
		"the Dock frame reader needs a positive recheck and a positive timeout")
	local read = opts.read or read_dock_frame
	local now_s = opts.now or function() return hs.timer.absoluteTime() / 1000000000 end
	local cached = nil -- { key, at, frame, reason }
	local reader = {}

	--- The Dock's frame for this screen geometry, read again when it changed
	--- or the last read is older than recheck_s.
	--- @param screen_key string Identifies the screen's full and visible frames.
	--- @return table|nil frame, string|nil reason
	function reader.frame(screen_key)
		local now = now_s()
		if cached and cached.key == screen_key and now - cached.at < opts.recheck_s then
			return cached.frame, cached.reason
		end
		local ok, frame, reason = pcall(read, opts.timeout_s)
		if not ok then frame, reason = nil, "the Accessibility read failed: " .. tostring(frame) end
		cached = { key = screen_key, at = now, frame = frame, reason = reason }
		return frame, reason
	end

	--- Forgets the cached frame: the next frame() reads the Dock again.
	function reader.invalidate()
		cached = nil
	end

	return reader
end

--- The key of a screen's geometry, for frame(): a change of screen, of display
--- configuration or of the Dock's reserved room changes it.
--- @param full table { x, y, w, h }
--- @param visible table { x, y, w, h }
--- @return string
function M.screen_key(full, visible)
	return string.format("%g,%g,%g,%g|%g,%g,%g,%g", full.x, full.y, full.w, full.h,
		visible.x, visible.y, visible.w, visible.h)
end

return M
