--- _shared/core/ui/engine/tooltip/caret.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Geometry (Shared)
--- DESCRIPTION:
--- The Lua port of _shared/core/ui/data/tooltip/caret.js, read by macOS and
--- Linux: one caret rectangle out of what an accessibility API answered, its
--- plausibility, and the per-process order of the caret sources.
---
--- WHY THE NEIGHBOUR CHARACTERS:
--- A collapsed caret range has no width, and Chromium, Electron and AppKit text
--- views at a line end answer its bounds with nothing, a zero-height box or the
--- origin. The previous character's right edge, or the next one's left edge,
--- stands in. The caller drops a previous character that is a line break: its
--- box lies on the line above.
---
--- Both drivers replay _shared/tests/corpus/tooltip/caret_vectors.json.
--- ==============================================================================

local M = {}




-- =============================================
-- =============================================
-- ======= 1/ Rectangles =======================
-- =============================================
-- =============================================

--- Whether a value is a finite number.
--- @param value any
--- @return boolean
local function is_finite(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

--- Whether a box can locate a caret: finite, a positive height, a non-negative
--- width, and not the all-zero origin providers return for "unknown".
--- @param box table|nil { x, y, w, h }
--- @return boolean
function M.is_usable_box(box)
	if type(box) ~= "table" then return false end
	if not (is_finite(box.x) and is_finite(box.y) and is_finite(box.w) and is_finite(box.h)) then return false end
	if box.h <= 0 or box.w < 0 then return false end
	return not (box.x == 0 and box.y == 0)
end

--- The caret rectangle from the collapsed range's box and its neighbours'.
--- @param caret table|nil Box of the collapsed range.
--- @param previous table|nil Box of the character before (nil for a line break).
--- @param next_box table|nil Box of the character after.
--- @return table|nil { x, y, w = 0, h, from }
function M.rect_from_boxes(caret, previous, next_box)
	if M.is_usable_box(caret) then
		return { x = caret.x, y = caret.y, w = 0, h = caret.h, from = "caret" }
	end
	if M.is_usable_box(previous) then
		return { x = previous.x + previous.w, y = previous.y, w = 0, h = previous.h, from = "previous" }
	end
	if M.is_usable_box(next_box) then
		return { x = next_box.x, y = next_box.y, w = 0, h = next_box.h, from = "next" }
	end
	return nil
end

--- Whether a caret rectangle may place the tooltip.
--- @param rect table|nil { x, y, w, h }
--- @param frame table|nil Focused window { x, y, w, h }; nil when unknown.
--- @param max_height number Shared max_caret_height, in the rect's units.
--- @return boolean
function M.is_plausible(rect, frame, max_height)
	if not M.is_usable_box(rect) or rect.h > max_height then return false end
	if type(frame) ~= "table" or type(frame.x) ~= "number" then return true end
	local slack = max_height
	local mid_y = rect.y + rect.h / 2
	return rect.x >= frame.x - slack and rect.x <= frame.x + frame.w + slack
		and mid_y >= frame.y - slack and mid_y <= frame.y + frame.h + slack
end




-- =============================================
-- =============================================
-- ======= 2/ Source order =====================
-- =============================================
-- =============================================

--- The sources in asking order: the remembered one first, then the default order.
--- @param layers table Default order (array of names).
--- @param learned string|nil Remembered source of the process.
--- @return table
function M.order_layers(layers, learned)
	local known = false
	for _, layer in ipairs(layers) do
		if layer == learned then known = true end
	end
	local ordered = {}
	if known then ordered[1] = learned end
	for _, layer in ipairs(layers) do
		if not (known and layer == learned) then ordered[#ordered + 1] = layer end
	end
	return ordered
end

--- The remembered source, or nil once older than the TTL.
--- @param entry table|nil { layer, at_ms }
--- @param now_ms number Monotonic now.
--- @param ttl_ms number [tooltip] caret_layer_memory_ms.
--- @return string|nil
function M.learned_layer(entry, now_ms, ttl_ms)
	if type(entry) ~= "table" or type(entry.layer) ~= "string" or not is_finite(entry.at_ms) then return nil end
	local age = now_ms - entry.at_ms
	if age >= 0 and age < ttl_ms then return entry.layer end
	return nil
end




-- =============================================
-- =============================================
-- ======= 3/ Per-process memory ===============
-- =============================================
-- =============================================

--- A bounded per-process memory of the source that last answered.
--- @param ttl_ms number Lifetime of one entry.
--- @param clock function Monotonic milliseconds.
--- @return table { order(key, layers), remember(key, layer), forget(key) }
function M.new_memory(ttl_ms, clock)
	assert(type(ttl_ms) == "number" and ttl_ms > 0, "caret memory needs a positive TTL")
	assert(type(clock) == "function", "caret memory needs a clock")
	local entries = {}
	local memory = {}
	function memory.order(key, layers)
		local entry = key ~= nil and entries[key] or nil
		local learned = M.learned_layer(entry, clock(), ttl_ms)
		if entry and not learned then entries[key] = nil end
		return M.order_layers(layers, learned)
	end
	function memory.remember(key, layer)
		if key == nil then return end
		local now = clock()
		-- Expired entries go on each write, so a long session that meets many
		-- processes keeps only the ones seen within the TTL.
		for other, entry in pairs(entries) do
			if not M.learned_layer(entry, now, ttl_ms) then entries[other] = nil end
		end
		entries[key] = { layer = layer, at_ms = now }
	end
	function memory.forget(key)
		if key ~= nil then entries[key] = nil end
	end
	return memory
end

return M
