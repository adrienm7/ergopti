--- common/settings/engine/migration/respell.lua

--- ==============================================================================
--- MODULE: Config Migration Respelling (shared Lua engine)
--- DESCRIPTION:
--- Gives the migration ops the plain spelling of the tables they address. The
--- flat op model reads a ``[header]`` path and one bare key inside it, so a hand
--- edit naming the same table with dotted keys (``[hotstrings]`` then
--- ``modules.autocorrection.names = false``), an inline table or quoted
--- segments was invisible to every op: the file was stamped current with the
--- retired values still in place. Before the steps run, each such spelling
--- related to a section a pending op names becomes plain headers. The Windows
--- counterpart is windows/settings/engine/migration/migrate_respell.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Whole subtrees. A respelled root is the shortest path the hand edit opens:
---    the header plus the first dotted segment, the inline table, the quoted
---    header, or the header holding a quoted key. Every header and record below
---    it is cut and its decoded subtree is appended as headers, so no remaining
---    record can define a table that a new header declares again.
--- 2. Values keep their tokens. Leaves render from the decode receipt (numbers
---    and strings as written). An inline table opens into headers only on the
---    way to an addressed section; any other stays the inline value the ops see.
--- 3. Proven, never guessed. The respelled source must decode to exactly the
---    original document, arrays included, or the plan fails before any write.
--- ==============================================================================

local M = {}
local TomlCodec = require("core.text.engine.toml_codec")
local RecordScanner = require("core.text.engine.toml_codec.record_scanner")
local KeyPath = require("core.text.engine.toml_codec.key_path")
local TableUtil = require("core.text.engine.table_util")
local BOM = string.char(0xEF, 0xBB, 0xBF)
-- nil under LuaJIT (the Linux daemon); only Lua 5.4 distinguishes integers.
local math_type = math.type

--- The ops that address a plain table path through ``section`` and
--- ``to_section``; rebuild_map addresses the map below ``section.key``. The
--- other ops own their source shapes (chord tables, variant witnesses,
--- companions, prefixes) and keep them byte for byte.
M.RESPELLED_OPS = { rename = true, copy_if_absent = true, delete = true, delete_when = true, map_value = true,
	set_if_absent = true, set_if_absent_when = true }





-- ============================
-- ============================
-- ======= 1/ Addresses =======
-- ============================
-- ============================

--- Whether path is prefix or lies below it.
local function under(path, prefix)
	return path == prefix or path:sub(1, #prefix + 1) == prefix .. "."
end

local function extended(segments, extra)
	local out = {}
	for _, segment in ipairs(segments) do out[#out + 1] = segment end
	for _, segment in ipairs(extra) do out[#out + 1] = segment end
	return out
end

--- The sections the steps a file still needs address, from their ops.
--- @param registry table Validated registry.
--- @param driver string "ahk" | "hs" | "linux"
--- @param from_version number The file's version.
--- @return table addressed `{ tables = set, sources = set }` of section paths; a
---   source is a section an op reads.
function M.addressed(registry, driver, from_version)
	local tables, sources = {}, {}
	for _, step in ipairs(registry.steps) do
		if step.from >= from_version and step.drivers[driver] then
			for _, op in ipairs(step.ops) do
				if op.op == "rebuild_map" then
					-- The bare identifiers below the map are dotted keys: they become
					-- headers the op reads. A map already written as one inline value
					-- is no source and stays as written.
					tables[op.section .. "." .. op.key] = true
				elseif M.RESPELLED_OPS[op.op] then
					-- set_if_absent only writes its section: a value already there,
					-- inline included, is the user's and stays as written.
					if op.op ~= "set_if_absent" and op.op ~= "set_if_absent_when" then sources[op.section] = true end
					for _, condition in ipairs(op.when or {}) do
						if condition.file == nil then
							sources[condition.section], tables[condition.section] = true, true
						end
					end
					tables[op.section] = true
					tables[op.to_section or op.section] = true
				end
			end
		end
	end
	return { tables = tables, sources = sources }
end

--- Whether path lies on or below a section of set, or above one.
local function related(path, set)
	for section in pairs(set) do
		if under(path, section) or under(section, path) then return true end
	end
	return false
end

--- Whether path is a section of set or lies above one.
local function opens(path, set)
	for section in pairs(set) do
		if under(section, path) then return true end
	end
	return false
end





-- ==========================
-- ==========================
-- ======= 2/ Respell =======
-- ==========================
-- ==========================

--- Type-strict deep equality that also tells arrays from tables.
local function same(a, b, left, right)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then
		if type(a) == "number" and math_type and math_type(a) ~= math_type(b) then return false end
		return a == b or (type(a) == "number" and a ~= a and b ~= b)
	end
	if (left.arrays[a] == true) ~= (right.arrays[b] == true) then return false end
	for key, value in pairs(a) do if not same(value, b[key], left, right) then return false end end
	for key in pairs(b) do if a[key] == nil then return false end end
	return true
end

--- Rewrites every hand-edited spelling of an addressed table into headers.
--- @param source string Exact file content.
--- @param addressed table M.addressed() result.
--- @return string|nil respelled The source itself when nothing needs respelling.
--- @return string|nil detail Why the source could not be respelled.
function M.respell(source, addressed)
	local document, shapes, refusal = TomlCodec.decode_with_shapes(source)
	if type(document) ~= "table" then return nil, TomlCodec.refusal("the file is not valid TOML", refusal) end
	local scan, scan_err = RecordScanner.scan_records(source, { quoted_headers = true })
	if not scan then return nil, scan_err end

	local function lookup(segments)
		local node = document
		for _, segment in ipairs(segments) do
			if type(node) ~= "table" or shapes.arrays[node] then return nil end
			node = node[segment]
		end
		return node
	end
	local function is_map(value) return type(value) == "table" and not shapes.arrays[value] end

	-- Maps written as inline values stay values unless an addressed section
	-- lies inside them.
	local inline = {}
	local function mark(value)
		if type(value) ~= "table" then return end
		if not shapes.arrays[value] then inline[value] = true end
		for _, child in pairs(value) do mark(child) end
	end

	local roots = {}
	for _, header in ipairs(scan.headers) do
		if header.segments and not header.array then
			local path = KeyPath.render(header.segments)
			local body = scan.lines[header.index].text:match("^%s*%[(.-)%]")
			if body and body:gsub("%s", "") ~= path and related(path, addressed.tables) then
				roots[#roots + 1] = header.segments
			end
		end
	end
	for _, record in ipairs(scan.records) do
		local header = record.header
		local key = record.key_text and KeyPath.parse(record.key_text)
		if key and #key > 0 and (header == nil or (header.segments and not header.array)) then
			local base = header and header.segments or {}
			local segments = extended(base, key)
			local path = KeyPath.render(segments)
			local value = lookup(segments)
			if is_map(value) then mark(value) end
			if #key > 1 then
				if related(path, addressed.tables) then roots[#roots + 1] = extended(base, { key[1] }) end
			elseif is_map(value) and opens(path, addressed.sources) then
				roots[#roots + 1] = segments
			elseif #base > 0 and record.key_text ~= KeyPath.render(key) and related(path, addressed.tables) then
				roots[#roots + 1] = base
			end
		end
	end
	if #roots == 0 then return source end

	-- Only the outermost roots: an inner one is cut and rebuilt with its parent.
	table.sort(roots, function(a, b) return #a < #b end)
	local kept, kept_paths = {}, {}
	for _, segments in ipairs(roots) do
		local path = KeyPath.render(segments)
		local inside = false
		for _, other in ipairs(kept_paths) do
			if under(path, other) then inside = true break end
		end
		if not inside then
			if not is_map(lookup(segments)) then
				return nil, "the hand-edited table [" .. path .. "] cannot be respelled"
			end
			kept[#kept + 1] = segments
			kept_paths[#kept_paths + 1] = path
		end
	end
	local function cut(segments)
		local path = KeyPath.render(segments)
		for _, root in ipairs(kept_paths) do
			if under(path, root) then return true end
		end
		return false
	end

	local dropped = {}
	for _, header in ipairs(scan.headers) do
		if header.segments and cut(header.segments) then dropped[header.index] = true end
	end
	for _, record in ipairs(scan.records) do
		local key = record.key_text and KeyPath.parse(record.key_text)
		local base = record.header and record.header.segments or {}
		if key and cut(extended(base, key)) then
			for index = record.first, record.last do dropped[index] = true end
		end
	end

	local eol = "\n"
	for _, line in ipairs(scan.lines) do
		if line.eol ~= "" then eol = line.eol break end
	end
	local out = {}
	for index, line in ipairs(scan.lines) do
		if not dropped[index] then out[#out + 1] = line.text .. line.eol end
	end
	local candidate = table.concat(out)
	if source:sub(1, #BOM) == BOM and candidate:sub(1, #BOM) ~= BOM then candidate = BOM .. candidate end
	if candidate ~= "" and candidate:sub(-1) ~= "\n" then candidate = candidate .. eol end

	local blocks = {}
	local function emit(segments, node)
		local values, children = {}, {}
		for _, name in ipairs(TableUtil.sorted_keys(node, TableUtil.by_text)) do
			local child = node[name]
			if is_map(child) and (not inline[child] or opens(KeyPath.render(extended(segments, { name })), addressed.tables)) then
				children[#children + 1] = name
			else
				values[#values + 1] = name
			end
		end
		if #values > 0 or #children == 0 then
			blocks[#blocks + 1] = "[" .. KeyPath.render(segments) .. "]"
			for _, name in ipairs(values) do
				blocks[#blocks + 1] = KeyPath.render({ name }) .. " = "
					.. TomlCodec.encode_value_with_shapes(node[name], shapes, node, name)
			end
			blocks[#blocks + 1] = ""
		end
		for _, name in ipairs(children) do emit(extended(segments, { name }), node[name]) end
	end
	for _, segments in ipairs(kept) do emit(segments, lookup(segments)) end
	if candidate ~= "" then candidate = candidate .. eol end
	candidate = candidate .. table.concat(blocks, eol)

	local ok, after, after_shapes = pcall(TomlCodec.decode_with_shapes, candidate)
	if not ok or type(after) ~= "table" or not same(document, after, shapes, after_shapes) then
		return nil, "the respelled hand-edited tables would not read back as the same configuration"
	end
	return candidate
end

--- The source with the quotes of one quoted key taken off: TOML reads the same
--- key, while the records only address the plain spelling. The comments around
--- it and the place of the line stay.
--- @param source any Exact file content; what no scan reads is given back for its reader to refuse.
--- @param section string Its table.
--- @param name string The key, a plain word.
--- @return any
function M.plain_key(source, section, name)
	local scan = type(source) == "string" and RecordScanner.scan_records(source)
	for _, record in ipairs(scan and scan.records or {}) do
		if record.quoted and record.quoted.section == section and record.quoted.key == name then
			local out = {}
			for index, line in ipairs(scan.lines) do
				local text = line.text
				if index == record.first then
					local from, to = text:find(record.key_text, 1, true)
					text = text:sub(1, from - 1) .. name .. text:sub(to + 1)
				end
				out[#out + 1] = text .. line.eol
			end
			return table.concat(out)
		end
	end
	return source
end

return M
