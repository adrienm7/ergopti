--- _shared/core/text/engine/toml_codec/inline_updates.lua

--- ==============================================================================
--- MODULE: TOML Inline Updates (shared)
--- DESCRIPTION:
--- Folds owned leaf changes into the inline tables that already hold them, so a
--- save edits `"ext:p:b" = { x = true }` in place and keeps the entries it does
--- not own. Both preference owners (macOS and Linux) route through here.
--- ==============================================================================

local KeyPath = require("core.text.engine.toml_codec.key_path")
local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
local RecordScanner = require("core.text.engine.toml_codec.record_scanner")

local M = {}

--- Splits one dotted path; hotstring names may be quoted TOML keys.
--- @param path string Rendered path.
--- @param root string Owned top-level table.
--- @return table segments
local function parts(path, root)
	if root == "hotstrings" then
		return assert(KeyPath.parse(path, true), "invalid semantic hotstring preference path")
	end
	local result = {}
	for key in path:gmatch("[^.]+") do result[#result + 1] = key end
	return result
end

--- Renders the path one update addresses, in the form its owner matches on.
--- @param section string
--- @param key string
--- @param root string
--- @return string
local function leaf_path(section, key, root)
	if root ~= "hotstrings" then return section == "" and key or section .. "." .. key end
	local segments = section == "" and {} or parts(section, root)
	segments[#segments + 1] = key
	return KeyPath.render(segments)
end

--- @param path string
--- @param root string
--- @return string parent Empty above the first segment.
local function parent_of(path, root)
	if root ~= "hotstrings" then return path:match("^(.*)%.[^.]+$") or "" end
	local segments = parts(path, root)
	table.remove(segments)
	return #segments > 0 and KeyPath.render(segments) or ""
end

--- Indexes the inline tables of settings the file holds under the owned root.
--- @param content string Exact source bytes.
--- @param root string
--- @return table inline Map of path to `{ named, value }`.
local function inline_tables(content, root)
	local scanned, detail = RecordScanner.scan_records(content, { quoted_headers = true })
	assert(scanned, detail)
	local decoded, inline = LeafRows.decode_source(content), {}
	for _, record in ipairs(scanned.records) do
		-- One quoted key, such as an extension group's, is exposed apart; only the
		-- hotstring paths are rendered so that such a name can be matched.
		local named = record.addressable and record or (root == "hotstrings" and record.quoted)
		if named then
			local path = leaf_path(named.section, named.key, root)
			if path == root or path:sub(1, #root + 1) == root .. "." then
				local value = decoded
				for _, key in ipairs(parts(path, root)) do value = type(value) == "table" and value[key] or nil end
				-- A list is not a table of settings: no owned leaf lives inside it.
				if type(value) == "table" and #value == 0 then inline[path] = { named = named, value = value } end
			end
		end
	end
	return inline
end

--- Applies one set or delete inside a copied inline table. A deletion also
--- drops the sub-tables it leaves empty.
--- @param candidate table Copy of the inline value.
--- @param keys table Segments below the inline table.
--- @param row table Owned operation.
local function apply(candidate, keys, row)
	local target, ancestry = candidate, {}
	for index = 1, #keys - 1 do
		local child = target[keys[index]]
		assert(child == nil or type(child) == "table", "inline preference ownership crosses a scalar")
		if child == nil and row.delete then return end
		if child == nil then
			child = {}
			target[keys[index]] = child
		end
		ancestry[#ancestry + 1] = { parent = target, key = keys[index] }
		target = child
	end
	if row.delete then target[keys[#keys]] = nil else target[keys[#keys]] = LeafRows.clone_value(row.value) end
	for index = #ancestry, 1, -1 do
		local node = ancestry[index]
		if next(node.parent[node.key]) ~= nil then break end
		node.parent[node.key] = nil
	end
end

--- Turns each edited copy into the one operation that replaces its table.
--- @param inline table Indexed inline tables.
--- @param candidates table Edited copies by path.
--- @return table operations `{ path, value }` or `{ path, delete }`.
local function replacements(inline, candidates)
	local operations = {}
	for path, candidate in pairs(candidates) do
		local named = inline[path].named
		local segments = assert(KeyPath.parse(named.section, true))
		segments[#segments + 1] = named.key
		operations[#operations + 1] = next(candidate) == nil and { path = segments, delete = true }
			or { path = segments, value = candidate }
	end
	return operations
end

--- Separates the updates an existing inline table holds from the others.
--- @param content string Exact source bytes.
--- @param updates table Owned `{ section, key, value|delete }` rows.
--- @param root string Owned top-level table.
--- @param owns_nothing function|nil (path, row) true for a row to drop.
--- @return table untouched Rows no inline table holds, in order.
--- @return table operations Whole-table replacements for the others.
function M.fold(content, updates, root, owns_nothing)
	local inline = inline_tables(content, root)
	-- Only actual inline groups need the writer's forwarding proof; the publisher
	-- repeats ownership, span, value and native source checks.
	local direct_parents = {}
	if next(inline) ~= nil then
		local detail
		direct_parents, detail = require("core.text.engine.toml_codec.writer").source_inline_scalar_parents(content, updates)
		assert(direct_parents, detail)
	end
	local candidates, untouched = {}, {}
	for _, row in ipairs(updates) do
		local path = leaf_path(row.section, row.key, root)
		local parent = row.section
		while parent ~= "" and not inline[parent] do parent = parent_of(parent, root) end
		if owns_nothing and owns_nothing(path, row) then
			-- Neither written nor folded: the file keeps what it holds there.
		elseif inline[parent] and not direct_parents[parent] then
			candidates[parent] = candidates[parent] or LeafRows.clone_value(inline[parent].value)
			apply(candidates[parent], parts(path:sub(#parent + 2), root), row)
		else
			untouched[#untouched + 1] = row
		end
	end
	return untouched, replacements(inline, candidates)
end

return M
