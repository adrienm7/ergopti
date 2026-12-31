--- common/menu/engine/item_ref.lua

--- ==============================================================================
--- MODULE: Menu Item Reference
--- DESCRIPTION:
--- Names one tray row of menu_manifest.json from a binding or a workflow step,
--- and runs it through the row the tray built, so a shortcut, a gesture or a
--- workflow does exactly what a click on that row does.
---
--- FEATURES & RATIONALE:
--- 1. A reference is « <menu_key>/<row> », the row being the row id, or the
---    config path of a feature row (which has no id). Row ids repeat across
---    menus (scope_restore lives in eleven), so the menu key is part of the
---    name; within one menu key a row is unique per platform.
--- 2. A check, a toggle or a feature takes « :on », « :off » or « :toggle »;
---    a choice takes « =<value> », one of its declared values; a command takes
---    neither. A submenu, a list or a picker row is refused: it runs nothing.
--- 3. Syntax and manifest checks fail fast with a closed code, so a stale
---    reference is refused where it is loaded, never ignored at run time.
--- 4. A row this platform hides or greys stays a valid reference: it is
---    refused when it runs, with the reason the tray shows (a binding file
---    may be shared between computers).
--- 5. Running looks the row up in the published tree by its tag (the shared
---    renderer tags every row it builds) and calls its own action: the same
---    handler, click gate and reload hold as a click. A greyed row refuses
---    with its tooltip, the translated reason the tray shows. A row the manifest
---    marks `click_only` is refused here: a switch that lets code run.
--- 6. A row drawn once per entry (a hotstring category, a prompt profile) is
---    named with « @<entry> » after the row: the stable key of the entry, then
---    the one of the entry inside it, « / » between them (menu/engine/rows/
---    row_entries.lua). A list row names its list. Without an entry, a row
---    drawn twice is refused, since the reference cannot say which one.
--- 7. Pure Lua with no driver dependency; the grammar vectors in
---    common/tests/corpus/menu/menu_item_ref_vectors.json are replayed by
---    both Lua suites and the AutoHotkey port (menu/engine/item_ref.ahk).
--- ==============================================================================

local ClickIntent = require("menu.engine.click_intent")
local RowEntries = require("menu.engine.rows.row_entries")

local M = {}




-- ===============================================
-- ===============================================
-- ======= 1/ Grammar and Closed Codes ===========
-- ===============================================
-- ===============================================

--- Row types a reference may name; every other type runs nothing.
M.BINDABLE_TYPES = { command = true, check = true, toggle = true, choice = true, feature = true }

--- Row types that take an on, off or toggle mode.
M.SWITCH_TYPES = { check = true, toggle = true, feature = true }

--- The modes of a switch row.
M.MODES = { on = true, off = true, toggle = true }

--- Longest accepted reference, in bytes ([limits] menu_item_ref_bytes), read
--- when a reference is parsed: requiring this module must not load the
--- timing registry, since the tray renderer requires it.
--- @return integer
function M.max_ref_bytes()
	return require("core.timing.engine.timings").count("limits", "menu_item_ref_bytes")
end

--- Closed refusal codes of a reference that cannot name a runnable row. Each
--- has the locale key `menu_command.error.<code>`.
M.ERRORS = {
	"syntax", "unknown_item", "not_bindable", "mode_required", "mode_forbidden",
	"value_required", "value_forbidden", "unknown_value", "click_only",
}

--- Closed refusal codes of a valid reference that cannot run here and now.
--- Each has the locale key `menu_command.refused.<code>`; a greyed row names
--- its own reason instead.
M.REFUSALS = { "hidden", "not_shown", "per_entry", "entry_gone", "greyed" }




-- =====================================
-- =====================================
-- ======= 2/ Parsing ==================
-- =====================================
-- =====================================

--- Splits a reference into its parts, syntax only.
--- @param text any The reference.
--- @return table|nil ref { menu_key, row, entry|nil, mode|nil, value|nil }
--- @return string|nil code "syntax" when refused.
function M.parse(text)
	if type(text) ~= "string" or #text == 0 or #text > M.max_ref_bytes() or text:find("%c") then
		return nil, "syntax"
	end
	local menu_key, rest = text:match("^([a-z][a-z0-9_]*)/(.+)$")
	if menu_key == nil then return nil, "syntax" end
	local row, mode, value
	local eq = rest:find("=", 1, true)
	if eq ~= nil then
		row, value = rest:sub(1, eq - 1), rest:sub(eq + 1)
		if value == "" then return nil, "syntax" end
	else
		row, mode = rest:match("^([^:]+):([a-z]+)$")
		if row == nil then
			row = rest
		elseif not M.MODES[mode] then
			return nil, "syntax"
		end
	end
	local name, entry = row:match("^([^@]+)@([%w_.%%/-]+)$")
	name = name or row
	if not name:match("^[A-Za-z0-9_][A-Za-z0-9_.]*$") then return nil, "syntax" end
	return { menu_key = menu_key, row = name, entry = entry, mode = mode, value = value }
end

--- The tag of the row a parsed reference names: its menu key and row, plus
--- the value for one choice of a choice row.
--- @param ref table Parsed reference.
--- @return string key
function M.row_key(ref)
	local key = ref.menu_key .. "/" .. ref.row
	if ref.value ~= nil then key = key .. "=" .. ref.value end
	return key
end

--- A row tag that also names the entry it was drawn for.
--- @param tag string « menu_key/row », with « =value » for one choice.
--- @param entry string|nil The entry path.
--- @return string key
local function entry_key(tag, entry)
	if entry == nil then return tag end
	local row, value = tag:match("^([^=]*)(.*)$")
	return row .. "@" .. entry .. value
end

--- The entry path of a row: the entries of the rows above it, then its own.
--- @param parent string|nil
--- @param row table
--- @return string|nil
local function entry_path(parent, row)
	local own = RowEntries.of(row)
	if own == nil then return parent end
	return parent == nil and own or parent .. RowEntries.SEPARATOR .. own
end




-- =======================================
-- =======================================
-- ======= 3/ Manifest Resolution ========
-- =======================================
-- =======================================

--- Whether a manifest row is drawn on a platform.
--- @param item table Manifest row.
--- @param platform string "ahk", "hs" or "linux".
--- @return boolean
function M.for_platform(item, platform)
	if type(item.platforms) ~= "table" then return true end
	for _, name in ipairs(item.platforms) do
		if name == platform then return true end
	end
	return false
end

--- The row name of a manifest row: its id, or the config path of a feature.
--- @param item table Manifest row.
--- @return string|nil
function M.row_name(item)
	if type(item) ~= "table" then return nil end
	if item.type == "feature" then return type(item.path) == "string" and item.path or nil end
	return type(item.id) == "string" and item.id or nil
end

--- Checks a reference against the manifest.
--- @param root table Decoded menu_manifest.json.
--- @param platform string "ahk", "hs" or "linux".
--- @param text any The reference.
--- @return table|nil resolved { ref, key, item, type, mode, value, available, reason_key|nil }
--- @return string|nil code A closed M.ERRORS code when refused.
function M.resolve(root, platform, text)
	local ref, code = M.parse(text)
	if ref == nil then return nil, code end
	local rows = type(root) == "table" and root[ref.menu_key] or nil
	if type(rows) == "table" and type(rows.rows) == "table" then rows = rows.rows end
	local matches, visible = {}, nil
	for _, item in ipairs(type(rows) == "table" and rows or {}) do
		if type(item) == "table" and M.row_name(item) == ref.row then
			matches[#matches + 1] = item
			if M.for_platform(item, platform) then visible = item end
		end
	end
	if #matches == 0 then return nil, "unknown_item" end
	local item = visible or matches[1]
	for _, other in ipairs(matches) do
		-- Twins of one row (reload for macOS, reload for the others) share a
		-- name and a type; a name that is a command here and a check there
		-- (suspend) reads with the type drawn on this platform.
		if visible == nil and other.unavailable == "grey" then item = other end
	end
	local kind = item.type
	if item.click_only == true then return nil, "click_only" end
	-- A list has no row of its own: one of its entries is a switch or a command,
	-- which only the tray knows, so its mode is checked when it runs.
	local listed = kind == "list" and ref.entry ~= nil
	if not M.BINDABLE_TYPES[kind] and not listed then return nil, "not_bindable" end
	if listed then
		if ref.value ~= nil then return nil, "value_forbidden" end
	elseif M.SWITCH_TYPES[kind] then
		if ref.value ~= nil then return nil, "value_forbidden" end
		if ref.mode == nil then return nil, "mode_required" end
	elseif kind == "choice" then
		if ref.mode ~= nil then return nil, "mode_forbidden" end
		if ref.value == nil then return nil, "value_required" end
		local known = false
		for _, choice in ipairs(type(item.choices) == "table" and item.choices or {}) do
			if tostring(choice.value) == ref.value then known = true end
		end
		if not known then return nil, "unknown_value" end
	else
		if ref.mode ~= nil then return nil, "mode_forbidden" end
		if ref.value ~= nil then return nil, "value_forbidden" end
	end
	local resolved = {
		ref = ref, key = M.row_key(ref), item = item, type = kind,
		mode = ref.mode, value = ref.value, available = visible ~= nil,
	}
	if visible == nil then
		resolved.reason_key = item.unavailable == "grey" and type(item.reason_key) == "string"
			and item.reason_key or "menu_command.refused.hidden"
	end
	return resolved
end

--- Every reference the manifest offers on a platform, in menu order, with the
--- menu path above each row, for the action pickers.
--- @param root table Decoded menu_manifest.json.
--- @return table entries { menu_key, row, type, i18n, choices|nil, platforms|nil, unavailable|nil, reason_key|nil }
function M.bindable_rows(root)
	local out = {}
	local keys = {}
	for key, rows in pairs(type(root) == "table" and root or {}) do
		if type(rows) == "table" and rows[1] ~= nil then keys[#keys + 1] = key end
	end
	table.sort(keys)
	for _, key in ipairs(keys) do
		for _, item in ipairs(root[key]) do
			if type(item) == "table" and M.BINDABLE_TYPES[item.type] and item.click_only ~= true
				and M.row_name(item) ~= nil then
				out[#out + 1] = { menu_key = key, row = M.row_name(item), item = item }
			end
		end
	end
	return out
end




-- =======================================
-- =======================================
-- ======= 4/ Running a Built Row ========
-- =======================================
-- =======================================

--- Finds every row of a built tree tagged with a key.
--- @param items table Built tree, each row { title, fn, menu, checked, disabled, tooltip }.
--- @param tag_of function row -> tag string|nil (the renderer's row_ref).
--- @param key string Row tag looked for.
--- @param entry string|nil The entry it must be drawn for, nil for any.
--- @return table rows
function M.find_rows(items, tag_of, key, entry)
	local found, seen = {}, {}
	local function walk(rows, path)
		if type(rows) ~= "table" or seen[rows] then return end
		seen[rows] = true
		for _, row in ipairs(rows) do
			if type(row) == "table" then
				local at = entry_path(path, row)
				if tag_of(row) == key and (entry == nil or at == entry) then found[#found + 1] = row end
				walk(row.menu, at)
			end
		end
	end
	walk(items, nil)
	return found
end

--- Runs a resolved reference on a built tree.
--- @param items table|nil Published tree.
--- @param tag_of function row -> tag string|nil.
--- @param resolved table What M.resolve returned.
--- @return table outcome { status = "ran"|"already"|"refused", reason_key|nil, reason_text|nil, result|nil }
function M.run(items, tag_of, resolved)
	if not resolved.available then
		return { status = "refused", reason_key = resolved.reason_key }
	end
	local entry = resolved.ref.entry
	local rows = M.find_rows(items, tag_of, resolved.key, entry)
	if #rows == 0 and resolved.value ~= nil then
		-- A greyed choice row keeps its label and drops its values: its own tag
		-- carries the reason.
		rows = M.find_rows(items, tag_of, resolved.ref.menu_key .. "/" .. resolved.ref.row, entry)
		if #rows == 1 and rows[1].disabled ~= true then rows = {} end
	end
	if #rows == 0 then
		return { status = "refused", reason_key = entry and "menu_command.refused.entry_gone" or "menu_command.refused.not_shown" }
	end
	if #rows > 1 then return { status = "refused", reason_key = "menu_command.refused.per_entry" } end
	local row = rows[1]
	if row.disabled == true or type(row.fn) ~= "function" then
		if type(row.tooltip) == "string" and row.tooltip ~= "" then
			return { status = "refused", reason_text = row.tooltip }
		end
		return { status = "refused", reason_key = "menu_command.refused.greyed" }
	end
	local mode = resolved.mode
	if resolved.type == "list" and (mode ~= nil) ~= RowEntries.is_switch(row) then
		return { status = "refused", reason_key = mode and "menu_command.error.mode_forbidden" or "menu_command.error.mode_required" }
	end
	if mode == "on" or mode == "off" then
		if (row.checked == true) == (mode == "on") then return { status = "already" } end
	elseif resolved.type == "choice" and row.checked == true then
		return { status = "already" }
	end
	return { status = "ran", result = row.fn() }
end

--- Every row of a published tree a reference can name, as a tree mirroring
--- the menu: its order, its labels and its submenus. A row drawn more than
--- once is named with its entry; one whose entry has no stable key is left out,
--- as a reference cannot say which it means.
--- @param items table|nil Published tree.
--- @param tag_of function row -> tag string|nil.
--- @param resolve function text -> resolved|nil, code (the renderer's resolve_menu_ref).
--- @return table nodes Each { label, children } for a submenu, or { label, value,
---   type, disabled, hint } for a row (`hint`: a greyed row's reason): `value` is the reference without a mode, and a
---   check, toggle or feature row (`type`) takes « :on », « :off » or « :toggle ».
function M.picker_tree(items, tag_of, resolve)
	local counts, seen = {}, {}
	local function count(rows, path)
		if type(rows) ~= "table" or seen[rows] then return end
		seen[rows] = true
		for _, row in ipairs(rows) do
			if type(row) == "table" then
				local tag, at = tag_of(row), entry_path(path, row)
				if tag then counts[tag] = (counts[tag] or 0) + 1 end
				if tag and at then counts[entry_key(tag, at)] = (counts[entry_key(tag, at)] or 0) + 1 end
				count(row.menu, at)
			end
		end
	end
	count(items, nil)
	-- The one name of a row that no other row has, nil without one: with its
	-- entry when it was drawn for one, even if it is the only one today.
	local function name_of(row, path)
		local tag = tag_of(row)
		if tag == nil then return nil end
		local name = entry_key(tag, path)
		return counts[name] == 1 and #name <= M.max_ref_bytes() and name or nil
	end
	local function kind_of(tag)
		if tag:find("=", 1, true) then return "choice" end
		local resolved, code = resolve(tag)
		if resolved then return resolved.type end
		if code == "mode_required" then return "switch" end
		return nil
	end
	local active = {}
	local function build(rows, path)
		local nodes = {}
		if type(rows) ~= "table" or active[rows] then return nodes end
		active[rows] = true
		for _, row in ipairs(rows) do
			if type(row) == "table" and row.title ~= "-" then
				local label = ClickIntent.title_text(row.title)
				local at = entry_path(path, row)
				local tag = name_of(row, at)
				local kind = tag and kind_of(tag) or nil
				if kind == "list" then
					kind = type(row.menu) ~= "table" and (RowEntries.is_switch(row) and "check" or "command") or nil
				end
				if kind == nil and type(row.menu) == "table" then
					local children = build(row.menu, at)
					if #children > 0 then nodes[#nodes + 1] = { label = label, children = children } end
				elseif kind ~= nil then
					local resolved = kind == "switch" and resolve(tag .. ":toggle") or nil
					nodes[#nodes + 1] = { label = label, value = tag, disabled = row.disabled == true,
						type = resolved and resolved.type or kind,
						hint = row.disabled == true and type(row.tooltip) == "string" and row.tooltip or nil }
				end
			end
		end
		active[rows] = nil
		return nodes
	end
	return build(items, nil)
end

--- The rows of a picker tree as one list, each labelled with its menu path.
--- @param nodes table What M.picker_tree returned.
--- @return table rows { value, label, type, disabled }, in tray order.
function M.flatten(nodes)
	local out = {}
	local function walk(list, prefix)
		for _, node in ipairs(list) do
			local label = prefix == "" and node.label or prefix .. " › " .. node.label
			if node.children then walk(node.children, label)
			else out[#out + 1] = { value = node.value, label = label, type = node.type, disabled = node.disabled } end
		end
	end
	walk(nodes, "")
	return out
end

--- Fills « {1} », « {2} » … in a translated template.
--- @param template string
--- @param values table
--- @return string
local function fill(template, values)
	return (template:gsub("{(%d+)}", function(index) return tostring(values[tonumber(index)] or "") end))
end

--- Runs a reference end to end, for a binding or a workflow step: resolves it,
--- runs its built row, and tells the user why it did not run.
--- @param text any The reference.
--- @param ports table {
---   resolve = function(text) -> resolved|nil, code (the renderer's resolve_menu_ref),
---   tag_of = function(row) -> tag|nil (the renderer's row_ref),
---   tree = function() -> items|nil: the published tray tree,
---   translate = function(key) -> string: the active locale,
---   notify = function(text): a warning notice,
---   logger = table with start, success, warn and error, log = string namespace }
--- @return boolean ran True when the row ran or already showed the asked state.
function M.execute(text, ports)
	local logger, log = ports.logger, ports.log
	logger.start(log, "Menu command '%s'.", tostring(text))
	local resolved, code = ports.resolve(text)
	if resolved == nil then
		if code == "manifest" then error("menu_item_ref: the menu manifest cannot be read", 2) end
		logger.error(log, "Menu command '%s' refused: %s.", tostring(text), tostring(code))
		ports.notify(fill(ports.translate("menu_command.error." .. code), { tostring(text) }))
		return false
	end
	local outcome = M.run(ports.tree(), ports.tag_of, resolved)
	if outcome.status == "refused" then
		local reason = outcome.reason_text or ports.translate(outcome.reason_key)
		local label = type(resolved.item.i18n) == "string" and ports.translate(resolved.item.i18n) or tostring(text)
		logger.warn(log, "Menu command '%s' refused (%s).", tostring(text),
			tostring(outcome.reason_key or "greyed row"))
		ports.notify(fill(ports.translate("menu_command.notice.refused"), { label, reason }))
		return false
	end
	logger.success(log, "Menu command '%s': %s.", tostring(text),
		outcome.status == "already" and "the row already shows the asked state" or "ran")
	return true
end

return M
