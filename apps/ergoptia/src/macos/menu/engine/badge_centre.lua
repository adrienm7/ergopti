--- menu/engine/badge_centre.lua

--- ==============================================================================
--- MODULE: Badge Centring Geometry
--- DESCRIPTION:
--- The pure arithmetic that centres the tray's header pill on the menu AppKit
--- really draws: where the pill goes once the open menu's width is measured,
--- how far from the middle a drawn pill stands, the identity of a root content
--- a measured width belongs to, and the persisted record of those widths.
---
--- FEATURES & RATIONALE:
--- 1. Measure, Do Not Estimate: NSMenu sizes its title column on the widest row
---    it draws, which the builder can only estimate (AppKit's glyph metrics, a
---    reading font, a styled hint, a row icon). Four photo calibrations of that
---    estimate each drifted (2026-11-24 to 2026-12-19, up to 13 points). The
---    open menu's width is measured instead (menu/ui/builder/badge_measure.lua)
---    and the pill is centred on it: only the state column on the left of the
---    image remains a constant.
--- 2. The Menu Keeps Its Width: a measured placement moves the pill inside the
---    image of the build that was measured. When the rows were estimated much
---    narrower than AppKit drew them, that image ends before the pill's place
---    (issue 122: a 459-point menu, an image of about 227): it grows to the
---    pill's right edge (image_reaching), which still ends inside the measured
---    title column, so the menu keeps the measured width.
--- 3. Keyed By What Sizes The Menu: a width belongs to the root rows' drawn
---    titles, icons and check marks, the row font, whether a row opens a submenu, the pill's
---    caption and the macOS version. Any other content is another key, so a
---    stale width is never applied to a menu it was not measured on.
--- 4. Bounded Record: the most recently used widths are kept, the oldest
---    dropped, so the persisted record cannot grow with every state.
--- 5. No platform call: the owner and its adapter (tray/adapters/menu_window.lua)
---    bring every native fact, so the portable suite drives each rule.
--- ==============================================================================

local M = {}

-- The sizes and tolerances, held once in _shared.
local Limits = require("menu.engine.badge_centring_limits")

--- The record's format version, part of every signature and of the stored text.
M.VERSION = 1

--- Widths kept in the persisted record.
M.MAX_ENTRIES = Limits.MAX_ENTRIES

--- How far, in points, two measurements of one menu may differ and still be
--- the same width (AppKit rounds a menu to whole backing pixels).
M.SAME_WIDTH_POINTS = Limits.SAME_WIDTH_POINTS

--- How far, in points, the pill's centre may stand from the menu's middle.
M.CENTRED_POINTS = Limits.CENTRED_POINTS

-- Widest menu AppKit draws on any screen, in points: a larger value is not a menu.
local MAX_MENU_POINTS = Limits.MAX_MENU_POINTS





-- ================================
-- ================================
-- ======= 1/ Pill Geometry =======
-- ================================
-- ================================

--- The narrowest image that reaches the right edge of a pill centered in a
--- measured menu. It ends inside the menu's title column as long as half the
--- pill is narrower than half the menu less its trailing columns, which holds
--- for every menu that was drawn around the pill.
--- @param menu_w any Measured width of the open menu, in points.
--- @param left number Width before the image: the menu's inset and state column.
--- @param pill_w number Width of the pill.
--- @return number canvas_w Whole points, 0 when menu_w is not a menu's width.
function M.image_reaching(menu_w, left, pill_w)
	if not M.plausible_width(menu_w) then return 0 end
	return math.ceil(menu_w / 2 - left + pill_w / 2)
end

--- Where the pill starts in its image so its centre is the menu's middle.
--- @param menu_w number Measured width of the open menu, in points.
--- @param left number Width before the image: the menu's inset and state column.
--- @param pill_w number Width of the pill.
--- @param canvas_w number Width of the image the pill is drawn in.
--- @return number|nil pill_x Nil when the inputs cannot describe a menu.
--- @return string|nil error Why no place was computed, or "clamped" when the
---   image is too narrow to hold the pill at the middle (pill_x is then the
---   nearest place inside the image).
function M.pill_x(menu_w, left, pill_w, canvas_w)
	local values = { menu_w, left, pill_w, canvas_w }
	for index = 1, 4 do
		local value = values[index]
		if type(value) ~= "number" or value ~= value or value < 0 then return nil, "invalid_geometry" end
	end
	if pill_w > canvas_w then return nil, "pill_wider_than_image" end
	local wanted = menu_w / 2 - left - pill_w / 2
	local placed = math.min(math.max(wanted, 0), canvas_w - pill_w)
	if math.abs(placed - wanted) > 1e-9 then return placed, "clamped" end
	return placed, nil
end

--- How far the pill's centre stands from the menu's middle.
--- @param menu_w number Measured width of the open menu, in points.
--- @param left number Width before the image: the menu's inset and state column.
--- @param pill_x number Where the pill starts in its image.
--- @param pill_w number Width of the pill.
--- @return number|nil offset Points, negative when the pill stands left of the
---   middle; nil when an input is not a number.
function M.offset(menu_w, left, pill_x, pill_w)
	local values = { menu_w, left, pill_x, pill_w }
	for index = 1, 4 do
		if type(values[index]) ~= "number" or values[index] ~= values[index] then return nil end
	end
	return left + pill_x + pill_w / 2 - menu_w / 2
end

--- Whether a measured width can be a menu's.
--- @param menu_w any Candidate width, in points.
--- @return boolean plausible
function M.plausible_width(menu_w)
	return type(menu_w) == "number" and menu_w == menu_w and menu_w > 0 and menu_w <= MAX_MENU_POINTS
end





-- ====================================
-- ====================================
-- ======= 2/ Content Signature =======
-- ====================================
-- ====================================

--- Hashes a text into 8 hexadecimal digits (two independent string hashes).
--- @param text string
--- @return string digest
local function digest(text)
	local a, b = 5381, 0
	for index = 1, #text do
		local byte = text:byte(index)
		a = (a * 33 + byte) % 65536
		b = (b * 65599 + byte) % 65536
	end
	return string.format("%04x%04x", a, b)
end

--- The identity of a root content: every fact that sizes the menu AppKit draws.
--- @param parts table { os = string, font = { name, size }|nil, submenu = boolean,
---   caption = string, rows = { { title = string, icon = number|nil, checked = boolean }, ... } }.
--- @return string|nil signature Nil when a part is missing.
--- @return string|nil error Why no signature was formed.
function M.signature(parts)
	if type(parts) ~= "table" or type(parts.os) ~= "string" or parts.os == ""
		or type(parts.caption) ~= "string" or type(parts.rows) ~= "table" then
		return nil, "incomplete_signature"
	end
	local font = parts.font
	local fields = {
		"v" .. M.VERSION, parts.os,
		type(font) == "table" and (tostring(font.name) .. "@" .. tostring(font.size)) or "system",
		parts.submenu and "submenu" or "flat", parts.caption,
	}
	for _, row in ipairs(parts.rows) do
		-- A check mark is part of the content: AppKit may draw the state column only for it.
		fields[#fields + 1] = tostring(row.title) .. "|" .. (row.icon and string.format("%.2f", row.icon) or "")
			.. "|" .. (row.checked and "on" or "")
	end
	local text = table.concat(fields, "\n")
	-- The content's length and four digests of its quarters keep two contents
	-- apart even when one quarter hashes alike.
	local quarter = math.ceil(#text / 4)
	local pieces = { string.format("%x", #text) }
	for index = 0, 3 do pieces[#pieces + 1] = digest(text:sub(index * quarter + 1, (index + 1) * quarter)) end
	return table.concat(pieces, "-"), nil
end





-- ===============================
-- ===============================
-- ======= 3/ Width Record =======
-- ===============================
-- ===============================

--- Creates an empty width record.
--- @return table record { entries = { [signature] = { menu_w, confirmed, seq } }, seq }
function M.new_record()
	return { entries = {}, seq = 0 }
end

--- The width measured for a content, nil when none was.
--- @param record table From new_record() or decode().
--- @param signature string
--- @return table|nil entry { menu_w, confirmed }
function M.lookup(record, signature)
	local entry = record.entries[signature]
	if entry == nil then return nil end
	return { menu_w = entry.menu_w, confirmed = entry.confirmed == true }
end

--- Records a measured width, dropping the least recently recorded content past
--- MAX_ENTRIES.
--- @param record table From new_record() or decode().
--- @param signature string
--- @param menu_w number Measured width, in points.
--- @param confirmed boolean Whether a build placed from this width measured it again.
--- @return boolean recorded False for an implausible width.
function M.store(record, signature, menu_w, confirmed)
	if type(signature) ~= "string" or signature == "" or not M.plausible_width(menu_w) then return false end
	record.seq = record.seq + 1
	record.entries[signature] = { menu_w = menu_w, confirmed = confirmed == true, seq = record.seq }
	local count, oldest, oldest_seq = 0, nil, math.huge
	for key, entry in pairs(record.entries) do
		count = count + 1
		if entry.seq < oldest_seq then oldest, oldest_seq = key, entry.seq end
	end
	if count > M.MAX_ENTRIES then record.entries[oldest] = nil end
	return true
end

--- What a new measurement of a content decides.
--- @param previous table|nil lookup() before this measurement.
--- @param placed_from number|nil The width the measured build placed its pill from.
--- @param menu_w number The width just measured.
--- @return boolean confirmed True when the build placed from a width that the
---   menu still has: the pill then stands where it was placed.
function M.confirms(previous, placed_from, menu_w)
	return previous ~= nil and type(placed_from) == "number"
		and math.abs(previous.menu_w - placed_from) <= 1e-9
		and math.abs(menu_w - placed_from) <= M.SAME_WIDTH_POINTS
end

--- Serialises a record as the stored value.
--- @param record table
--- @param encode function JSON encoder (core.text.engine.json.encode).
--- @return string text
function M.encode(record, encode)
	local list = {}
	for signature, entry in pairs(record.entries) do
		list[#list + 1] = { sig = signature, menu_w = entry.menu_w, confirmed = entry.confirmed, seq = entry.seq }
	end
	table.sort(list, function(a, b) return a.seq < b.seq end)
	return encode({ v = M.VERSION, entries = list })
end

--- Reads a stored value back into a record.
--- @param text any The stored value, nil when nothing was stored.
--- @param decode function JSON decoder (core.text.engine.json.decode).
--- @return table|nil record Nil when the value is not a record of this version.
--- @return string|nil error Why the value was refused.
function M.decode(text, decode)
	if text == nil then return M.new_record(), nil end
	if type(text) ~= "string" then return nil, "not_text" end
	local value = decode(text)
	if type(value) ~= "table" or value.v ~= M.VERSION or type(value.entries) ~= "table" then
		return nil, "unknown_format"
	end
	local record = M.new_record()
	for _, entry in ipairs(value.entries) do
		if type(entry) ~= "table" or type(entry.sig) ~= "string" or not M.plausible_width(entry.menu_w) then
			return nil, "malformed_entry"
		end
		M.store(record, entry.sig, entry.menu_w, entry.confirmed == true)
	end
	return record, nil
end

return M
