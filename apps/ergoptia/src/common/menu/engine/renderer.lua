--- common/menu/engine/renderer.lua

--- ==============================================================================
--- MODULE: Manifest Menu Renderer (shared)
--- DESCRIPTION:
--- Generic manifest-driven menu builder for the Lua drivers. Reads a ``*_menu``
--- array from ``menu_manifest.json`` and constructs a menu items table,
--- dispatching each item type to the appropriate render function.
---
--- WHY THIS IS SHARED AND WHAT MADE IT LOOK OTHERWISE.
--- It lived in ``macos/menu/engine/manifest_menu.lua``, 561 lines, and read as a
--- Hammerspoon module: its docstrings say "hs.menubar item table" throughout.
--- It made exactly ONE Hammerspoon call — ``hs.json.decode`` — and the "hs.menubar
--- item table" is a plain Lua table of ``{title, fn, menu, checked, disabled}``.
--- The naming is what made a platform-neutral tree walker look platform-bound.
---
--- Two things genuinely were bound, and both are now parameters:
---   1. The JSON decoder, injected exactly as ``platform/input/keycodes/evdev.lua`` injects one,
---      so macOS keeps C-speed ``hs.json.decode`` on its boot path and Linux
---      passes the pure-Lua ``require("core.text.engine.json").decode``.
---   2. THE PLATFORM TOKEN. The original hardcoded ``is_for_hs(item)`` in the
---      middle of the build loop, and a first plan to extract this module missed
---      it and declared lines 93-559 "verbatim". Followed literally, Linux would
---      have rendered the macOS projection and silently dropped ``kanata``,
---      ``updates`` and ``apps`` — the exact three rows the top-level parity gate
---      was written to expose. AutoHotkey hardcodes its own token the same way
---      (``_MI_IsForAhk``), which is the concrete reason the two 561-line files
---      were never shareable as written.
---
--- FEATURES & RATIONALE:
--- 1. Single renderer: every submenu is built by the same loop — structure lives
---    in the manifest, not in per-submenu Lua code.
--- 2. No escape hatch: the retired ``dynamic`` type handed a row back to the
---    caller, and the menu compiler refuses it now. A row whose contents are
---    runtime data is a ``list``, whose provider returns DATA drawn here; only the
---    legacy ``action`` type still hands its id to a caller handler.
--- 3. A FACTORY, not a singleton. Each driver builds one instance at require
---    time. An ``M.init``-style singleton would have to warn-and-ignore a second
---    call per the module-init convention, and the test harness legitimately
---    re-configures with fresh stubs — which is precisely the case that
---    convention makes impossible. ``hotstring_engine`` is the precedent.
--- ==============================================================================

local M = {}
local TextUtils = require("core.text.engine.utils_core")
local Separators = require("menu.engine.separators")
local MenuItemRef = require("menu.engine.item_ref")
local WholeFile = require("core.fs.engine.whole_file")

-- Built row -> the menu item reference naming it, shared by every instance.
local _row_refs = require("menu.engine.rows.row_refs")
local RowEntries = require("menu.engine.rows.row_entries")
-- What each OS capability a feature requires answers now, shared by every instance.
local Capabilities = require("menu.engine.capabilities")

--- Captures plain source records and callback maps before a reasoned group calls native owners.
local function reasoned_group_snapshot(value, seen)
	if type(value) ~= "table" then return { value = value } end
	if getmetatable(value) ~= nil then return nil end
	seen = seen or {}
	if seen[value] then return seen[value] end
	local receipt = { value = value, fields = {} }
	seen[value] = receipt
	for key, field in next, value do
		local captured = reasoned_group_snapshot(field, seen)
		if not captured then return nil end
		receipt.fields[key] = captured
	end
	return receipt
end

--- Pure final validation; no native getter follows this comparison.
local function reasoned_group_current(receipt, seen)
	if not receipt then return false end
	if receipt.fields == nil then return true end
	local value = receipt.value
	if getmetatable(value) ~= nil then return false end
	seen = seen or {}
	if seen[receipt] then return true end
	seen[receipt] = true
	for key, field in next, value do
		local captured = rawget(receipt.fields, key)
		if not captured or not rawequal(field, captured.value) then return false end
	end
	for key, captured in next, receipt.fields do
		if not rawequal(rawget(value, key), captured.value) or not reasoned_group_current(captured, seen) then return false end
	end
	return true
end

local utf8_length = require("core.lifecycle.engine.compat.utf8").len
local LabelValue = require("core.i18n.engine.label_value")

-- Literal command decoration does not interpret percent bytes or native data.
local function command_literal_prefix(item)
	if type(item) ~= "table" then return nil end
	local prefix = rawget(item, "label_prefix")
	if prefix == nil then return "" end
	if rawget(item, "type") ~= "command" or type(prefix) ~= "string"
		or prefix:find("[%z\1-\31\127]") or utf8_length(prefix) == nil then return nil end
	return prefix
end

-- The caption value is literal data; percent escapes belong to the translation.
local function caption_format(format, value)
	if type(format) ~= "string" then return nil, false end
	local parts, found, index = {}, false, 1
	while index <= #format do
		local character = format:sub(index, index)
		local following = format:sub(index + 1, index + 1)
		if character == "%" and following == "%" then
			parts[#parts + 1], index = "%", index + 2
		elseif character == "%" and following == "s" then
			parts[#parts + 1], found, index = value, true, index + 2
		else
			parts[#parts + 1], index = character, index + 1
		end
	end
	return table.concat(parts), found
end

-- Ordered typed values consume the original translated format without interpreting native bytes.
local function caption_values(format, values)
	if type(format) ~= "string" or type(values) ~= "table" or getmetatable(values) ~= nil then return nil end
	local count, maximum = 0, 0
	for key, value in next, values do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 or type(value) ~= "string" then return nil end
		count, maximum = count + 1, math.max(maximum, key)
	end
	if count == 0 or count ~= maximum then return nil end
	local parts, index, argument = {}, 1, 1
	while index <= #format do
		local character, following = format:sub(index, index), format:sub(index + 1, index + 1)
		if character == "%" and following == "%" then
			parts[#parts + 1], index = "%", index + 2
		elseif character == "%" and following == "s" then
			if values[argument] == nil then return nil end
			parts[#parts + 1], argument, index = values[argument], argument + 1, index + 2
		elseif character == "%" then return nil
		else parts[#parts + 1], index = character, index + 1 end
	end
	if argument ~= count + 1 then return nil end
	return table.concat(parts)
end

-- Explicit numbered captions retain the original one-value format without interpreting native bytes.
local function read_numbered_caption(item, getters, i18n)
	if item.caption_format ~= "numbered" or (item.type ~= "command" and item.type ~= "group")
		or type(item.id) ~= "string" or item.id == "" or type(item.i18n) ~= "string" or item.i18n == ""
		or type(item.caption_getter) ~= "string" or item.caption_getter == ""
		or item.caption_getters ~= nil or item.caption_source ~= nil or item.caption_layout ~= nil
		or item.caption_joiner ~= nil or item.label_prefix ~= nil or item.reason_key ~= nil
		or item.disabled_reason_key ~= nil or type(getters) ~= "table" or type(getters[item.caption_getter]) ~= "function" then return nil end
	local title = i18n.get(item.i18n)
	if type(title) ~= "string" or title == item.i18n or not title:find("{1}", 1, true)
		or title:find("[%z\1-\31\127]") or utf8_length(title) == nil then return nil end
	local remainder = title:gsub("{1}", "")
	if remainder:find("[{}]") then return nil end
	local ok, value = pcall(getters[item.caption_getter])
	if not ok or type(value) ~= "string" or value:find("[%z\1-\31\127]") or utf8_length(value) == nil then return nil end
	return (title:gsub("{1}", function() return value end))
end

-- A record caption remains literal native data; the declaration owns its kind and policy.
local function read_native_caption(item, getters)
	if item.caption_source ~= "native" or (item.type ~= "check" and item.type ~= "group")
		or item.i18n ~= nil or item.caption_getters ~= nil or item.label_prefix ~= nil
		or item.reason_key ~= nil or item.disabled_reason_key ~= nil or item.unavailable ~= "hide"
		or (item.caption_layout ~= nil or item.caption_joiner ~= nil) or type(item.caption_getter) ~= "string" or item.caption_getter == ""
		or type(getters) ~= "table" or type(getters[item.caption_getter]) ~= "function" then return nil end
	local ok, title = pcall(getters[item.caption_getter])
	if not ok or type(title) ~= "string" or title == "" or title:find("[%z\1-\31\127]") or utf8_length(title) == nil then return nil end
	if item.caption_count_getter ~= nil or item.caption_count_format ~= nil then
		if item.type ~= "group" or type(item.caption_count_getter) ~= "string" or item.caption_count_getter == ""
			or type(item.caption_count_format) ~= "string" or item.caption_count_format:find("[%z\1-\31\127]")
			or type(getters[item.caption_count_getter]) ~= "function" then return nil end
		local count_ok, count = pcall(getters[item.caption_count_getter])
		if not count_ok or type(count) ~= "string" or count == "" or count:find("[%z\1-\31\127]")
			or utf8_length(count) == nil then return nil end
		return caption_values(item.caption_count_format, { title, count })
	end
	return title
end

local function read_caption_values(item, getters, i18n)
	local names = item.caption_getters
	if item.caption_getter ~= nil or item.caption_source ~= nil or item.caption_layout ~= nil or item.caption_joiner ~= nil
		or not ({command = true, check = true, group = true, label = true})[item.type]
		or type(item.id) ~= "string" or item.id == "" or type(item.i18n) ~= "string" or item.i18n == ""
		or type(names) ~= "table" or getmetatable(names) ~= nil then return nil end
	local count, maximum = 0, 0
	for index, name in next, names do
		if type(index) ~= "number" or index < 1 or index % 1 ~= 0 or type(name) ~= "string" or name == ""
			or type(getters[name]) ~= "function" then return nil end
		count, maximum = count + 1, math.max(maximum, index)
	end
	if count == 0 or count ~= maximum then return nil end
	local values = {}
	for index, name in ipairs(names) do
		local ok, value = pcall(getters[name])
		if not ok or type(value) ~= "string" then return nil end
		values[index] = value
	end
	return caption_values(i18n.get(item.i18n), values)
end

-- Count decoration is declared around a translated caption, never supplied as a native label.
local function translated_count_policy(item)
	local policy = item.caption_count_policy
	if item.type ~= "group" or type(item.id) ~= "string" or item.id == ""
		or type(item.i18n) ~= "string" or item.i18n == "" or type(policy) ~= "table" or getmetatable(policy) ~= nil
		or item.caption_source ~= nil or item.caption_format ~= nil or item.caption_getter ~= nil
		or item.caption_getters ~= nil or item.caption_layout ~= nil or item.caption_joiner ~= nil
		or item.caption_count_getter ~= nil or item.caption_count_format ~= nil or item.label_prefix ~= nil then return nil end
	local fields = { value_getter = true, present_getter = true, visibility = true, style = true, format = true, maximum = true }
	local count = 0
	for key in next, policy do if not fields[key] then return nil end; count = count + 1 end
	if count ~= 6 or type(policy.value_getter) ~= "string" or policy.value_getter == ""
		or type(policy.present_getter) ~= "string" or policy.present_getter == ""
		or type(policy.maximum) ~= "number" or policy.maximum ~= policy.maximum
		or policy.maximum < 0 or policy.maximum > 2^53 - 1 or policy.maximum % 1 ~= 0
		or type(policy.format) ~= "string" or policy.format:find("[%z\1-\31\127]")
		or utf8_length(policy.format) == nil or caption_values(policy.format, { "", "" }) == nil then return nil end
	for _, field in ipairs({ "visibility", "style" }) do
		local map = policy[field]
		if type(map) ~= "table" or getmetatable(map) ~= nil then return nil end
		local size = 0
		for key, value in next, map do
			if key ~= "ahk" and key ~= "hs" and key ~= "linux" then return nil end
			if field == "visibility" and value ~= "always" and value ~= "available" and value ~= "positive" then return nil end
			if field == "style" and value ~= "space" and value ~= "decimal" then return nil end
			size = size + 1
		end
		if size ~= 3 then return nil end
	end
	return policy
end

local function read_translated_count_caption(item, getters, i18n, platform)
	local policy = translated_count_policy(item)
	if not policy or type(getters) ~= "table" or type(getters[policy.value_getter]) ~= "function"
		or type(getters[policy.present_getter]) ~= "function" or policy.style[platform] == nil then return nil end
	local title = i18n.get(item.i18n)
	if type(title) ~= "string" or title == "" or title == item.i18n
		or title:find("[%z\1-\31\127]") or utf8_length(title) == nil then return nil end
	local value_ok, total = pcall(getters[policy.value_getter])
	local present_ok, present = pcall(getters[policy.present_getter])
	if not value_ok or not present_ok or type(present) ~= "boolean" or type(total) ~= "number"
		or total ~= total or total < 0 or total > policy.maximum or total % 1 ~= 0 then return nil end
	local visible = policy.visibility[platform]
	if visible ~= "always" and (not present or (visible == "positive" and total == 0)) then return title end
	local text = total == 0 and "0" or string.format("%.0f", total)
	if policy.style[platform] == "space" then text = text:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "") end
	return caption_values(policy.format, { title, text })
end

-- Used only to report a malformed `new()` call, which by definition happens
-- before an injected logger exists.
local BootLogger = require("core.logger.engine.shim")

local LOG = "menu.engine.renderer"

-- How deep a list provider's rows may nest. A provider returning a table that
-- contains itself would recurse until the stack gave out, taking the whole menu
-- with it, so this is a runaway-recursion guard — NOT a statement about how deep
-- a menu may legitimately be. Kept equal to windows/menu/engine/manifest_menu.ahk's
-- MR_MAX_LIST_DEPTH so a list that renders on one driver cannot be silently
-- truncated on another.
--
-- Raised 3 → 8 on 2026-08-07. Three was documented as "deeper than any menu the
-- drivers draw" and that was already false: the personal-extensions tree follows
-- a folder the USER writes, so its depth is theirs to choose, and a single level
-- of subfolder already reaches four — the personal row, the tree, a folder, its
-- files. A cap sized for a hand-declared menu cannot bound a filesystem. Eight
-- allows six levels of user nesting while staying far from any stack risk, and
-- the scanner feeding it stops at sixteen regardless.
local MAX_LIST_DEPTH = 8

-- The master categories a driver falls back to when the manifest cannot be read
-- at all. Declared here rather than inline so the two readers below cannot
-- disagree about the list.
local MASTER_CATEGORIES_FALLBACK = { "Layout", "Shortcuts", "Hotstrings", "TapHolds" }

-- The hotstring sub-categories that inherit the "Hotstrings" master gate, used
-- only when the manifest omits the table.
local HOTSTRING_SUBS_FALLBACK = {
	"Autocorrection", "DistancesReduction", "SFBsReduction",
	"Rolls", "MagicKey", "DynamicHotstrings", "Personal",
}




-- ==================================================
-- ==================================================
-- ======= 1/ The Instance ==========================
-- ==================================================
-- ==================================================

--- Creates a renderer bound to one driver's manifest, decoder, i18n and platform.
---
--- @param deps table
---   platform      string   Platform token: "hs", "ahk" or "linux". The build
---                          loop filters every manifest entry on it.
---   manifest_path function Returns the absolute path to menu_manifest.json.
---                          A FUNCTION, not a string: the original resolved the
---                          path on every read, and the four unit files rely on
---                          that — they point the driver Paths module at a
---                          throwaway fixture directory per case.
---   json_decode   function JSON string → Lua value.
---   i18n          table    Must expose get(key) and section(key).
---   logger        table    The DRIVER's logger, not the shared shim. Injected so
---                          the renderer's diagnostics land in the driver's own
---                          log at the driver's own levels — and so a test that
---                          stubs the driver logger can observe them, which is
---                          how every one of this renderer's four unit files is
---                          written.
---   command_unavailable function|nil  Optional: command id → the locale key of
---                          why that declared command cannot run now, or nil.
---                          Its row is drawn greyed with that reason (the Linux
---                          tray greys the rows opening a window the system
---                          cannot draw).
--- @return table|nil renderer, string|nil error
function M.new(deps)
	if type(deps) ~= "table" then
		BootLogger.error(LOG, "new(): deps must be a table — renderer not created.")
		return nil, "deps must be a table"
	end
	if type(deps.platform) ~= "string" or deps.platform == "" then
		BootLogger.error(LOG, "new(): deps.platform must be a non-empty string — renderer not created.")
		return nil, "deps.platform missing"
	end
	if type(deps.manifest_path) ~= "function" then
		BootLogger.error(LOG, "new(): deps.manifest_path must be a function — renderer not created.")
		return nil, "deps.manifest_path missing"
	end
	if type(deps.json_decode) ~= "function" then
		BootLogger.error(LOG, "new(): deps.json_decode must be a function — renderer not created.")
		return nil, "deps.json_decode missing"
	end
	if type(deps.i18n) ~= "table" or type(deps.i18n.get) ~= "function" or type(deps.i18n.section) ~= "function" then
		BootLogger.error(LOG, "new(): deps.i18n must expose get() and section() — renderer not created.")
		return nil, "deps.i18n missing"
	end
	if type(deps.logger) ~= "table" or type(deps.logger.warn) ~= "function" or type(deps.logger.error) ~= "function" then
		BootLogger.error(LOG, "new(): deps.logger must expose warn() and error() — renderer not created.")
		return nil, "deps.logger missing"
	end

	if deps.command_unavailable ~= nil and type(deps.command_unavailable) ~= "function" then
		BootLogger.error(LOG, "new(): deps.command_unavailable must be a function — renderer not created.")
		return nil, "deps.command_unavailable invalid"
	end

	local platform      = deps.platform
	local command_unavailable = deps.command_unavailable
	local manifest_path = deps.manifest_path
	local json_decode   = deps.json_decode
	local i18n          = deps.i18n
	local Logger        = deps.logger

	local R = {}

	-- Parsed manifest for the session — invalidated by R.invalidate_cache().
	local _cache = nil

	--- Tags a built row or provider row with the reference that names it.
	--- @param row table|nil The row.
	--- @param menu_key string Owning menu declaration.
	--- @param name string|nil Row id, or the config path of a feature row.
	--- @param value any|nil The value of one choice of a choice row.
	--- @return table|nil row The same row.
	local function tag_row(row, menu_key, name, value)
		if type(row) == "table" and type(name) == "string" and name ~= "" then
			_row_refs[row] = menu_key .. "/" .. name .. (value ~= nil and "=" .. tostring(value) or "")
		end
		return row
	end

	--- The menu item reference of a row this renderer built, or nil.
	--- @param row table A built row or provider row.
	--- @return string|nil key « menu_key/row » or « menu_key/row=value ».
	function R.row_ref(row)
		return type(row) == "table" and _row_refs[row] or nil
	end

	--- Gives a row a driver rebuilt from a provider row the same reference.
	--- @param target table Row the driver built.
	--- @param source table Provider row it was built from.
	--- @return table target
	function R.carry_row_ref(target, source)
		if type(target) == "table" and type(source) == "table" then
			_row_refs[target] = _row_refs[source]
			RowEntries.carry(target, source)
		end
		return target
	end




	-- ==================================================
	-- ===== 1.1) Manifest Root Access Layer ============
	-- ==================================================

	--- Loads and caches the shared manifest JSON.
	--- @return table|nil
	local function get_manifest_root()
		if _cache ~= nil then
			return _cache
		end
		local path = manifest_path() or ""
		local ok_r, fh = pcall(WholeFile.open, path)
		if not ok_r or not fh then
			Logger.error(LOG, "Cannot open menu_manifest.json at '%s'.", path)
			return nil
		end
		local content = fh:read("*a")
		fh:close()
		local ok_j, data = pcall(json_decode, content)
		if not ok_j or type(data) ~= "table" then
			Logger.error(LOG, "Failed to parse menu_manifest.json.")
			return nil
		end
		_cache = data
		return _cache
	end

	--- Invalidates the manifest cache.
	--- Call after a locale change or hot-reload so the next build re-reads the file.
	function R.invalidate_cache()
		_cache = nil
	end

	--- Returns the menu definition array at ``key``, or an empty table.
	--- @param key string Top-level key in menu_manifest.json (e.g. "shortcuts_menu").
	--- @return table
	local function get_menu_def(key)
		local root = get_manifest_root()
		if type(root) ~= "table" then
			return {}
		end
		local arr = root[key]
		if type(arr) ~= "table" then
			Logger.warn(LOG, "menu key '%s' not found in manifest.", key)
			return {}
		end
		return arr
	end




	--- Checks a menu item reference against the manifest this renderer reads.
	--- @param text any The reference (menu/engine/item_ref.lua).
	--- @return table|nil resolved
	--- @return string|nil code A closed MenuItemRef.ERRORS code, or "manifest" when unreadable.
	function R.resolve_menu_ref(text)
		local root = get_manifest_root()
		if type(root) ~= "table" then return nil, "manifest" end
		return MenuItemRef.resolve(root, platform, text)
	end

	--- Every row a menu item reference may name, in manifest order.
	--- @return table entries See MenuItemRef.bindable_rows.
	function R.bindable_menu_rows()
		return MenuItemRef.bindable_rows(get_manifest_root())
	end




	-- ==================================================
	-- ===== 1.2) Platform Filter =======================
	-- ==================================================

	--- Returns true when the entry is visible on this instance's platform.
	--- An entry with no ``platforms`` restriction is visible everywhere.
	--- @param entry table Manifest item entry.
	--- @return boolean
	local function is_for_platform(entry)
		if type(entry) ~= "table" then return false end
		if type(entry.platforms) ~= "table" then return true end
		for _, p in ipairs(entry.platforms) do
			if p == platform then return true end
		end
		return false
	end

	--- Finds the unique native-visible owner of a declared row identity.
	--- Hidden siblings never decide native captions, readiness or provider status.
	--- @param menu_key string
	--- @param item_id string
	--- @return table|nil
	local function find_item_by_id(menu_key, item_id)
		if type(menu_key) ~= "string" or menu_key == "" or type(item_id) ~= "string" or item_id == "" then return nil end
		local selected
		for _, item in ipairs(get_menu_def(menu_key)) do
			if type(item) == "table" and item.id == item_id and is_for_platform(item) then
				if selected ~= nil then return nil end
				selected = item
			end
		end
		return selected
	end

	--- The short form of a translated reason: the text before its first colon,
	--- ASCII or full-width, which every platform reason opens with (« Not on
	--- macOS yet: … »), or the whole text when it has none.
	--- @param text string Translated reason.
	--- @return string head
	local function reason_head(text)
		local cut = nil
		for _, mark in ipairs({ ":", "\239\188\154" }) do
			local at = text:find(mark, 1, true)
			if at and (cut == nil or at < cut) then cut = at end
		end
		local head = cut and text:sub(1, cut - 1) or text
		return TextUtils.trim(head)
	end

	-- A greyed row's label carries only the head of its reason (« label —
	-- Unavailable »). Its `tooltip` carries the whole translated reason: a
	-- tray with item tooltips (macOS) shows it on hover, and the Linux tray,
	-- whose dbusmenu has none, draws it in inert rows below the row
	-- (tray/adapters/menu.lua). Without it a field screenshot read « Also
	-- reorder the three edge keys — Unavailable » and nothing else.

	--- The reason a greyed row names: the first `disabled_reasons` entry whose
	--- state getter answers true (a configuration saved by a newer version),
	--- otherwise its `disabled_reason_key`. A malformed entry or a missing getter
	--- refuses the row, as the manifest generator refuses the declaration.
	--- @param manifest_key string Menu definition key, for the report.
	--- @param item table Manifest entry.
	--- @param getters table Native state readers.
	--- @return string|nil reason_key The key, or nil when the row is refused.
	local function disabled_reason(manifest_key, item, getters)
		local reason = item.disabled_reason_key
		local cases = item.disabled_reasons
		if cases == nil then return reason end
		if type(cases) ~= "table" or #cases == 0 or type(reason) ~= "string" or reason == "" then
			Logger.error(LOG, "Invalid disabled reasons on '%s.%s' — row refused.", manifest_key, tostring(item.id))
			return nil
		end
		for _, case in ipairs(cases) do
			local when = type(case) == "table" and case.when or nil
			local key = type(case) == "table" and case.reason_key or nil
			if type(when) ~= "string" or type(key) ~= "string" or key == ""
				or type(getters) ~= "table" or type(getters[when]) ~= "function" then
				Logger.error(LOG, "No getter or reason for disabled reason '%s' on '%s.%s' — row refused.",
					tostring(when), manifest_key, tostring(item.id))
				return nil
			end
			if getters[when]() == true then return key end
		end
		return reason
	end

	--- The disabled stand-in of a row this platform has not yet ported: its
	--- label and the short form of its translated reason. The manifest generator
	--- refuses a `grey` row without both keys, so a missing one here is a stale
	--- manifest, reported and not drawn.
	--- @param manifest_key string Menu definition key, for the report.
	--- @param item table Manifest entry declaring `unavailable = "grey"`.
	--- @return table|nil row
	local function greyed_stand_in(manifest_key, item)
		if type(item.i18n) ~= "string" or type(item.reason_key) ~= "string" then
			Logger.error(LOG, "Grayed row '%s' in '%s' lacks its label or reason — not drawn.",
				tostring(item.id or item.i18n), manifest_key)
			return nil
		end
		local reason = i18n.get(item.reason_key)
		return { title = i18n.get(item.i18n) .. " — " .. reason_head(reason), disabled = true, tooltip = reason }
	end

	--- Whether a menu's enable row reads off. An unanswered state is not "off":
	--- the row reports its drift where it is drawn, and the menu stays as built.
	--- @param manifest_key string Menu definition key.
	--- @param item table The enable row: a `toggle`, or a `choice` with its off value.
	--- @param getters table Native state readers.
	--- @return boolean
	local function enable_row_reads_off(manifest_key, item, getters)
		if item.type == "toggle" then
			for _, key in ipairs(item.checked_when or {}) do
				if type(getters[key]) ~= "function" then return false end
			end
			return R.resolve_checked_when(manifest_key, item.id, getters) ~= true
		end
		return type(getters[item.path]) == "function" and getters[item.path]() == item.submenu_off_value
	end

	--- What the category-off rule does to the rows one manifest entry draws.
	--- @param item table Manifest entry.
	--- @return string role "live" stays clickable; "unreasoned" may already be
	---   gray for another cause and still owes the reason; "driver_grayed" is
	---   gray because the category is off (`disabled_when_off`) and owes it
	---   unless it names another; "plain" owes it unless already gray, as a
	---   caption or a row naming its own reason is.
	local function off_rule_role(item)
		if item.submenu_off_reason_key ~= nil or item.readable_when_off == true
			or item.independent_of_category == true then return "live" end
		if item.disabled_when ~= nil and item.disabled_reason_key == nil and is_for_platform(item) then
			return "unreasoned"
		end
		if item.disabled_when_off == true then return "driver_grayed" end
		return "plain"
	end

	--- Greys a finished category submenu whose enable row reads off: one rule,
	--- declared on that row in the manifest, so no driver restates it.
	--- @param rows table Finished rows.
	--- @param roles table Finished row -> off_rule_role.
	--- @param reason_key string Locale key of the shared reason.
	local function apply_category_off(rows, roles, reason_key)
		local reason = i18n.get(reason_key)
		local suffix = " — " .. reason_head(reason)
		for _, row in ipairs(rows) do
			local role = roles[row]
			if row.title ~= "-" and role ~= "live" then
				local owed = not row.disabled or role == "unreasoned"
					or (role == "driver_grayed" and row.tooltip == nil)
				if owed and type(row.title) == "string" then
					row.title = row.title .. suffix
					if row.tooltip == nil then row.tooltip = reason end
				end
				row.disabled = true
				row.fn = nil
				row.menu = nil
			end
		end
	end

	--- The first capability a menu's enable row requires that this driver's
	--- probe answers unavailable. A capability this platform does not probe,
	--- an unregistered one and an unanswered probe leave the menu as built.
	--- @param manifest_key string Menu definition key.
	--- @param menu_def table The menu's declaration.
	--- @return string|nil name The unavailable capability.
	--- @return table|nil declaration Its `[menu.capabilities]` entry.
	local function unavailable_capability(manifest_key, menu_def)
		for _, item in ipairs(menu_def) do
			if type(item) == "table" and item.type == "toggle" and item.requires ~= nil and is_for_platform(item) then
				local root = get_manifest_root()
				local declared = type(root) == "table" and type(root.capabilities) == "table" and root.capabilities or {}
				for _, name in ipairs(item.requires) do
					local declaration = declared[name]
					if type(declaration) ~= "table" or type(declaration.reason_key) ~= "string" then
						Logger.error(LOG, "'%s' requires the undeclared capability '%s' — its rows stay live.",
							manifest_key, tostring(name))
					elseif is_for_platform(declaration) then
						local available, err = Capabilities.read(name)
						if err ~= nil then
							Logger.error(LOG, "The '%s' capability probe gave no answer (%s) — '%s' stays live.",
								name, err, manifest_key)
						end
						if available == false then return name, declaration end
					end
				end
			end
		end
		return nil, nil
	end

	--- The references of every declared row that fixes a capability: the way
	--- out stays clickable while the capability is missing.
	--- @param name string Capability name.
	--- @return table refs Set of « menu_key/row_id ».
	local function capability_fix_refs(name)
		local refs = {}
		local root = get_manifest_root()
		if type(root) ~= "table" then return refs end
		for key, rows in pairs(root) do
			if type(rows) == "table" and rows[1] ~= nil then
				for _, row in ipairs(rows) do
					if type(row) == "table" and type(row.fixes) == "table" and type(row.id) == "string" then
						for _, fixed in ipairs(row.fixes) do
							if fixed == name then refs[key .. "/" .. row.id] = true end
						end
					end
				end
			end
		end
		return refs
	end

	--- Greys a finished submenu whose feature lacks a capability it requires:
	--- every row, the switch included and unticked, since nothing set here can
	--- take effect, except the rows that fix it. Declared on the feature's
	--- enable row in the manifest, so no driver lists the rows (maintainer,
	--- 2026-12-20). It replaces the category-off rule: a switch the user cannot
	--- use must not be the row the reason points to.
	--- @param rows table Finished rows.
	--- @param roles table Finished row -> off_rule_role.
	--- @param reason_key string Locale key of the capability's reason.
	--- @param fix_refs table Set of the references of the rows left live.
	local function apply_capability_gate(rows, roles, reason_key, fix_refs)
		local reason = i18n.get(reason_key)
		local suffix = " — " .. reason_head(reason)
		for _, row in ipairs(rows) do
			local ref = _row_refs[row]
			if row.title ~= "-" and not (ref ~= nil and fix_refs[ref]) then
				if (not row.disabled or roles[row] == "unreasoned") and type(row.title) == "string" then
					row.title = row.title .. suffix
					if row.tooltip == nil then row.tooltip = reason end
				end
				row.disabled = true
				row.checked = nil
				row.fn = nil
				row.menu = nil
			end
		end
	end




	-- ==================================================
	-- ===== 1.3) Core Renderer =========================
	-- ==================================================

	--- Calls a manifest-driven handler under pcall isolation so a single broken
	--- entry cannot unwind through R.build and take down the entire menu tree —
	--- the single outer pcall in the caller's rebuild would otherwise catch the
	--- failure at the granularity of the WHOLE menu, not just this item.
	--- @param manifest_key string Menu definition key, for the error message.
	--- @param item_id string The failing item's id, for the error message.
	--- @param fn function Handler to call.
	--- @param ... any Arguments forwarded to fn.
	--- @return boolean ok True when fn ran without raising.
	--- @return any result The handler's return value when ok is true, nil otherwise.
	local function call_isolated(manifest_key, item_id, fn, ...)
		local ok, result = pcall(fn, ...)
		if not ok then
			Logger.error(LOG, "Handler for '%s.%s' raised: %s — item skipped.", manifest_key, item_id, tostring(result))
			return false, nil
		end
		return true, result
	end

	--- Reports a row written in the DRIVER dialect, field by field.
	---
	--- `title`, `fn` and `menu` are what hs.menubar consumes; a provider hands over
	--- `label`, `action` and `items`. The two shapes are deliberately different, and
	--- the cost of writing the wrong one used to be paid in silence: a `title` is
	--- not a label, so the row was dropped with a generic warning, and a `menu` was
	--- simply never read, so the row appeared with its whole subtree missing and
	--- nothing at all was logged.
	---
	--- Both happened, three times, in the days this menu moved onto the renderer —
	--- the About submenu lost its version row and its channel picker, every macOS
	--- hotstring category lost its sections, and the extension tree lost every file
	--- row AND threw while sorting rows that no longer had the field it sorted on.
	--- Each was invisible until someone opened the menu and looked. So drift now
	--- names the field it found and the row it found it on.
	--- @param row table The offending row.
	--- @param list_id string The provider's id.
	local function report_driver_dialect(row, list_id)
		local named = tostring(row.label or row.title or "?")
		if row.title ~= nil and row.label == nil then
			Logger.error(LOG, "List '%s' row '%s' uses `title` — a provider row says `label`, so this row is dropped.",
				tostring(list_id), named)
		end
		if row.menu ~= nil and row.items == nil and row.submenu == nil then
			Logger.error(LOG, "List '%s' row '%s' hangs its subtree on `menu` — a provider row says `items` (or "
				.. "`submenu` for a tree already built), so the row renders with nothing under it.",
				tostring(list_id), named)
		end
		if row.fn ~= nil and row.action == nil then
			Logger.error(LOG, "List '%s' row '%s' carries `fn` — a provider row says `action`, so the row does "
				.. "nothing when clicked.", tostring(list_id), named)
		end
		-- A row that opens a submenu is never clicked: AppKit sends no action for
		-- it and neither appindicator nor Win32 binds one. The subtree wins below,
		-- so this action is dropped — which is how Gestures, Shortcuts, Metrics
		-- and the Hotstrings master became impossible to switch on from the macOS
		-- menu bar while their switch sat on the parent row.
		if row.action ~= nil and (row.items ~= nil or row.submenu ~= nil) then
			Logger.error(LOG, "List '%s' row '%s' carries both an `action` and a subtree — a row that opens a "
				.. "submenu is never clicked, so the action can never run.", tostring(list_id), named)
		end
	end

	local normalize_separators = Separators.normalize

	--- Turns a list provider's row DATA into menu item tables.
	---
	--- This is the only place a provider's rows become menu rows, which is the
	--- whole reason the two shapes differ: a provider hands over labels, callbacks
	--- and nested rows, and knows nothing about `title`, `fn` or `menu`. A row
	--- missing a label is dropped with a warning rather than rendered blank — an
	--- untitled row is a row the user cannot identify and cannot report.
	--- @param rows table Array of { label, action?, items?, checked?, disabled?,
	---   disabled_reason_key?, separator? }.
	--- @param list_id string The provider's id, for the warning.
	--- @param depth number|nil Current nesting depth, guarded against a cyclic table.
	--- @param base string|nil The « menu_key/list_id » a declared list's entries are named by.
	--- @return table Array of menu item tables.
	local function render_rows(rows, list_id, depth, base)
		depth = depth or 1
		local out = {}
		if depth > MAX_LIST_DEPTH then
			Logger.error(LOG, "List '%s' nests deeper than %d level(s) — truncated.", tostring(list_id), MAX_LIST_DEPTH)
			return out
		end

		for _, row in ipairs(rows) do
			if type(row) ~= "table" then
				Logger.warn(LOG, "List '%s' produced a %s where a row was expected — skipped.", tostring(list_id), type(row))
			elseif row.separator then
				out[#out + 1] = { title = "-" }
			elseif type(row.label) ~= "string" or row.label == "" then
				report_driver_dialect(row, list_id)
				Logger.warn(LOG, "List '%s' produced a row with no label — skipped.", tostring(list_id))
			else
				report_driver_dialect(row, list_id)
				local entry = { title = row.label, disabled = row.disabled or nil }
				-- A greyed row that names why (`disabled_reason_key`) reads like every
				-- greyed row with a reason, « label — head of the reason », and has
				-- nothing to run.
				local greyed = row.disabled == true and type(row.disabled_reason_key) == "string"
				if greyed then
					local reason = i18n.get(row.disabled_reason_key)
					entry.title, entry.tooltip = row.label .. " — " .. reason_head(reason), reason
				elseif row.disabled == true and type(row.tooltip) == "string" then
					-- A declared row handed over as data (command_row) whose label
					-- already carries the head of its reason.
					entry.tooltip = row.tooltip
				end
				if row.checked ~= nil then entry.checked = row.checked and true or false end
				-- One choice of a single-choice group: a tray that has radio items
				-- (Linux dbusmenu) draws it as one; the others draw the same check.
				if row.radio == true and row.checked ~= nil then entry.radio = true end
				-- An optional per-row image, the Lua twin of the AutoHotkey renderer's
				-- `icon`. Without it a provider had to choose between reaching the
				-- renderer and keeping its icons: the bundled-apps list went through an
				-- adapter that carried label, tick and greying and silently left the
				-- app icons behind, so every row in that menu rendered blank-faced.
				if row.image ~= nil then entry.image = row.image end
				-- Read by the tray click owners: a click on this row during a reload
				-- joins the reload in flight (menu/engine/click_intent.lua).
				if row.joins_reload == true then entry.joins_reload = true end
				if row.bypasses_reload == true then entry.bypasses_reload = true end
				_row_refs[entry] = _row_refs[row]
				RowEntries.carry(entry, row)
				-- A row drawn for an entry of a declared list has no row of its own in
				-- the manifest: the list names it, and the entry says which one.
				if base ~= nil and _row_refs[row] == nil and RowEntries.of(row) ~= nil then _row_refs[entry] = base end
				if type(row.items) == "table" then
					entry.menu = render_rows(row.items, list_id, depth + 1, base)
				elseif type(row.submenu) == "table" then
					-- A subtree this driver has ALREADY built, handed over whole.
					--
					-- TRANSITIONAL, and narrow on purpose — the AutoHotkey renderer
					-- carries the same field for the same reason. The row itself is
					-- materialised here, which is the point; only the tree hanging off
					-- it is still the driver's, and that tree is usually built by a
					-- different subsystem (the app picker, the shortcut chooser).
					--
					-- It is deliberately NOT `items`: a caller must say which of the two
					-- it is handing over, so a finished menu passed where row data was
					-- expected fails visibly instead of rendering an empty submenu.
					entry.menu = row.submenu
				elseif type(row.action) == "function" and not greyed then
					entry.fn = row.action
				end
				out[#out + 1] = entry
			end
		end
		return out
	end

	--- Materialises row DATA that reaches the renderer outside a `list` entry.
	---
	--- The second entry point, and the narrower one: a submenu whose PARENT row is
	--- still the driver's — because its label carries runtime state the manifest
	--- cannot express, a health dot or a model name — can still hand its contents
	--- over as data. Without this the whole subtree would stay hand-built merely
	--- because one row above it is.
	---
	--- @param rows table Array of { label, action?, items?, checked?, disabled?, separator? }.
	--- @param list_id string An id for the warnings, so a bad row names its source.
	--- @return table Array of menu item tables; empty when rows is not a table.
	function R.render_rows(rows, list_id)  -- luacheck: ignore 212
		if type(rows) ~= "table" then
			Logger.warn(LOG, "List '%s' got no row array to render — nothing built.", tostring(list_id))
			return {}
		end
		return normalize_separators(render_rows(rows, list_id, 1))
	end

	--- Admits a completed native child tree as detached provider rows.
	--- This pure boundary never invokes callbacks or observes a native owner.
	--- @param children table Dense native rows using title, fn and menu.
	--- @return table|nil rows Nil refuses the complete tree before publication.
	function R.native_child_rows(children)
		local active = {}
		local function convert(rows, depth)
			if type(rows) ~= "table" or getmetatable(rows) ~= nil or active[rows]
				or depth > MAX_LIST_DEPTH then return nil end
			local count, maximum = 0, 0
			for index in next, rows do
				if type(index) ~= "number" or index % 1 ~= 0 or index < 1 then return nil end
				count, maximum = count + 1, math.max(maximum, index)
			end
			if count ~= maximum then return nil end
			active[rows] = true
			local result = {}
			for index = 1, count do
				local child = rawget(rows, index)
				if type(child) ~= "table" or getmetatable(child) ~= nil then return nil end
				for field in next, child do
					if field ~= "title" and field ~= "fn" and field ~= "menu" and field ~= "checked"
						and field ~= "disabled" and field ~= "image" and field ~= "joins_reload"
						and field ~= "bypasses_reload" and field ~= "radio" and field ~= "tooltip" then return nil end
				end
				-- A greyed row's full reason (see reason_head).
				local tooltip = rawget(child, "tooltip")
				if tooltip ~= nil and type(tooltip) ~= "string" then return nil end
				local title, action, subtree = rawget(child, "title"), rawget(child, "fn"), rawget(child, "menu")
				local checked, disabled, image = rawget(child, "checked"), rawget(child, "disabled"), rawget(child, "image")
				local joins_reload = rawget(child, "joins_reload")
				if joins_reload ~= nil and joins_reload ~= true then return nil end
				local bypasses_reload = rawget(child, "bypasses_reload")
				if bypasses_reload ~= nil and bypasses_reload ~= true then return nil end
				local radio = rawget(child, "radio")
				if radio ~= nil and (radio ~= true or rawget(child, "checked") == nil) then return nil end
				if type(title) ~= "string" or title == "" or (action ~= nil and type(action) ~= "function")
					or (subtree ~= nil and type(subtree) ~= "table") or (action ~= nil and subtree ~= nil)
					or (checked ~= nil and type(checked) ~= "boolean")
					or (disabled ~= nil and type(disabled) ~= "boolean")
					or (image ~= nil and type(image) ~= "userdata" and type(image) ~= "string") then return nil end
				local row
				if title == "-" then
					if action ~= nil or subtree ~= nil or checked ~= nil or disabled ~= nil or image ~= nil then return nil end
					row = { separator = true }
				else
					row = { label = title, action = action, checked = checked, disabled = disabled, image = image,
						joins_reload = joins_reload, bypasses_reload = bypasses_reload, radio = radio, tooltip = tooltip }
					_row_refs[row] = _row_refs[child]
					RowEntries.carry(row, child)
					if subtree ~= nil then
						row.items = convert(subtree, depth + 1)
						if row.items == nil then return nil end
					end
				end
				result[index] = row
			end
			active[rows] = nil
			return result
		end
		local rows = convert(children, 1)
		return rows
	end

	--- Admits canonical order for completed native rows before their native allocation.
	--- The returned composer accepts finished objects, never provider DATA/getters.
	--- It preserves object/resource/callback identity and publishes atomically in
	--- the declaration's target slot, without invoking any native owner.
	--- @param manifest_key string Existing canonical composition declaration.
	--- @return function|nil composer Nil refuses missing/ambiguous policy.
	function R.native_composition(manifest_key)
		local function dense(value)
			if type(value) ~= "table" or getmetatable(value) ~= nil then return nil end
			local count, maximum = 0, 0
			for index in next, value do
				if type(index) ~= "number" or index < 1 or index % 1 ~= 0 then return nil end
				count, maximum = count + 1, math.max(maximum, index)
			end
			if count ~= maximum then return nil end
			return count
		end
		local function admit()
			if type(manifest_key) ~= "string" or manifest_key == "" then return nil end
			local declaration = get_menu_def(manifest_key)
			local count = dense(declaration)
			if not count or count == 0 then return nil end
			local policy, identities, target = {}, {}, nil
			for index = 1, count do
				local item = rawget(declaration, index)
				if type(item) ~= "table" or getmetatable(item) ~= nil or not is_for_platform(item) then return nil end
				if item.type == "native_content" then
					for field in next, item do
						if field ~= "type" and field ~= "id" and field ~= "target" and field ~= "kind"
							and field ~= "platforms" and field ~= "unavailable" then return nil end
					end
					if type(item.id) ~= "string" or item.id == "" or identities[item.id]
						or (item.kind ~= "image" and item.kind ~= "boundary" and item.kind ~= "command" and item.kind ~= "rows")
						or (item.target ~= nil and (item.target ~= true or item.kind ~= "rows"))
						or (item.unavailable ~= nil and item.unavailable ~= "hide") then return nil end
					if item.platforms ~= nil then
						local n = dense(item.platforms)
						if not n or n == 0 then return nil end
						local seen = {}
						for _, token in ipairs(item.platforms) do
							if (token ~= "ahk" and token ~= "hs" and token ~= "linux") or seen[token] then return nil end
							seen[token] = true
						end
						if item.unavailable ~= nil and n >= 3 then return nil end
					elseif item.unavailable ~= nil then return nil end
					identities[item.id] = true
					if item.target then
						if target or index ~= count then return nil end
						target = item.id
					end
					policy[index] = { id = item.id, kind = item.kind, target = item.target or false, source = item,
						platforms = item.platforms, platform_values = item.platforms and table.concat(item.platforms, ",") or nil, unavailable = item.unavailable }
				elseif item.type == "---" then
					for field in next, item do
						if field ~= "type" and field ~= "after" and field ~= "platforms" and field ~= "unavailable" then return nil end
					end
					if type(item.after) ~= "string" or not identities[item.after]
						or (item.unavailable ~= nil and item.unavailable ~= "hide") then return nil end
					if item.platforms ~= nil then
						local n = dense(item.platforms)
						if not n or n == 0 then return nil end
						local seen = {}
						for _, token in ipairs(item.platforms) do
							if (token ~= "ahk" and token ~= "hs" and token ~= "linux") or seen[token] then return nil end
							seen[token] = true
						end
						if item.unavailable ~= nil and n >= 3 then return nil end
					elseif item.unavailable ~= nil then return nil end
					policy[index] = { after = item.after, source = item, platforms = item.platforms,
						platform_values = item.platforms and table.concat(item.platforms, ",") or nil, unavailable = item.unavailable }
				else return nil end
			end
			if not target then return nil end
			return policy, identities, target, declaration
		end
		local policy, identities, target, source = admit()
		if not policy then
			Logger.error(LOG, "Invalid completed-native composition '%s' — admission refused.", tostring(manifest_key))
			return nil
		end
		return function(slots)
			local current, _, current_target, current_source = admit()
			if not current or current_source ~= source or #current ~= #policy or current_target ~= target then return false end
			for index, item in ipairs(policy) do
				local actual = current[index]
				if actual.source ~= item.source or actual.id ~= item.id or actual.kind ~= item.kind
					or actual.target ~= item.target or actual.after ~= item.after or actual.platforms ~= item.platforms
					or actual.platform_values ~= item.platform_values or actual.unavailable ~= item.unavailable then return false end
			end
			if type(slots) ~= "table" or getmetatable(slots) ~= nil then return false end
			for key in next, slots do if not identities[key] then return false end end
			local output = rawget(slots, target)
			local active = {}
			local function finished(rows, depth, forbidden_target)
				local count = dense(rows)
				if not count or active[rows] or depth > MAX_LIST_DEPTH
					or (forbidden_target ~= nil and rawequal(rows, forbidden_target)) then return false end
				active[rows] = true
				for index = 1, count do
					local row = rawget(rows, index)
					if type(row) ~= "table" or getmetatable(row) ~= nil then return false end
					for field in next, row do
						if field ~= "title" and field ~= "fn" and field ~= "menu" and field ~= "image"
							and field ~= "checked" and field ~= "disabled" and field ~= "joins_reload"
							and field ~= "bypasses_reload" and field ~= "tooltip" and field ~= "radio" then return false end
					end
					-- A row drawn as an image names itself through its tooltip,
					-- the text VoiceOver reads for it (the macOS canvas badge).
					if rawget(row, "tooltip") ~= nil and type(rawget(row, "tooltip")) ~= "string" then return false end
					if rawget(row, "joins_reload") ~= nil and rawget(row, "joins_reload") ~= true then return false end
					if rawget(row, "bypasses_reload") ~= nil and rawget(row, "bypasses_reload") ~= true then return false end
					if rawget(row, "radio") ~= nil and (rawget(row, "radio") ~= true or rawget(row, "checked") == nil) then return false end
					local title, action, menu = rawget(row, "title"), rawget(row, "fn"), rawget(row, "menu")
					local image, checked, disabled = rawget(row, "image"), rawget(row, "checked"), rawget(row, "disabled")
					if type(title) ~= "string" or (title == "" and image == nil)
						or (action ~= nil and type(action) ~= "function") or (menu ~= nil and type(menu) ~= "table")
						or (action ~= nil and menu ~= nil) or (checked ~= nil and type(checked) ~= "boolean")
						or (disabled ~= nil and type(disabled) ~= "boolean")
						or (image ~= nil and type(image) ~= "userdata" and type(image) ~= "table" and type(image) ~= "string") then return false end
					if title == "-" and (action ~= nil or menu ~= nil or image ~= nil or checked ~= nil or disabled ~= nil) then return false end
					if menu ~= nil and not finished(menu, depth + 1, forbidden_target) then return false end
				end
				active[rows] = nil
				return true
			end
			local supplied_arrays = {}
			for _, item in ipairs(policy) do
				if item.id then
					local rows = rawget(slots, item.id)
					if not finished(rows, 1, item.id ~= target and output or nil) or supplied_arrays[rows] then return false end
					supplied_arrays[rows] = true
					if item.kind == "image" or item.kind == "boundary" then
						if #rows ~= 1 then return false end
					elseif item.kind == "command" and #rows > 1 then return false end
					local row = rows[1]
					if item.kind == "image" and (row.title ~= "" or row.image == nil
						or type(row.fn) ~= "function" or row.menu ~= nil or row.checked ~= nil or row.disabled ~= nil) then return false end
					if item.kind == "boundary" and row.title ~= "-" then return false end
					if item.kind == "command" and row and (row.title == "" or row.title == "-"
						or type(row.fn) ~= "function" or row.menu ~= nil or row.image ~= nil) then return false end
				end
			end
			local completed = {}
			for _, item in ipairs(policy) do
				if item.id then
					for _, row in ipairs(rawget(slots, item.id)) do completed[#completed + 1] = row end
				elseif #rawget(slots, item.after) > 0 then completed[#completed + 1] = { title = "-" } end
			end
			for index = 1, math.max(#output, #completed) do output[index] = completed[index] end
			return true
		end
	end

	--- Builds a built-in named group that is always rendered the same way.
	--- @param group_id string
	--- @param ctx table
	--- @return table|nil
	function R.build_builtin_group(group_id, ctx)  -- luacheck: ignore 212
		-- Nothing is built-in today: every group is rendered by the caller, which
		-- has full access to ctx.
		Logger.warn(LOG, "Unknown built-in group '%s' — skipped.", group_id)
		return nil
	end

	--- Builds provider data from the same choice declaration used by ordinary rows.
	--- @param item table Published choice metadata.
	--- @param manifest_key string Owning menu declaration.
	--- @param commands table Existing native mutation owners.
	--- @param getters table Existing native state readers.
	--- @return table|nil row
	local function choice_row_data(item, manifest_key, commands, getters)
		local row_id   = type(item.id) == "string" and item.id or ""
		local i18n_key = type(item.i18n) == "string" and item.i18n or ""
		local path     = type(item.path) == "string" and item.path or ""
		local cmd_id   = type(item.command) == "string" and item.command or row_id
		local fn       = commands[cmd_id]
		local choices  = type(item.choices) == "table" and item.choices or {}

		if row_id == "" or i18n_key == "" or path == "" or #choices == 0 then
			Logger.error(LOG, "'choice' item in '%s' needs id, i18n, path and choices — skipped.", manifest_key)
			return nil
		end
		if type(fn) ~= "function" then
			Logger.error(LOG, "No command '%s' registered for the '%s.%s' choice — skipped.",
				tostring(cmd_id), manifest_key, row_id)
			return nil
		end

		local current = nil
		if type(getters[path]) == "function" then
			current = getters[path]()
		else
			-- Fails open like checked_when: no value is ticked rather than a
			-- guessed one, and the drift is loud.
			Logger.error(LOG, "No getter for the '%s' value of choice '%s.%s' — nothing is ticked.",
				path, manifest_key, row_id)
		end

		local sub = {}
		local current_label = nil
		for _, choice in ipairs(choices) do
			local value = choice.value
			local label = (choice.label_prefix or "") .. (choice.label or i18n.get(choice.i18n))
			if current == value then
				current_label = choice.current_i18n and i18n.get(choice.current_i18n) or label
			end
			sub[#sub + 1] = tag_row({
				label   = label,
				checked = current == value,
				radio   = true,
				action  = function() return fn(value) end,
			}, manifest_key, row_id, value)
		end
		-- An open catalogue closes its presets with a free-entry row whose command
		-- prompts natively; it carries the tick when the stored value is no preset.
		local custom_id = item.custom_command
		if custom_id ~= nil then
			local custom_fn = commands[custom_id]
			if type(custom_id) ~= "string" or type(custom_fn) ~= "function"
				or type(item.custom_i18n) ~= "string" then
				Logger.error(LOG, "No command '%s' registered for the '%s.%s' free entry — choice skipped.",
					tostring(custom_id), manifest_key, row_id)
				return nil
			end
			local custom_current = current ~= nil and current_label == nil
			sub[#sub + 1] = { separator = true }
			sub[#sub + 1] = {
				label   = i18n.get(item.custom_i18n),
				checked = custom_current,
				radio   = true,
				action  = function() return custom_fn() end,
			}
			if custom_current and type(current) == "number" then
				-- The caption names a free value with its declared unit.
				current_label = string.format("%g", current)
				if type(item.custom_unit_i18n) == "string" then
					current_label = current_label .. " " .. i18n.get(item.custom_unit_i18n)
				end
			end
		end
		local title = i18n.get(i18n_key)
		-- Caption interpolation is declared alongside the shared choice, so
		-- native consumers provide no competing mode-label policy.
		if item.show_current_choice == true then
			local shown = current_label or tostring(current or "")
			if item.current_choice_label_value == true then
				title = LabelValue.compose(i18n.get, title, shown)
			else
				title = title:gsub(item.current_choice_placeholder or "{1}", function() return shown end)
			end
		end
		local disabled = R.resolve_disabled_when(manifest_key, row_id, getters)
		-- A greyed choice that declares why (`disabled_reason_key`) opens nothing
		-- and names its reason: no driver repeats that policy. Without a reason
		-- it stays navigable, as before.
		if disabled and type(item.disabled_reason_key) == "string" then
			return tag_row({ label = title, disabled = true, disabled_reason_key = item.disabled_reason_key },
				manifest_key, row_id)
		end
		return tag_row({ label = title, items = sub, disabled = disabled or nil }, manifest_key, row_id)
	end

	--- Supplies one declared choice as provider data, without a private row policy.
	--- @param manifest_key string Owning menu declaration.
	--- @param row_id string Declared choice identity.
	--- @param commands table Existing native mutation owners.
	--- @param getters table Existing native state readers.
	--- @return table|nil row
	function R.choice_row(manifest_key, row_id, commands, getters)
		local item = find_item_by_id(manifest_key, row_id)
		if item ~= nil and item.type == "choice" then
			return choice_row_data(item, manifest_key, commands or {}, getters or {})
		end
		Logger.error(LOG, "Missing declared choice '%s.%s' — provider row refused.", manifest_key, row_id)
		return nil
	end

	-- Explicit affixes are physical metadata, never inherited decoration.
	local function has_caption_layout(item)
		return rawget(item, "caption_layout") ~= nil or rawget(item, "caption_joiner") ~= nil
	end

	-- The same declared source/value policy serves templates, selected rows and builds.
	local function explicit_caption(item, getters, title)
		local layout, joiner = rawget(item, "caption_layout"), rawget(item, "caption_joiner")
		local key = rawget(item, "caption_getter")
		local _, source_slot = caption_format(title, "")
		if (item.type ~= "label" and item.type ~= "command" and item.type ~= "group")
			or (layout ~= "prefix" and layout ~= "suffix") or type(joiner) ~= "string" or joiner:find("%c")
			or type(item.id) ~= "string" or item.id == "" or type(item.i18n) ~= "string" or item.i18n == ""
			or type(title) ~= "string" or title == "" or title == item.i18n or source_slot
			or type(key) ~= "string" or key == "" or type(getters) ~= "table" or type(getters[key]) ~= "function" then
			Logger.error(LOG, "Invalid explicit caption source — row refused.")
			return nil
		end
		local value = getters[key]()
		if type(value) ~= "string" then
			Logger.error(LOG, "Invalid explicit caption receipt — row refused.")
			return nil
		end
		return layout == "prefix" and title .. joiner .. value or value .. joiner .. title
	end

	--- Builds the shared native shape for a declared command or checkbox.
	--- @param item table Canonical declaration.
	--- @param manifest_key string Owning menu declaration.
	--- @param commands table Native command owners.
	--- @param getters table Native state readers.
	--- @return table|nil row
	local command_item_untagged

	--- Builds the shared native shape for a declared command or checkbox, tagged
	--- with the reference that names it.
	--- @param item table Canonical declaration.
	--- @param manifest_key string Owning menu declaration.
	--- @param commands table Native command owners.
	--- @param getters table Native state readers.
	--- @return table|nil row
	local function command_item(item, manifest_key, commands, getters)
		return tag_row(command_item_untagged(item, manifest_key, commands, getters), manifest_key, item.id)
	end

	command_item_untagged = function(item, manifest_key, commands, getters)
		local prefix = command_literal_prefix(item)
		if prefix == nil then
			Logger.error(LOG, "Invalid literal command prefix — row refused.")
			return nil
		end
		local t = item.type
		local row_id   = type(item.id) == "string" and item.id or ""
		local i18n_key = type(item.i18n) == "string" and item.i18n or ""
		-- `command` defaults to the id, because the two are the same name in
		-- every case so far and repeating it is a second thing to get wrong.
		local cmd_id = type(item.command) == "string" and item.command or row_id
		local fn     = commands[cmd_id]

		if row_id == "" or (i18n_key == "" and item.caption_source ~= "native") then
			Logger.warn(LOG, "'%s' item missing id or i18n in '%s' — skipped.", t, manifest_key)
			return nil
		end
		if type(fn) ~= "function" then
			-- Same class as the "action" branch: a declared row whose command
			-- the driver never registered renders one item short, permanently
			-- and undetected.
			Logger.warn(LOG, "No command '%s' registered for '%s.%s' — item skipped.",
				tostring(cmd_id), manifest_key, row_id)
			return nil
		end

		local title
		if item.caption_format ~= nil then
			title = read_numbered_caption(item, getters, i18n)
			if title == nil then return nil end
		end
		if item.caption_source ~= nil then
			title = read_native_caption(item, getters)
			if title == nil then return nil end
		end
		if item.caption_getters ~= nil then
			title = read_caption_values(item, getters, i18n)
			if title == nil then return nil end
		end
		if has_caption_layout(item) then
			title = explicit_caption(item, getters, i18n.get(i18n_key))
			if title == nil then return nil end
		end
		local disabled = R.resolve_disabled_when(manifest_key, row_id, getters)
		-- Greyed by `disabled_when` with the reason it declares, the row is
		-- drawn as the same stand-in as a row this platform has not yet
		-- ported, « label — head of the reason », with nothing to run: the
		-- two differ only in how the condition is evaluated.
		if disabled and type(item.disabled_reason_key) == "string" then
			local reason_key = disabled_reason(manifest_key, item, getters)
			if reason_key == nil then return nil end
			local stand_in = greyed_stand_in(manifest_key,
				{ id = row_id, i18n = i18n_key, reason_key = reason_key })
			if stand_in and (has_caption_layout(item) or item.caption_getters ~= nil) then
				stand_in.title = title .. " — " .. reason_head(i18n.get(reason_key))
			end
			if stand_in and rawget(item, "label_prefix") ~= nil then
				stand_in.title = prefix .. stand_in.title
			end
			return stand_in
		end
		-- A command the driver says cannot run now (a window the system cannot
		-- draw) is greyed with its reason, like a row greyed by `disabled_when`.
		if command_unavailable ~= nil then
			local asked, blocked = pcall(command_unavailable, cmd_id)
			if not asked or (blocked ~= nil and (type(blocked) ~= "string" or blocked == "")) then
				Logger.error(LOG, "The availability of command '%s' (%s.%s) could not be read (%s) — row refused.",
					tostring(cmd_id), manifest_key, row_id, tostring(blocked))
				return nil
			end
			if blocked ~= nil then
				local reason = i18n.get(blocked)
				local greyed = { title = (title or i18n.get(i18n_key)) .. " — " .. reason_head(reason),
					disabled = true, tooltip = reason }
				if rawget(item, "label_prefix") ~= nil then greyed.title = prefix .. greyed.title end
				return greyed
			end
		end
		local built = {
			title    = title or i18n.get(i18n_key),
			fn       = fn,
			disabled = disabled or nil,
		}
		if rawget(item, "label_prefix") ~= nil then built.title = prefix .. built.title end
		-- Only "check" carries a tick. A "command" is a plain action row, and
		-- giving it `checked = false` would draw an empty checkbox next to a
		-- row that toggles nothing.
		if t == "check" then
			built.checked = R.resolve_checked_when(manifest_key, row_id, getters)
		end
		return built

	end

	--- Supplies a declared command as provider data through the same row policy.
	--- A retained provider callback rechecks its declaration before delivery.
	--- @param manifest_key string Owning menu declaration.
	--- @param row_id string Declared command identity.
	--- @param commands table Native command owners.
	--- @param getters table Native state readers.
	--- @return table|nil row
	function R.command_row(manifest_key, row_id, commands, getters)
		commands, getters = commands or {}, getters or {}
		local item = find_item_by_id(manifest_key, row_id)
		if item ~= nil and item.type == "command" then
			local built = command_item(item, manifest_key, commands, getters)
			if not built then return nil end
			local action = built.fn
			return tag_row({
				label = built.title, disabled = built.disabled,
				tooltip = built.disabled and built.tooltip or nil,
				action = type(action) == "function" and function(...)
					if R.resolve_disabled_when(manifest_key, row_id, getters) then return false end
					return action(...)
				end or nil,
			}, manifest_key, row_id)
		end
		Logger.error(LOG, "Missing declared command '%s.%s' — provider row refused.", manifest_key, row_id)
		return nil
	end

	--- Captures a simple translated command caption without constructing a row.
	--- Translation stays at the caller's delivery boundary; admission allocates no native row.
	--- @param manifest_key string Owning shared declaration.
	--- @param row_id string Unique native-visible command identity.
	--- @return function|nil receive Late translated caption reader.
	--- @return function|nil current Pure captured-owner admission.
	function R.command_caption_receiver(manifest_key, row_id)
		if type(manifest_key) ~= "string" or manifest_key == "" or type(row_id) ~= "string" or row_id == "" then return nil end
		local root = get_manifest_root()
		if type(root) ~= "table" or getmetatable(root) ~= nil then return nil end
		local rows = rawget(root, manifest_key)
		if type(rows) ~= "table" or getmetatable(rows) ~= nil then return nil end
		local source = reasoned_group_snapshot(rows)
		if not source then return nil end
		local count, maximum = 0, 0
		for index, item in next, rows do
			if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or type(item) ~= "table" then return nil end
			count, maximum = count + 1, math.max(maximum, index)
			local platforms = rawget(item, "platforms")
			if platforms ~= nil then
				if type(platforms) ~= "table" then return nil end
				local tokens, last = 0, 0
				for position, token in next, platforms do
					if type(position) ~= "number" or position % 1 ~= 0 or position < 1 or type(token) ~= "string" then return nil end
					tokens, last = tokens + 1, math.max(last, position)
				end
				if tokens ~= last then return nil end
			end
		end
		if count == 0 or count ~= maximum then return nil end
		local item = find_item_by_id(manifest_key, row_id)
		if not item or rawget(item, "type") ~= "command" then return nil end
		local key = rawget(item, "i18n")
		if type(key) ~= "string" or key == "" then return nil end
		-- Decorated, formatted and native captions need their own existing receiver.
		local fields = { type = true, id = true, i18n = true, disabled_when = true,
			disabled_reason_key = true, platforms = true, unavailable = true, reason_key = true }
		for field in next, item do if not fields[field] then return nil end end
		local owner, translate = rawget(R, "command_caption_receiver"), rawget(i18n, "get")
		if getmetatable(R) ~= nil or getmetatable(i18n) ~= nil or type(owner) ~= "function" or type(translate) ~= "function" then return nil end
		local function current()
			return getmetatable(R) == nil and rawget(R, "command_caption_receiver") == owner
				and getmetatable(i18n) == nil and rawget(i18n, "get") == translate
				and _cache == root and getmetatable(root) == nil and rawget(root, manifest_key) == rows
				and reasoned_group_current(source) and find_item_by_id(manifest_key, row_id) == item
		end
		return function()
			if not current() then return nil end
			local caption = translate(key)
			if not current() or type(caption) ~= "string" or caption == "" or caption == key then return nil end
			return caption
		end, current
	end

	--- Supplies an ordered declared child template as provider data.
	--- Includes reuse the original command declaration and retained readiness gate.
	--- Native owners provide only callbacks, current caption values and child data.
	--- @param manifest_key string Owning shared child declaration.
	--- @param commands table Native command owners.
	--- @param getters table Native state and caption readers.
	--- @param children table Native group data and zero-argument list providers indexed by identity.
	--- @return table|nil rows
	local function template_rows(manifest_key, commands, getters, children, status_definition)
		commands, getters, children = commands or {}, getters or {}, children or {}
		local visiting = {}
		local function native_children(key, id, provider)
			local ok, supplied = false, nil
			if type(provider) == "function" then ok, supplied = pcall(provider) end
			local valid, count, maximum = ok and type(supplied) == "table", 0, 0
			if valid then
				for index, child in next, supplied do
					count = count + 1
					if type(index) ~= "number" or index % 1 ~= 0 or index < 1 then
						valid = false
					else
						maximum = math.max(maximum, index)
					end
					if type(child) ~= "table" or rawget(child, "title") ~= nil
						or rawget(child, "fn") ~= nil or rawget(child, "menu") ~= nil
						or (rawget(child, "separator") ~= nil and type(rawget(child, "separator")) ~= "boolean")
						or (rawget(child, "separator") ~= true and (type(rawget(child, "label")) ~= "string"
							or rawget(child, "label") == "")) then valid = false end
				end
			end
			if not valid or count ~= maximum then
				Logger.error(LOG, "Invalid native child provider '%s.%s' — template rows refused.", key, tostring(id))
				return nil
			end
			local canonical = {}
			for index = 1, count do canonical[index] = rawget(supplied, index) end
			return canonical
		end
		-- Omission is only for declared inert presentation; preflight before any getter or action.
		local function inert_presentation(key, row_id, checking)
			local declaration = get_menu_def(key)
			if getmetatable(declaration) ~= nil then return false end
			local count, maximum = 0, 0
			for index in next, declaration do
				if type(index) ~= "number" or index % 1 ~= 0 or index < 1 then return false end
				count, maximum = count + 1, math.max(maximum, index)
			end
			if checking[key] or count == 0 or count ~= maximum then return false end
			if row_id ~= nil then
				local matches = 0
				for _, item in ipairs(declaration) do
					if type(item) == "table" and rawget(item, "id") == row_id then matches = matches + 1 end
				end
				if matches ~= 1 then return false end
			end
			checking[key] = true
			for _, item in ipairs(declaration) do
				if type(item) ~= "table" or getmetatable(item) ~= nil then return false end
				local fields
				if item.type == "include" then
					fields = { type = true, section = true, row_id = true }
					if type(item.section) ~= "string" or item.section == ""
						or (item.row_id ~= nil and (type(item.row_id) ~= "string" or item.row_id == ""))
						or not inert_presentation(item.section, item.row_id, checking) then return false end
				elseif item.type == "---" then
					fields = { type = true, platforms = true, unavailable = true }
					if item.unavailable ~= nil and item.unavailable ~= "hide" then return false end
				elseif item.type == "label" or item.type == "section_header" then
					fields = { type = true, id = true, i18n = true, platforms = true, unavailable = true }
					if type(item.i18n) ~= "string" or item.i18n == ""
						or (item.id ~= nil and (type(item.id) ~= "string" or item.id == ""))
						or (item.type == "label" and item.id == nil) then return false end
					if item.type == "section_header" then
						fields.reason_key = true
						if item.unavailable ~= nil and item.unavailable ~= "hide" and item.unavailable ~= "grey" then return false end
						if item.unavailable == "grey" and item.reason_key == nil then return false end
						if item.reason_key ~= nil and (type(item.reason_key) ~= "string" or item.reason_key == ""
							or item.unavailable == "hide") then return false end
					elseif item.unavailable ~= nil and item.unavailable ~= "hide" then return false end
				else return false end
				for field in next, item do if not fields[field] then return false end end
				if item.platforms ~= nil then
					if type(item.platforms) ~= "table" or getmetatable(item.platforms) ~= nil then return false end
					local seen, count, maximum = {}, 0, 0
					for index, value in next, item.platforms do
						if type(index) ~= "number" or index % 1 ~= 0 or index < 1
							or (value ~= "ahk" and value ~= "hs" and value ~= "linux") or seen[value] then return false end
						seen[value], count, maximum = true, count + 1, math.max(maximum, index)
					end
					if count == 0 or count ~= maximum then return false end
				end
			end
			checking[key] = nil
			return true
		end
		local function collect(key, row_id)
			local declaration = status_definition or get_menu_def(key)
			if row_id ~= nil then
				local selected, matches = nil, 0
				for _, item in ipairs(declaration) do
					if type(item) == "table" and item.id == row_id then selected, matches = item, matches + 1 end
				end
				if type(row_id) ~= "string" or row_id == "" or matches ~= 1 then
					Logger.error(LOG, "Missing or ambiguous child-template row '%s.%s' — rows refused.", key, tostring(row_id))
					return nil
				end
				declaration = { selected }
			end
			if visiting[key] or #declaration == 0 then
				Logger.error(LOG, "Missing or cyclic child template '%s' — provider rows refused.", key)
				return nil
			end
			visiting[key] = true
			local rows = {}
			for _, item in ipairs(declaration) do
				local prefix = command_literal_prefix(item)
				if prefix == nil then
					Logger.error(LOG, "Invalid literal command prefix in '%s' — rows refused.", key)
					return nil
				end
				local caption_layout, caption_joiner
				if type(item) == "table" then
					caption_layout, caption_joiner = rawget(item, "caption_layout"), rawget(item, "caption_joiner")
				end
				if (caption_layout ~= nil or caption_joiner ~= nil) and
					((item.type ~= "label" and item.type ~= "command" and item.type ~= "group")
					or (caption_layout ~= "prefix" and caption_layout ~= "suffix")
					or type(caption_joiner) ~= "string" or caption_joiner:find("%c")
					or type(item.caption_getter) ~= "string" or item.caption_getter == "") then
					Logger.error(LOG, "Invalid inert caption layout in '%s' — rows refused.", key)
					return nil
				end
				if item.caption_count_policy ~= nil and not translated_count_policy(item) then return nil end
				if item.caption_format ~= nil and is_for_platform(item) and read_numbered_caption(item, getters, i18n) == nil then return nil end
				if item.caption_source ~= nil and is_for_platform(item) and read_native_caption(item, getters) == nil then return nil end
				if item.caption_getters ~= nil then
					local names = item.caption_getters
					if item.caption_getter ~= nil or item.caption_source ~= nil or caption_layout ~= nil
						or not ({command = true, check = true, group = true, label = true})[item.type]
						or type(item.i18n) ~= "string" or item.i18n == ""
						or type(names) ~= "table" or getmetatable(names) ~= nil then return nil end
					local count, maximum = 0, 0
					for index, name in next, names do
						if type(index) ~= "number" or index < 1 or index % 1 ~= 0
							or type(name) ~= "string" or name == "" or (is_for_platform(item) and type(getters[name]) ~= "function") then return nil end
						count, maximum = count + 1, math.max(maximum, index)
					end
					if count == 0 or count ~= maximum then return nil end
				end
				if item.on_refusal ~= nil and item.type ~= "include" then
					Logger.error(LOG, "Invalid presentation omission policy in '%s' — rows refused.", key)
					return nil
				end
				if is_for_platform(item) or (item.type == "section_header" and item.unavailable == "grey") then
					local row
					if item.type == "include" then
						local fields = { type = true, section = true, row_id = true, present_when = true, on_refusal = true }
						local target = type(item.section) == "string" and get_menu_def(item.section) or {}
						local omit = item.on_refusal == "omit_presentation"
						local valid = type(item.section) == "string" and item.section ~= ""
							and (item.on_refusal == nil or omit) and (omit or #target > 0)
						for field in pairs(item) do if not fields[field] then valid = false end end
						if item.row_id ~= nil then
							local matches = 0
							if type(item.row_id) ~= "string" or item.row_id == "" then
								valid = false
							elseif omit then
								for _, child in next, target do
									if type(child) == "table" and rawget(child, "id") == item.row_id then matches = matches + 1 end
								end
							else
								for _, child in ipairs(target) do
									if type(child) == "table" and child.id == item.row_id then matches = matches + 1 end
								end
							end
							valid = valid and type(item.row_id) == "string" and item.row_id ~= "" and matches == 1
						end
						if not valid then
							Logger.error(LOG, "Invalid child-template include in '%s' — rows refused.", key)
							return nil
						end
						local present = true
						if item.present_when ~= nil then
							local getter = type(item.present_when) == "string" and item.present_when ~= "" and getters[item.present_when]
							local ok, value = false, nil
							if type(getter) == "function" then ok, value = pcall(getter) end
							if not ok or type(value) ~= "boolean" then
								Logger.error(LOG, "Invalid child-template presence getter in '%s' — rows refused.", key)
								return nil
							end
							present = value
						end
						local presentation_valid = not omit or inert_presentation(item.section, item.row_id, {})
						if not presentation_valid then
							Logger.error(LOG, "Invalid inert presentation include '%s' in '%s' — presentation omitted.", item.section, key)
						elseif present then
							local included = type(item.section) == "string" and collect(item.section, item.row_id) or nil
							if not included then return nil end
							for _, child in ipairs(included) do rows[#rows + 1] = child end
						end
					elseif item.type == "list" then
						-- reason_key explains the platforms the list is not for; it draws nothing here.
						local fields = { type = true, id = true, platforms = true, unavailable = true, reason_key = true }
						for field in pairs(item) do
							if not fields[field] then
								Logger.error(LOG, "Invalid child-template list in '%s' — rows refused.", key)
								return nil
							end
						end
						local provider = type(item.id) == "string" and item.id ~= "" and children[item.id]
						local supplied = native_children(key, item.id, provider)
						if not supplied then return nil end
						for _, child in ipairs(supplied) do rows[#rows + 1] = child end
					elseif item.type == "---" then
						row = { separator = true }
					elseif status_definition and item.type == "label" then
						row = { label = i18n.get(item.i18n), disabled = true }
					elseif item.type == "label" then
						local fields = { type = true, id = true, i18n = true, platforms = true, unavailable = true, caption_getter = true, caption_getters = true, caption_layout = true, caption_joiner = true }
						local valid = type(item.id) == "string" and item.id ~= ""
							and type(item.i18n) == "string" and item.i18n ~= ""
							and (item.unavailable == nil or item.unavailable == "hide")
						valid = valid and (item.caption_getter == nil or (type(item.caption_getter) == "string"
							and item.caption_getter ~= "" and type(item.id) == "string" and item.id ~= ""))
						for field in pairs(item) do if not fields[field] then valid = false end end
						if not valid then
							Logger.error(LOG, "Invalid inert label in template '%s' — provider rows refused.", key)
							return nil
						end
						row = { label = i18n.get(item.i18n), disabled = true }
					elseif item.type == "section_header" then
						local fields = { type = true, id = true, i18n = true, platforms = true,
							unavailable = true, reason_key = true, caption_getter = true }
						local valid = (item.id == nil or (type(item.id) == "string" and item.id ~= ""))
							and type(item.i18n) == "string" and item.i18n ~= ""
							and (item.unavailable == nil or item.unavailable == "hide" or item.unavailable == "grey")
							and (item.unavailable ~= "grey" or item.reason_key ~= nil)
							and (item.reason_key == nil or (type(item.reason_key) == "string"
								and item.reason_key ~= "" and item.unavailable ~= "hide"))
						valid = valid and (item.caption_getter == nil or (type(item.caption_getter) == "string"
							and item.caption_getter ~= "" and type(item.id) == "string" and item.id ~= ""))
						for field in pairs(item) do if not fields[field] then valid = false end end
						if not valid then
							Logger.error(LOG, "Invalid section header in template '%s' — provider rows refused.", key)
							return nil
						end
						if is_for_platform(item) then
							row = { label = i18n.section(item.i18n), disabled = true }
						else
							local stand_in = greyed_stand_in(key, item)
							if not stand_in then return nil end
							row = { label = stand_in.title, disabled = true, tooltip = stand_in.tooltip }
						end
					elseif item.type == "command" then
						row = R.command_row(key, item.id, commands, getters)
						if not row then return nil end
					elseif item.type == "check" then
						row = R.check_row(key, item.id, commands, getters)
						if not row then return nil end
					elseif item.type == "group" and (type(children[item.id]) == "table" or type(children[item.id]) == "function") then
						local title
						if item.caption_count_policy ~= nil then
							title = read_translated_count_caption(item, getters, i18n, platform)
							if title == nil then return nil end
						end
						if item.caption_format ~= nil then
							title = read_numbered_caption(item, getters, i18n)
							if title == nil then return nil end
						end
						if item.caption_source ~= nil then
							title = read_native_caption(item, getters)
							if title == nil then return nil end
						end
						if has_caption_layout(item) then
							title = explicit_caption(item, getters, i18n.get(item.i18n))
							if title == nil then return nil end
						end
						local items = children[item.id]
						if type(items) == "function" then items = native_children(key, item.id, items) end
						if not items then return nil end
						row = { label = title or i18n.get(item.i18n), items = items }
						if item.disabled_when ~= nil and R.resolve_disabled_when(key, item.id, getters) then
							row.disabled = true
							row.disabled_reason_key = item.disabled_reason_key
						end
					else
						Logger.error(LOG, "Missing child data or unsupported row in template '%s' — provider rows refused.", key)
						return nil
					end
					if row and item.caption_getters ~= nil and item.type ~= "command" and item.type ~= "check" then
						local title = read_caption_values(item, getters, i18n)
						if title == nil then return nil end
						row.label = prefix .. title
					end
					if row and item.caption_format == nil and item.caption_source == nil and item.caption_getter ~= nil and not
						((item.type == "command" or item.type == "group") and has_caption_layout(item)) then
						local raw_title = i18n.get(item.i18n)
						local layout = caption_layout
						if item.type == "label" or item.type == "section_header" then
							local _, source_slot = caption_format(raw_title, "")
							local valid = layout == nil and source_slot or layout ~= nil and not source_slot
								and type(raw_title) == "string" and raw_title ~= "" and raw_title ~= item.i18n
							if not valid then
								Logger.error(LOG, "Invalid inert caption format in template '%s' — provider rows refused.", key)
								return nil
							end
						end
						local getter = getters[item.caption_getter]
						local value
						if layout ~= nil then value = ""
						else value = type(getter) == "function" and getter() or nil end
						local title = item.type == "section_header" and row.label or raw_title
						if type(value) ~= "string" then
							Logger.error(LOG, "Invalid caption getter in template '%s' — provider rows refused.", key)
							return nil
						end
						local caption, formatted = caption_format(title, value)
						if layout ~= nil then
							caption = explicit_caption(item, getters, raw_title)
							if caption == nil then return nil end
							formatted = true
						end
						if (item.type == "label" or item.type == "section_header") and not formatted then
							Logger.error(LOG, "Invalid inert caption format in template '%s' — provider rows refused.", key)
							return nil
						end
						row.label = prefix .. caption
					end
					if row then rows[#rows + 1] = row end
				end
			end
			visiting[key] = nil
			return rows
		end
		return collect(manifest_key)
	end

	function R.template_rows(manifest_key, commands, getters, children)
		return template_rows(manifest_key, commands, getters, children)
	end

	--- Supplies inert status declared on an existing live provider row.
	--- No callbacks, getters or children can be declared in status data.
	--- @param manifest_key string Owning menu declaration.
	--- @param row_id string Existing provider identity.
	--- @param status string Named native status to project.
	--- @return table|nil rows
	function R.status_rows(manifest_key, row_id, status)
		local owner = find_item_by_id(manifest_key, row_id)
		-- Inert data from a single global declaration is shared across drivers.
		-- Platform variants still need one native owner; ambiguous data refuses.
		if owner == nil then
			for _, item in ipairs(get_menu_def(manifest_key)) do
				if type(item) == "table" and item.id == row_id then
					if owner ~= nil then return nil end
					owner = item
				end
			end
		end
		local statuses = owner and owner.status_rows
		local declaration = type(statuses) == "table" and statuses[status]
		if type(declaration) ~= "table" or #declaration == 0 then
			Logger.error(LOG, "Missing provider status '%s.%s.%s' — rows refused.", manifest_key, row_id, status)
			return nil
		end
		for _, item in ipairs(declaration) do
			if type(item) ~= "table" then return nil end
			local label = (item.type == "label" or item.type == "section_header")
				and type(item.i18n) == "string" and item.i18n ~= ""
			if item.type ~= "---" and not label then return nil end
			for field in pairs(item) do
				if field ~= "type" and not (label and field == "i18n") then return nil end
			end
		end
		return template_rows(manifest_key, {}, {}, {}, declaration)
	end

	--- Supplies a declared checkbox as provider data through the shared policy.
	--- A retained callback rechecks its declared readiness before delivery.
	--- @param manifest_key string Owning menu declaration.
	--- @param row_id string Declared checkbox identity.
	--- @param commands table Native mutation owners.
	--- @param getters table Native state readers.
	--- @return table|nil row
	function R.check_row(manifest_key, row_id, commands, getters)
		commands, getters = commands or {}, getters or {}
		local item = find_item_by_id(manifest_key, row_id)
		if item ~= nil and item.type == "check" then
			local built = command_item(item, manifest_key, commands, getters)
			if not built then return nil end
			local action = built.fn
			return tag_row({
				label = built.title, checked = built.checked, disabled = built.disabled,
				tooltip = built.disabled and built.tooltip or nil,
				action = type(action) == "function" and function(...)
					if R.resolve_disabled_when(manifest_key, row_id, getters) then return false end
					return action(...)
				end or nil,
			}, manifest_key, row_id)
		end
		Logger.error(LOG, "Missing declared checkbox '%s.%s' — provider row refused.", manifest_key, row_id)
		return nil
	end

	--- Builds a menu items table from a manifest menu definition array.
	---
	--- ``manifest_key``      — key in menu_manifest.json (e.g. ``"shortcuts_menu"``)
	--- ``category``          — human-readable category name for debug logs
	--- ``action_handlers``   — table of id → function(items, ctx) for ``action``
	---   entries. Each handler appends its items to the list in place.
	--- ``group_builders``    — optional table of group_id → function(ctx) → table|nil
	---   for ``group`` entries. Returns ``{title, menu}``, a raw items list, or nil.
	--- ``list_providers``    — optional table of list_id → function(ctx) → rows for
	---   ``list`` entries. A provider returns DATA, never menu rows: each row is
	---   ``{label, action?, items?, checked?, disabled?, separator?}`` and this
	---   renderer turns it into the menu shape. The asymmetry is the point — a
	---   provider that could return a finished row would be building menu rows
	---   outside the renderer again, which is what the list type exists to stop.
	--- ``ctx``               — menu context passed through to handlers.
	--- @param manifest_key string
	--- @param category string
	--- @param action_handlers table|nil
	--- @param group_builders table|nil
	--- @param ctx table
	--- @param list_providers table|nil
	--- @return table
	function R.build(manifest_key, category, action_handlers, group_builders, ctx, list_providers)  -- luacheck: ignore 212
		action_handlers  = action_handlers or {}
		group_builders   = group_builders or {}
		list_providers   = list_providers or {}
		local menu_def    = get_menu_def(manifest_key)
		local result      = {}
		local item_count  = 0     -- real items added so far
		local pending_sep = false -- separator deferred until next real item

		local function flush_sep()
			if pending_sep and item_count > 0 then
				table.insert(result, { title = "-" })
			end
			pending_sep = false
		end

		-- Read once for the whole build: `commands` answers a row's declared
		-- behaviour and `state_getters` answers its checked_when / disabled_when
		-- keys. Both were resolved inside the check/command branch until the
		-- `toggle` branch needed them too.
		local commands = (type(ctx) == "table" and type(ctx.commands) == "table") and ctx.commands or {}
		local getters  = (type(ctx) == "table" and type(ctx.state_getters) == "table") and ctx.state_getters or {}

		-- The rows each entry draws are read off `result` when the next entry
		-- starts: the branches below leave through `goto continue`, whose label
		-- must stay last in its block.
		local roles, settled, previous, off_reason_key = {}, 0, nil, nil
		local function settle_previous_item()
			if previous == nil then return end
			if #result > settled and previous.submenu_off_reason_key ~= nil
				and enable_row_reads_off(manifest_key, previous, getters) then
				off_reason_key = previous.submenu_off_reason_key
			end
			local role = off_rule_role(previous)
			for index = settled + 1, #result do
				roles[result[index]] = role
				-- The rows a driver draws below its setting are captions of it.
				if role == "driver_grayed" and result[index].title ~= "-" then role = "plain" end
			end
			settled = #result
		end

		for _, item in ipairs(menu_def) do
			settle_previous_item()
			-- An entry that is not a record draws no row and holds no field to settle.
			previous = type(item) == "table" and item or nil
			local prefix = command_literal_prefix(item)
			if prefix == nil then
				Logger.error(LOG, "Invalid literal command prefix in '%s' — row refused.", manifest_key)
				goto continue
			end
			if not is_for_platform(item) then
				-- A row this platform does not have is hidden: not applicable here
				-- (`unavailable = "hide"`), or not yet classified. A row declared
				-- `unavailable = "grey"` is not yet ported here, and the maintainer
				-- wants it seen: a disabled stand-in with the short form of its
				-- reason, the full one staying in the health check.
				if item.unavailable == "grey" then
					local stand_in = tag_row(greyed_stand_in(manifest_key, item), manifest_key,
						(item.type == "feature" and item.path) or item.id)
					if stand_in then
						if rawget(item, "label_prefix") ~= nil then stand_in.title = prefix .. stand_in.title end
						flush_sep()
						table.insert(result, stand_in)
						item_count = item_count + 1
					end
				end
				goto continue
			end

			if item.caption_count_policy ~= nil and not translated_count_policy(item) then goto continue end
			local t = item.type

			if t == "---" then
				-- Defer separator — only flush when a real item follows.
				pending_sep = true
				goto continue

			elseif t == "toggle" then
				-- The category's master switch: a CHECK row, first in its submenu.
				--
				-- It rendered as a plain row whose label alternated between two keys
				-- — « ✅ … enabled (click to disable) » and « ❌ … disabled (click to
				-- enable) » — so the one row that governs a whole submenu was the only
				-- on/off row of the tray that was not a checkbox, and its state was
				-- readable only from its words. One key names it now, and the tick
				-- carries the state exactly as a `check` row's does.
				local toggle_id  = type(item.id) == "string" and item.id or "category_toggle"
				local cmd_id     = type(item.command) == "string" and item.command or toggle_id
				local fn         = commands[cmd_id]
				local i18n_key   = type(item.i18n) == "string" and item.i18n or ""

				if i18n_key == "" then
					Logger.warn(LOG, "'toggle' item in '%s' declares no i18n — skipped.", manifest_key)
				elseif type(fn) ~= "function" then
					-- An ERROR, not a note: the submenu is shown without its switch, so
					-- the category cannot be turned on from the tray. This was a DEBUG
					-- line on the premise that a tray parent can toggle instead; none can.
					Logger.error(LOG, "No command '%s' for the '%s' category switch — its submenu has no way to "
						.. "turn it on or off.", tostring(cmd_id), manifest_key)
				else
					local reason = item.disabled_reason_key
					if reason ~= nil and (type(reason) ~= "string" or reason == "") then
						Logger.error(LOG, "Invalid disabled reason for toggle '%s' — skipped.", toggle_id)
						goto continue
					end
					local disabled = R.resolve_disabled_when(manifest_key, toggle_id, getters)
					local title = i18n.get(i18n_key)
					if disabled and reason ~= nil then
						reason = disabled_reason(manifest_key, item, getters)
						if reason == nil then goto continue end
						reason = i18n.get(reason)
						title = title .. " — " .. reason_head(reason)
						fn = nil
					end
					flush_sep()
					table.insert(result, tag_row({
						title    = title,
						fn       = fn,
						checked  = R.resolve_checked_when(manifest_key, toggle_id, getters),
						disabled = disabled or nil,
						tooltip  = disabled and reason or nil,
					}, manifest_key, item.id))
					item_count = item_count + 1
				end

			elseif t == "feature" then
				-- A driver that draws a feature switch HERE registers its path in
				-- ctx.feature_rows (path -> function returning one row of data): the
				-- manifest then decides that the row exists and where it hangs.
				-- Without a registration the row is the caller's, as before — macOS
				-- builds its own shortcut feature rows.
				local path = type(item.path) == "string" and item.path or ""
				local providers = type(ctx) == "table" and type(ctx.feature_rows) == "table"
					and ctx.feature_rows or {}
				local provider = providers[path]
				if type(provider) == "function" then
					local ok, row = pcall(provider)
					if not ok or type(row) ~= "table" then
						Logger.error(LOG, "Feature row '%s' in '%s' failed: %s — row skipped.",
							path, manifest_key, tostring(row))
					else
						local rendered = render_rows({ row }, path, 1)
						if rendered[1] then
							flush_sep()
							table.insert(result, tag_row(rendered[1], manifest_key, path))
							item_count = item_count + 1
						end
					end
				end

			elseif t == "action" then
				local action_id = type(item.id) == "string" and item.id or ""
				if action_id ~= "" and type(action_handlers[action_id]) == "function" then
					flush_sep()
					local ok = call_isolated(manifest_key, action_id, action_handlers[action_id], result, ctx)
					if ok then item_count = item_count + 1 end
				else
					-- A manifest entry with an id but no matching handler renders one
					-- item short, permanently and undetected — log so a drifted
					-- manifest/handler pairing surfaces instead of vanishing silently.
					Logger.warn(LOG, "No 'action' handler registered for id '%s' in '%s' — item skipped.",
						tostring(action_id), manifest_key)
				end

			elseif t == "section_header" then
				local i18n_key = type(item.i18n) == "string" and item.i18n or ""
				if i18n_key ~= "" then
					flush_sep()
					-- A driver may enrich a header's TEXT — macOS puts the group's
					-- hotstring count in it — without owning the ROW. Given the hook,
					-- the manifest still decides that the header exists, where it sits
					-- and which key names it; without one, a driver that wanted a count
					-- had to build the header itself, and then the whole block around
					-- it, which is how that menu stayed hand-assembled.
					local label = nil
					if type(ctx) == "table" and type(ctx.section_label) == "function" then
						local ok, enriched = pcall(ctx.section_label, i18n_key)
						if ok and type(enriched) == "string" and enriched ~= "" then
							label = enriched
						end
					end
					table.insert(result, { title = label or i18n.section(i18n_key), disabled = true })
					item_count = item_count + 1
				end

			elseif t == "group" then
				local group_id  = type(item.id)   == "string" and item.id   or ""
				local i18n_key  = type(item.i18n) == "string" and item.i18n or ""
				if group_id == "" or (i18n_key == "" and item.caption_source ~= "native") then
					Logger.warn(LOG, "group item missing id or i18n in '%s' — skipped.", manifest_key)
					goto continue
				end
				if item.disabled_reason_key ~= nil then
					local root = get_manifest_root()
					local source = reasoned_group_snapshot(menu_def)
					local state = reasoned_group_snapshot(getters)
					local builders = reasoned_group_snapshot(group_builders)
					if getmetatable(R) ~= nil then goto continue end
					local group_owner, render_owner = rawget(R, "group_row"), rawget(R, "render_rows")
					local builtin_owner, disabled_owner = rawget(R, "build_builtin_group"), rawget(R, "resolve_disabled_when")
					if type(group_owner) ~= "function" or type(render_owner) ~= "function"
						or type(builtin_owner) ~= "function" or type(disabled_owner) ~= "function" then goto continue end
					local context_getters = type(ctx) == "table" and rawget(ctx, "state_getters") or nil
					local context_fields = {}
					if type(ctx) == "table" then
						if getmetatable(ctx) ~= nil then goto continue end
						for key, value in next, ctx do context_fields[key] = value end
					end
					if not source or not state or not builders then goto continue end
					local built
					if type(group_builders[group_id]) == "function" then
						local ok
						ok, built = call_isolated(manifest_key, group_id, group_builders[group_id], ctx)
					else built = builtin_owner(group_id, ctx) end
					if type(built) ~= "table" then goto continue end
					local child = type(built.items) == "table" and render_rows(built.items, group_id, 1)
						or (type(built.menu) == "table" and built.menu or built)
					local child_source = reasoned_group_snapshot(child)
					local built_source = reasoned_group_snapshot(built)
					local inherited_disabled = built.disabled
					local projected = group_owner(manifest_key, group_id, child, getters)
					if not projected or not rawequal(projected.submenu, child) then goto continue end
					if inherited_disabled then projected.disabled = true end
					local rendered = render_owner({ projected }, group_id)
					-- Complete all foreign reads before the final pure source/owner checks.
					local current_root = get_manifest_root()
					if not rawequal(current_root, root) or not rawequal(rawget(root, manifest_key), menu_def)
						or getmetatable(R) ~= nil
						or not rawequal(rawget(R, "group_row"), group_owner) or not rawequal(rawget(R, "render_rows"), render_owner)
						or not rawequal(rawget(R, "build_builtin_group"), builtin_owner)
						or not rawequal(rawget(R, "resolve_disabled_when"), disabled_owner)
						or (type(ctx) == "table" and not rawequal(rawget(ctx, "state_getters"), context_getters))
						or not reasoned_group_current(source) or not reasoned_group_current(state)
						or not reasoned_group_current(builders) or not reasoned_group_current(child_source)
						or not reasoned_group_current(built_source)
						or #rendered ~= 1 or not rawequal(rendered[1].menu, child) then goto continue end
					if type(ctx) == "table" then
						if getmetatable(ctx) ~= nil then goto continue end
						local changed = false
						for key, value in next, ctx do
							if not rawequal(value, rawget(context_fields, key)) then changed = true; break end
						end
						for key, value in next, context_fields do
							if not rawequal(value, rawget(ctx, key)) then changed = true; break end
						end
						if changed then goto continue end
					end
					flush_sep()
					table.insert(result, rendered[1])
					item_count = item_count + 1
					goto continue
				end
				local label = i18n.get(i18n_key)
				if item.caption_count_policy ~= nil then
					label = read_translated_count_caption(item, getters, i18n, platform)
					if label == nil then goto continue end
				end
				if item.caption_format ~= nil then
					label = read_numbered_caption(item, getters, i18n)
					if label == nil then goto continue end
				end
				if item.caption_source ~= nil then
					label = read_native_caption(item, getters)
					if label == nil then goto continue end
				end
				if item.caption_getters ~= nil then
					label = read_caption_values(item, getters, i18n)
					if label == nil then goto continue end
				end
				if has_caption_layout(item) then
					label = explicit_caption(item, getters, label)
					if label == nil then goto continue end
				end
				local built = nil
				if type(group_builders[group_id]) == "function" then
					local _ok
					_ok, built = call_isolated(manifest_key, group_id, group_builders[group_id], ctx)
				else
					built = R.build_builtin_group(group_id, ctx)
				end
				if type(built) == "table" then
					flush_sep()
					-- Three accepted shapes, and the third is why a group builder no
					-- longer has to assemble driver rows: `items` is provider DATA,
					-- materialised here exactly as a `list` row's is. `menu` is a
					-- finished tree in the driver's own dialect, and a bare array is
					-- the same thing without the wrapper — both predate the renderer
					-- and stay accepted so a group can move when its author is ready
					-- rather than all at once.
					local sub_menu
					if type(built.items) == "table" then
						sub_menu = render_rows(built.items, group_id, 1)
					else
						sub_menu = type(built.menu) == "table" and built.menu or built
					end
					local sub_disabled = built.disabled or nil
					-- A group declaring checked_when ticks its title, as a category's
					-- parent row shows its switch (the key-combinations group).
					local sub_checked = nil
					if type(item.checked_when) == "table" then
						sub_checked = R.resolve_checked_when(manifest_key, group_id, getters)
					end
					table.insert(result, { title = label, menu = sub_menu, disabled = sub_disabled, checked = sub_checked })
					item_count = item_count + 1
				end

			elseif t == "list" then
				local list_id = type(item.id) == "string" and item.id or ""
				if list_id == "" or type(list_providers[list_id]) ~= "function" then
					-- Same class of bug as the "action" branch: an entry
					-- whose provider is missing either belongs on this platform (and the
					-- caller's list_providers table has a hole) or needs a `platforms`
					-- restriction. Silence here is a menu section that vanishes.
					Logger.warn(LOG, "No 'list' provider registered for id '%s' in '%s' — item skipped.",
						tostring(list_id), manifest_key)
					goto continue
				end
				local ok_list, rows = call_isolated(manifest_key, list_id, list_providers[list_id], ctx)
				if ok_list and type(rows) == "table" and #rows > 0 then
					flush_sep()
					-- list_id is passed on purpose: every warning and the depth-truncation
					-- ERROR inside render_rows names it, and the top-level call was once
					-- the one caller omitting it — so the single diagnostic that
					-- identifies a truncated list said "List 'nil'".
					for _, row in ipairs(render_rows(rows, list_id, 1, manifest_key .. "/" .. list_id)) do
						table.insert(result, row)
						item_count = item_count + 1
					end
				end

			elseif t == "check" or t == "command" then
				-- The declarative row: everything about it is in the manifest, and
				-- the driver supplies only a NAMED behaviour.
				--
				-- WHY THIS TYPE EXISTS. The other types that carried behaviour —
				-- "action", and "dynamic" until it was retired — hand the manifest key
				-- to a driver function that builds the row itself. That is why 639 rows lived outside this
				-- file: the manifest described the SLOT and three drivers each wrote
				-- the row. And they wrote it differently — Linux appended " ✓" to the
				-- title while its own tray adapter has supported a native GTK check
				-- item all along, so the same setting looked like a tick on one OS
				-- and a checkbox on the others.
				--
				-- Here the row is built ONCE, from `i18n`, `checked_when` and
				-- `disabled_when`, and the driver registers `ctx.commands[id]` — one
				-- function per BEHAVIOUR rather than one builder per row. A row that
				-- reads the same on three drivers is the point; a shared renderer that
				-- cannot build a checkbox was never going to deliver it.
				local built = command_item(item, manifest_key, commands, getters)
				if built then
					flush_sep()
					table.insert(result, built)
					item_count = item_count + 1
				end

			elseif t == "choice" then
				local row = choice_row_data(item, manifest_key, commands, getters)
				if not row then goto continue end
				local rendered = render_rows({ row }, item.id, 1)
				if #rendered > 0 then
					flush_sep()
					table.insert(result, rendered[1])
					item_count = item_count + 1
				end

			else
				Logger.warn(LOG, "Unknown item type '%s' in '%s' — skipped.", tostring(t), manifest_key)
			end

			::continue::
		end
		settle_previous_item()

		local finished = normalize_separators(result)
		local missing, capability = unavailable_capability(manifest_key, menu_def)
		if missing ~= nil then
			apply_capability_gate(finished, roles, capability.reason_key, capability_fix_refs(missing))
		elseif off_reason_key ~= nil then
			apply_category_off(finished, roles, off_reason_key)
		end
		return finished
	end




	-- ==================================================
	-- ===== 1.4) Manifest Data Accessors ===============
	-- ==================================================

	--- Returns the full parsed manifest root, or nil on failure.
	--- @return table|nil
	function R.get_root()
		return get_manifest_root()
	end

	--- Returns the array at ``key`` in the manifest, or an empty table.
	--- @param key string
	--- @return table
	function R.get_array(key)
		return get_menu_def(key)
	end


	--- Returns independently owned Dynamic family child records in manifest order.
	--- Callers select their native section alias and supply only live state.
	--- @return table[] families
	function R.get_dynamic_hotstring_families()
		local root = get_manifest_root()
		local node = root and root.dynamic_hotstring_families
		local rows = type(node) == "table" and node.rows
		if type(rows) ~= "table" or #rows == 0 then
			error("Dynamic hotstring families require their shared menu declaration", 2)
		end
		local out, seen = {}, {}
		for _, row in ipairs(rows) do
			if type(row) ~= "table" then error("Dynamic hotstring family must be a record", 2) end
			local copy = require("core.text.engine.toml_codec.leaf_rows").clone_value(row)
			if row.separator == true then
				if row.id ~= nil then error("Dynamic separator cannot also be a family", 2) end
			else
				for _, key in ipairs({ "id", "section", "i18n", "legacy_key" }) do
					if type(row[key]) ~= "string" or row[key] == "" then
						error("Dynamic hotstring family requires " .. key, 2)
					end
				end
				if seen[row.id] then error("Duplicate Dynamic hotstring family: " .. row.id, 2) end
				seen[row.id] = true
				if row.linux_section ~= nil and (type(row.linux_section) ~= "string" or row.linux_section == "") then
					error("Dynamic hotstring Linux section must be a nonempty string", 2)
				end
			end
			out[#out + 1] = copy
		end
		return out
	end




	-- ==================================================
	-- ===== 1.5) Declarative Predicate Resolvers =======
	-- ==================================================


	--- Evaluates the declarative ``disabled_when`` predicate of a manifest item
	--- against a caller-supplied table of canonical state key → zero-arg getter.
	---
	--- The item is enabled only when EVERY key's getter returns truthy — it is
	--- disabled as soon as one is falsy. Items without the array are never
	--- disabled by this mechanism.
	---
	--- FAILS CLOSED. A missing getter means the manifest and the driver's getters
	--- have drifted; rendering an always-enabled item would silently expose a
	--- gated one.
	--- @param menu_key string
	--- @param item_id string
	--- @param getters table
	--- @return boolean
	function R.resolve_disabled_when(menu_key, item_id, getters)
		local item = find_item_by_id(menu_key, item_id)
		if item == nil then
			Logger.error(LOG, "No manifest item '%s.%s' — treating as disabled.", menu_key, item_id)
			return true
		end

		local keys = item.disabled_when
		if type(keys) ~= "table" or #keys == 0 then
			return false
		end

		for _, key in ipairs(keys) do
			if type(getters) ~= "table" or type(getters[key]) ~= "function" then
				Logger.error(LOG, "No getter for disabled_when key '%s' on item '%s.%s' — treating as disabled.", key, menu_key, item_id)
				return true
			end
			if not getters[key]() then
				return true
			end
		end

		return false
	end

	--- Evaluates the existing predicate once, retaining singleton native field presence.
	--- @param item table Canonical declaration.
	--- @param menu_key string Owning menu key.
	--- @param item_id string Declared identity.
	--- @param getters table Actual native state readers.
	--- @return boolean checked, boolean present
	local function checked_item(item, menu_key, item_id, getters)
		local keys = item.checked_when
		if type(keys) ~= "table" or #keys == 0 then return false, true end
		for _, key in ipairs(keys) do
			if type(getters) ~= "table" or type(getters[key]) ~= "function" then
				Logger.error(LOG, "No getter for checked_when key '%s' on item '%s.%s' — treating as unchecked.", key, menu_key, item_id)
				return false, true
			end
			local value = getters[key]()
			if not value then return false, #keys ~= 1 or value ~= nil end
		end
		return true, true
	end

	--- Evaluates the declarative ``checked_when`` predicate — the mirror of
	--- ``disabled_when``, checked only when EVERY getter returns truthy.
	---
	--- FAILS OPEN, unlike its sibling, and the asymmetry is deliberate. A checkmark
	--- is an ASSERTION to the user that something is currently on. Inventing one
	--- when the state cannot be read tells them a filter is active that is not —
	--- they stop looking for the setting, and the data they thought was excluded is
	--- being recorded. In both directions the safe answer is the one that does not
	--- overstate what is enabled.
	--- @param menu_key string
	--- @param item_id string
	--- @param getters table
	--- @return boolean
	function R.resolve_checked_when(menu_key, item_id, getters)
		local item = find_item_by_id(menu_key, item_id)
		if item == nil then
			Logger.error(LOG, "No manifest item '%s.%s' — treating as unchecked.", menu_key, item_id)
			return false
		end

		local checked = checked_item(item, menu_key, item_id, getters)
		return checked
	end


	--- Captures only the existing top-level declaration's inert boundaries.
	--- The second return is the exact source array: native loops must not infer
	--- ownership from a separately decoded or cached copy of that declaration.
	--- @return function|nil receive, table|nil declared
	function R.top_level_separator_receiver()
		local root = get_manifest_root()
		local declared = type(root) == "table" and rawget(root, "top_level")
		if type(root) ~= "table" or getmetatable(root) ~= nil or type(declared) ~= "table"
			or getmetatable(declared) ~= nil or #declared == 0 or getmetatable(R) ~= nil then return nil end
		for index in next, declared do
			if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #declared then return nil end
		end
		-- Admit every nested source before platform iteration can observe it.
		local source = reasoned_group_snapshot(declared)
		if not source then return nil end
		local record_owners = {}
		for index = 1, #declared do
			local row = rawget(declared, index)
			if type(row) ~= "table" or getmetatable(row) ~= nil or type(rawget(row, "id")) ~= "string" then return nil end
			if record_owners[row] then return nil end
			record_owners[row] = true
			if row.id == "---" then
				for field in next, row do
					if field ~= "id" and field ~= "type" and field ~= "platforms" and field ~= "reason_key"
						and field ~= "unavailable" then return nil end
				end
				if (row.type ~= nil and row.type ~= "---") or (row.unavailable ~= nil and row.unavailable ~= "hide")
					or (row.reason_key ~= nil and (type(row.reason_key) ~= "string" or row.reason_key == "")) then return nil end
				local allowed = rawget(row, "platforms")
				if allowed ~= nil then
					if type(allowed) ~= "table" or getmetatable(allowed) ~= nil or #allowed == 0 then return nil end
					local seen, count = {}, 0
					for key, token in next, allowed do
						if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #allowed
							or (token ~= "ahk" and token ~= "hs" and token ~= "linux") or seen[token] then return nil end
						seen[token], count = true, count + 1
					end
					if count ~= #allowed then return nil end
				end
			end
		end
		local owner = rawget(R, "top_level_separator_receiver")
		local render_owner = rawget(R, "render_rows")
		if not source or type(owner) ~= "function" or type(render_owner) ~= "function" then return nil end
		local function current()
			return getmetatable(R) == nil and rawget(R, "top_level_separator_receiver") == owner
				and rawget(R, "render_rows") == render_owner
				and get_manifest_root() == root and rawget(root, "top_level") == declared and reasoned_group_current(source)
		end
		if not current() then return nil end
		return function(row)
			if not current() then return nil end
			if row == "current" then return true end
			if type(row) ~= "table" or getmetatable(row) ~= nil then return nil end
			local matches = 0
			for _, entry in ipairs(declared) do if rawequal(row, entry) then matches = matches + 1 end end
			if matches ~= 1 or rawget(row, "id") ~= "---" or not is_for_platform(row) then return nil end
			-- Shared inert projection; normalization remains the existing renderer's.
			return { separator = true }
		end, declared
	end

	--- Captures one canonical parent before its actual native child producer runs.
	--- @param manifest_key string Existing canonical menu section.
	--- @param row_id string Identified group to receive the completed child.
	--- @return function|nil receiver No native state is read during admission.
	function R.group_receiver(manifest_key, row_id)
		local root, rows = get_manifest_root(), get_menu_def(manifest_key)
		local selected, matches = nil, 0
		for _, item in ipairs(rows) do
			if type(item) ~= "table" or getmetatable(item) ~= nil then return nil end
			if item.id == row_id then selected, matches = item, matches + 1 end
		end
		if type(row_id) ~= "string" or row_id == "" or matches ~= 1 or selected.type ~= "group"
			or not is_for_platform(selected) or type(selected.i18n) ~= "string" or selected.i18n == ""
			or (selected.caption_count_policy ~= nil and not translated_count_policy(selected)) then return nil end
		local source = reasoned_group_snapshot(rows)
		local owner = rawget(R, "group_row")
		if not source or type(owner) ~= "function" or getmetatable(R) ~= nil then return nil end
		return function(child, getters)
			if type(child) ~= "table" or type(getters) ~= "table" then return nil end
			local state, child_source = reasoned_group_snapshot(getters), reasoned_group_snapshot(child)
			if not state or not child_source or getmetatable(R) ~= nil or rawget(R, "group_row") ~= owner
				or get_manifest_root() ~= root or get_menu_def(manifest_key) ~= rows or not reasoned_group_current(source) then return nil end
			local row = owner(manifest_key, row_id, child, getters)
			if not row or get_manifest_root() ~= root or get_menu_def(manifest_key) ~= rows
				or not reasoned_group_current(source) or not reasoned_group_current(state) or not reasoned_group_current(child_source)
				or rawget(R, "group_row") ~= owner then return nil end
			return row
		end
	end

	--- Supplies one declared parent around an already completed native subtree.
	--- @param manifest_key string Owning shared menu declaration.
	--- @param row_id string Unique declared group identity.
	--- @param submenu table Finished native child, retained by identity.
	--- @param getters table Actual native state readers.
	--- @return table|nil row
	function R.group_row(manifest_key, row_id, submenu, getters)
		if type(manifest_key) ~= "string" or manifest_key == "" or type(row_id) ~= "string" or row_id == "" then
			Logger.error(LOG, "Invalid declared parent identity — provider row refused.")
			return nil
		end
		local selected, matches = nil, 0
		for _, item in ipairs(get_menu_def(manifest_key)) do
			if type(item) == "table" and item.id == row_id then selected, matches = item, matches + 1 end
		end
		if type(row_id) ~= "string" or row_id == "" or matches ~= 1
			or selected.type ~= "group" or rawget(selected, "label_prefix") ~= nil or not is_for_platform(selected)
			or ((type(selected.i18n) ~= "string" or selected.i18n == "") and selected.caption_source ~= "native")
			or type(submenu) ~= "table" then
			Logger.error(LOG, "Missing or invalid declared parent '%s.%s' — provider row refused.", manifest_key, tostring(row_id))
			return nil
		end
		getters = getters or {}
		-- A native caption declares no key, and the catalogue raises without one.
		local label = selected.i18n ~= nil and i18n.get(selected.i18n) or nil
		local caption_key = rawget(selected, "caption_getter")
		if selected.caption_count_policy ~= nil then
			label = read_translated_count_caption(selected, getters, i18n, platform)
			if label == nil then return nil end
		elseif selected.caption_format ~= nil then
			label = read_numbered_caption(selected, getters, i18n)
			if label == nil then return nil end
		elseif selected.caption_source ~= nil then
			label = read_native_caption(selected, getters)
			if label == nil then return nil end
		elseif selected.caption_getters ~= nil then
			label = read_caption_values(selected, getters, i18n)
			if label == nil then return nil end
		elseif has_caption_layout(selected) then
			label = explicit_caption(selected, getters, label)
			if label == nil then return nil end
		elseif caption_key ~= nil then
			local _, source_slot = caption_format(label, "")
			if type(caption_key) ~= "string" or caption_key == "" or not source_slot
				or label == selected.i18n or type(getters) ~= "table" or type(getters[caption_key]) ~= "function" then
				Logger.error(LOG, "Missing or invalid declared parent caption — provider row refused.")
				return nil
			end
			local value = getters[caption_key]()
			if type(value) ~= "string" then
				Logger.error(LOG, "Invalid declared parent caption receipt — provider row refused.")
				return nil
			end
			label = caption_format(label, value)
		end
		local row = { label = label, submenu = submenu,
			disabled = R.resolve_disabled_when(manifest_key, row_id, getters) or nil }
		if row.disabled then row.disabled_reason_key = selected.disabled_reason_key end
		if type(selected.checked_when) == "table" then
			local checked, present = checked_item(selected, manifest_key, row_id, getters)
			if present then row.checked = checked end
		end
		return row
	end






	-- ==================================================
	-- ===== 1.6) Master-Gate Category Resolver =========
	-- ==================================================

	--- Returns the master-category name for a given sub-category id.
	--- Hotstring sub-categories inherit the "Hotstrings" master; everything else
	--- returns itself.
	--- @param category string Sub-category name (e.g. "Autocorrection").
	--- @return string Master category name.
	function R.resolve_master_gate(category)
		if category == nil or category == "" then
			return ""
		end
		local root = get_manifest_root()
		if type(root) ~= "table" then
			return category
		end
		local gates = root.master_gates
		if type(gates) ~= "table" then
			return category
		end
		local hotstring_subs = gates.hotstring_sub_categories
		if type(hotstring_subs) ~= "table" then
			hotstring_subs = HOTSTRING_SUBS_FALLBACK
		end
		for _, sub in ipairs(hotstring_subs) do
			if sub == category then
				return "Hotstrings"
			end
		end
		return category
	end

	--- Returns the master_categories array from the manifest, or the fallback.
	--- @return table
	function R.get_master_categories()
		local root = get_manifest_root()
		if type(root) ~= "table" then
			return MASTER_CATEGORIES_FALLBACK
		end
		local gates = root.master_gates
		if type(gates) ~= "table" or type(gates.master_categories) ~= "table" then
			return MASTER_CATEGORIES_FALLBACK
		end
		return gates.master_categories
	end

	return R
end



-- ==================================================
-- ==================================================
-- ======= 2/ Reason Rows ===========================
-- ==================================================
-- ==================================================

-- The widest reason line, in columns (a CJK character counts two), and the
-- indent that sets a reason line apart from a row of its own.
local REASON_LINE_COLUMNS = 60
local REASON_INDENT = "    "

--- The columns a UTF-8 word takes: two for a wide (CJK) character.
--- @param word string
--- @return number
local function columns(word)
	local count = 0
	for character in word:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		count = count + ((#character >= 3 and character >= "\226\186\128") and 2 or 1)
	end
	return count
end

--- Splits a reason into lines of at most REASON_LINE_COLUMNS columns, at
--- spaces, and inside a word only when the word alone is wider (CJK text
--- has no spaces).
--- @param text string
--- @return table lines
local function wrap_reason(text)
	local lines, line, width = {}, "", 0
	local function push(word, word_width)
		if line ~= "" and width + 1 + word_width > REASON_LINE_COLUMNS then
			lines[#lines + 1] = line
			line, width = "", 0
		end
		line = line == "" and word or (line .. " " .. word)
		width = width == 0 and word_width or (width + 1 + word_width)
	end
	for word in text:gmatch("%S+") do
		local word_width = columns(word)
		if word_width <= REASON_LINE_COLUMNS then
			push(word, word_width)
		else
			local piece, piece_width = "", 0
			for character in word:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
				local character_width = columns(character)
				if piece_width + character_width > REASON_LINE_COLUMNS then
					push(piece, piece_width)
					piece, piece_width = "", 0
				end
				piece, piece_width = piece .. character, piece_width + character_width
			end
			if piece ~= "" then push(piece, piece_width) end
		end
	end
	if line ~= "" then lines[#lines + 1] = line end
	return lines
end

--- The part of a greyed row's reason its label does not already show: the
--- label ends with « — head of the reason », so the rows below carry what
--- follows the head's colon; a label without the head gets the whole reason.
--- @param title string The row's label.
--- @param reason string The row's full translated reason.
--- @return string|nil rest Nil when the label already shows all of it.
local function reason_rest(title, reason)
	local trimmed = TextUtils.trim(reason)
	if trimmed == "" then return nil end
	local cut, mark_length = nil, 0
	for _, mark in ipairs({ ":", "\239\188\154" }) do
		local at = trimmed:find(mark, 1, true)
		if at and (cut == nil or at < cut) then cut, mark_length = at, #mark end
	end
	local head = TextUtils.trim(cut and trimmed:sub(1, cut - 1) or trimmed)
	local suffix = " — " .. head
	if #title < #suffix or title:sub(-#suffix) ~= suffix then return trimmed end
	if not cut then return nil end
	local rest = TextUtils.trim(trimmed:sub(cut + mark_length))
	return rest ~= "" and rest or nil
end

--- The tree a tray without item tooltips draws (Linux dbusmenu): every greyed row that carries its reason
--- (`tooltip`, set by the shared renderer) is followed by inert rows saying
--- it, so the reason is not reduced to the head the label carries,
--- « — Unavailable ». Module-level: it needs no manifest, decoder or i18n. A list with
--- nothing to add is returned as it is, so an unchanged menu stays the same
--- table for the in-place patch.
---
--- A reason is said once per menu, below the first greyed row that carries
--- it: a category switched off greys every row of its submenu with the same
--- reason, and saying it under each one doubled Shortcuts, Gestures and
--- Tap-Holds until KDE Plasma could not show their first row, the very switch
--- the reason points to (Arch field report, 2026-11-25). The later rows keep
--- their head, « — Category off », and their tooltip.
--- @param items table Array of rows.
--- @return table items
function M.with_reason_rows(items)
	if type(items) ~= "table" then return items end
	local out, changed, said = {}, false, {}
	for _, item in ipairs(items) do
		local row = item
		if type(item) == "table" and type(item.menu) == "table" then
			local menu = M.with_reason_rows(item.menu)
			if menu ~= item.menu then
				row = {}
				for key, value in pairs(item) do row[key] = value end
				row.menu, changed = menu, true
			end
		end
		out[#out + 1] = row
		if type(item) == "table" and item.disabled == true and type(item.tooltip) == "string"
			and type(item.title) == "string" and item.title ~= "-" then
			local rest = reason_rest(item.title, item.tooltip)
			if rest and not said[rest] then
				said[rest] = true
				for _, line in ipairs(wrap_reason(rest)) do
					out[#out + 1] = { title = REASON_INDENT .. line, disabled = true }
				end
				changed = true
			end
		end
	end
	return changed and out or items
end

--- The tree a tray that cannot scroll back up draws (KDE Plasma's dbusmenu
--- client on Wayland opens a menu taller than the screen from the panel up,
--- with a scroll arrow at the bottom only, so the first rows of Gestures and
--- Shortcuts, their switch among them, could not be reached: Arch field
--- report, 2026-11-25). A submenu holding more than `limit` rows and
--- separators turns each titled section (a « — Title — » header and the rows
--- below it, up to the next separator or header) into a submenu named by that
--- title, and a list still too long, such as the forty-odd Ctrl + letter
--- slots, into submenus named by their first and last rows. AppKit and Win32
--- scroll a long menu both ways, so only the Linux tray adapter calls this;
--- the menu model, the click replay and every row's action stay as built.

--- Whether a row is a separator.
--- @param row table
--- @return boolean
local function is_fold_separator(row)
	return row.separator == true or row.title == "-"
end

--- The title a section header names, or nil for any other row: an inert,
--- greyed row whose label the shared header decoration frames.
--- @param row table
--- @return string|nil
local function fold_header_title(row)
	if row.disabled ~= true or row.fn ~= nil or row.menu ~= nil or type(row.title) ~= "string" then return nil end
	local Header = require("menu.engine._generated.section_header_data")
	local prefix, suffix = Header.prefix, Header.suffix
	local title = row.title
	if #title <= #prefix + #suffix or title:sub(1, #prefix) ~= prefix or title:sub(-#suffix) ~= suffix then
		return nil
	end
	return title:sub(#prefix + 1, -#suffix - 1)
end

--- Folds the sections of an overlong list into submenus.
--- @param items table
--- @param limit integer
--- @return table
local function fold_menu_sections(items, limit)
	local out, index, folded = {}, 1, {}
	while index <= #items do
		local row = items[index]
		local title = fold_header_title(row)
		if title == nil then
			out[#out + 1] = row
			index = index + 1
		else
			local body, next_index = {}, index + 1
			while next_index <= #items and not is_fold_separator(items[next_index])
				and fold_header_title(items[next_index]) == nil do
				body[#body + 1] = items[next_index]
				next_index = next_index + 1
			end
			if #body > 0 then
				-- Two folded sections read as one list: the separator between them goes.
				if #out >= 2 and is_fold_separator(out[#out]) and folded[out[#out - 1]] then out[#out] = nil end
				local section = { title = title, menu = M.fold_tall_menus(body, limit) }
				folded[section] = true
				out[#out + 1] = section
			else
				out[#out + 1] = row
			end
			index = next_index
		end
	end
	return out
end

--- The part of a row's label that names it: the text before its value
--- (« Ctrl + A » of « Ctrl + A → Copy »), without a reason row's indent.
--- @param row table
--- @return string
local function fold_row_head(row)
	local title = tostring(row.title or "")
	return ((title:match("^(.-) → ") or title):gsub("^%s+", ""))
end

--- Whether a row is the indented reason line drawn below a greyed row: it
--- stays in the same chunk as its row.
--- @param row table
--- @return boolean
local function is_fold_reason(row)
	return row.disabled == true and row.fn == nil and type(row.title) == "string" and row.title:match("^    %S") ~= nil
end

--- Splits the longest run of rows between separators into submenus named by
--- their first and last rows (« Ctrl + A … Ctrl + M »), until the list fits.
--- The names come from the rows' own labels, already in the user's language.
--- @param items table
--- @param limit integer
--- @return table
local function fold_long_runs(items, limit)
	local out = items
	while #out > limit do
		local best_start, best_count, start = nil, 0, nil
		for index = 1, #out + 1 do
			local row = out[index]
			if row == nil or is_fold_separator(row) then
				if start and index - start > best_count then best_start, best_count = start, index - start end
				start = nil
			elseif start == nil then
				start = index
			end
		end
		if best_count < 2 then break end
		local chunks = math.ceil(best_count / limit)
		if chunks < 2 then chunks = 2 end
		local size = math.ceil(best_count / chunks)
		local rebuilt = {}
		for index = 1, best_start - 1 do rebuilt[#rebuilt + 1] = out[index] end
		local index, last = best_start, best_start + best_count - 1
		while index <= last do
			local chunk = {}
			while index <= last and (#chunk < size or is_fold_reason(out[index])) do
				chunk[#chunk + 1] = out[index]
				index = index + 1
			end
			rebuilt[#rebuilt + 1] = { title = fold_row_head(chunk[1]) .. " … " .. fold_row_head(chunk[#chunk]), menu = #chunk < #out and M.fold_tall_menus(chunk, limit) or chunk }
		end
		for rest = last + 1, #out do rebuilt[#rebuilt + 1] = out[rest] end
		if #rebuilt >= #out then break end
		out = rebuilt
	end
	return out
end

--- Bounds every submenu of a tree, at every depth.
--- @param items table Array of rows, as the renderer draws them.
--- @param limit integer Entries per submenu.
--- @return table items The same table when nothing had to change.
function M.fold_tall_menus(items, limit)
	if type(items) ~= "table" then return items end
	assert(type(limit) == "number" and limit >= 2, "a submenu bound is required")
	local out, changed = {}, false
	for index, item in ipairs(items) do
		local row = item
		if type(item) == "table" and type(item.menu) == "table" then
			local menu = M.fold_tall_menus(item.menu, limit)
			if menu ~= item.menu then
				row = {}
				for key, value in pairs(item) do row[key] = value end
				row.menu, changed = menu, true
			end
		end
		out[index] = row
	end
	if #out > limit then
		local folded = fold_menu_sections(out, limit)
		if #folded > limit then folded = fold_long_runs(folded, limit) end
		if #folded < #out then return folded end
	end
	return changed and out or items
end

return M
