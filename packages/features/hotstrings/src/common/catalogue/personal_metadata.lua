--- _shared/hotstrings/engine/catalogue/personal_metadata.lua

--- ==============================================================================
--- MODULE: Personal File Metadata Preparation (Shared)
--- DESCRIPTION:
--- Prepares lossless source edits within the established hotstring TOML dialect.
--- Native owners supply admission, leases, runtime journals and publication.
--- ==============================================================================
local M = {}
local Writer = require("core.text.engine.toml_codec.writer")
local Reader = require("core.text.engine.toml_codec.reader")
local Codec = require("core.text.engine.toml_codec")
local Bom = require("core.text.engine.toml_codec.bom")
local KeyPath = require("core.text.engine.toml_codec.key_path")
local Scanner = require("core.text.engine.toml_codec.record_scanner")
local TextUtils = require("core.text.engine.utils_core")

local function finite(value)
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

--- Removes the « <section> = <name> » line the editor writes under [_meta.sections].
--- @param content string Source bytes.
--- @param section string Literal section.
--- @return string rest The bytes without that line.
--- @return string|nil name The written value, as spelled.
local function take_name(content, section)
	local rest, name, inside = {}, nil, false
	for line, eol in content:gmatch("([^\r\n]*)(\r?\n?)") do
		local trimmed = TextUtils.trim(line)
		if trimmed:sub(1, 1) == "[" then inside = trimmed:match("^%[_meta%.sections%]%s*$") ~= nil
			or trimmed:match("^%[_meta%.sections%]%s*#") ~= nil end
		local key, value = line:match('^%s*"([^"]*)"%s*=%s*(.*)$')
		if not key then key, value = line:match("^%s*'([^']*)'%s*=%s*(.*)$") end
		if not key then key, value = line:match("^%s*([%w_%-]+)%s*=%s*(.*)$") end
		if inside and name == nil and key == section then name = value
		else rest[#rest + 1] = line .. eol end
	end
	return table.concat(rest), name
end

--- Gives the section's own table the name, unless it already has one.
--- @param content string Source bytes.
--- @param section string Literal section.
--- @param name string The value as spelled.
--- @return string content
--- @return boolean has_table Whether the table exists.
local function describe(content, section, name)
	local wanted = KeyPath.render({ "_meta", "sections", section })
	local lines, header, inside, described = {}, nil, false, false
	for line, eol in content:gmatch("([^\r\n]*)(\r?\n?)") do
		local trimmed = TextUtils.trim(line)
		if trimmed:sub(1, 1) == "[" then
			local parsed = KeyPath.header(trimmed:match("^(.-%])%s*#") or trimmed, true)
			inside = parsed.segments ~= nil and not parsed.array and KeyPath.render(parsed.segments) == wanted
			if inside then header = #lines + 1 end
		elseif inside and line:match("^%s*description%s*=") then
			described = true
		end
		lines[#lines + 1] = line .. eol
	end
	if not header then return content, false end
	if not described then
		local eol = lines[header]:match("\r?\n$")
		lines[header] = (eol and lines[header] or lines[header] .. "\n") .. "description = " .. name .. (eol or "\n")
	end
	return table.concat(lines), true
end

--- The source with the name of a section moved into its table, which is where a
--- setting of the section lives: TOML cannot hold « words = "Name" » and
--- [_meta.sections.words] together. Every reader finds the name there too.
--- @param content string Source bytes.
--- @param section string|nil Literal section.
--- @return string content
--- @return string|nil pending The name to add once the table has been written.
local function joined(content, section)
	if type(content) ~= "string" or type(section) ~= "string" then return content end
	-- The mark of the encoding is before the first line, not in it.
	local text = Bom.strip_prefix(content)
	local mark = content:sub(1, #content - #text)
	local rest, name = take_name(text, section)
	if name == nil then return content end
	local described, has_table = describe(rest, section, name)
	if has_table then return mark .. described end
	return mark .. rest, name
end

--- Checks the four existing controls without granting source authority.
--- @param field string Existing metadata field name.
--- @param value any Candidate value or nil to clear the owned field.
--- @return boolean valid
function M.valid(field, value)
	if field ~= "delay" and field ~= "color" and field ~= "show_tooltip" and field ~= "priority" then return false end
	if value == nil then return true end
	if field == "delay" then return finite(value) and value >= 0 end
	if field == "priority" then return finite(value) and value % 1 == 0 and value >= 0 and value <= 100 end
	if field == "show_tooltip" then return type(value) == "boolean" end
	return require("core.ui.engine.color_hex").parse(value) ~= nil
end

--- Returns an injective identity of a path whose segments compare case-folded.
--- @param segments table Path segments.
--- @return string
local function folded_identity(segments)
	local parts = {}
	for index, segment in ipairs(segments) do parts[index] = #segment .. ":" .. segment:lower() end
	return table.concat(parts, "\0")
end

--- Indexes the scanned headers and single-key records by case-folded identity,
--- each with the exact spellings found under it. A whole-snapshot save checks
--- every personal row against the source: re-parsing every header and record
--- per row held the main thread about 1 s (96 personal rows, 2026-10-30 field
--- report, hotstrings=970 ms).
--- @param scanned table Record scanner result.
--- @return table headers { [folded path] = { [rendered path] = true } }
--- @return table records { [folded path .. "\0\0" .. lowered key] = list of { owner, key } }
local function index_scan(scanned)
	local headers, records = {}, {}
	for _, header in ipairs(scanned.headers) do
		if header.segments then
			local folded = folded_identity(header.segments)
			headers[folded] = headers[folded] or {}
			headers[folded][KeyPath.render(header.segments)] = true
		end
	end
	for _, record in ipairs(scanned.records) do
		local section, key = record.section, record.key
		if record.quoted then section, key = record.quoted.section, record.quoted.key end
		local owner = section and KeyPath.parse(section, true)
		if owner and type(key) == "string" and (record.quoted or record.addressable and #record.key_segments == 1) then
			local slot = folded_identity(owner) .. "\0\0" .. key:lower()
			records[slot] = records[slot] or {}
			local spellings = records[slot]
			spellings[#spellings + 1] = { owner = KeyPath.render(owner), key = key }
		end
	end
	return headers, records
end

--- Refuses case aliases without changing the generic writer's historical dialect.
--- @param content string Exact captured source bytes.
--- @param rows table Narrow source-owned metadata operations.
--- @return boolean available
local function exact_row_owners(content, rows)
	local scanned = Scanner.scan_records(content, { quoted_headers = true })
	if not scanned then return false end
	if #rows == 0 then return true end
	local headers, records = index_scan(scanned)
	for _, row in ipairs(rows) do
		local target = assert(KeyPath.parse(row.section, true))
		local folded, rendered = folded_identity(target), KeyPath.render(target)
		for spelling in pairs(headers[folded] or {}) do
			if spelling ~= rendered then return false end
		end
		for _, spelling in ipairs(records[folded .. "\0\0" .. row.key:lower()] or {}) do
			if spelling.owner ~= rendered or spelling.key ~= row.key then return false end
		end
	end
	return true
end

--- Checks bounded native-owned rows against exact semantic source identities.
--- This preflight grants no source or preferences publication capability.
--- @param content string Exact captured source bytes.
--- @param rows table Native-owned set/delete rows.
--- @return boolean available
function M.exact_rows_available(content, rows)
	return type(content) == "string" and type(rows) == "table" and exact_row_owners(content, rows)
end

--- Classifies exact stored leaves before the projection can omit an invalid type.
--- Array and scalar ancestors cannot grant a nested metadata writer authority.
--- @param document table|nil Canonical decoded source.
--- @param shapes table|nil Source-owned array identities.
--- @param row table One exact metadata control path.
--- @param field string Existing metadata control.
--- @return boolean available
local function stored_field_available(document, shapes, row, field)
	if type(document) ~= "table" or type(shapes) ~= "table" then return false end
	local path = assert(KeyPath.parse(row.section, true)); path[#path + 1] = row.key
	local node = document
	for _, segment in ipairs(path) do
		if type(node) ~= "table" or shapes.arrays[node] == true then return false end
		node = node[segment]
		if node == nil then return true end
	end
	return M.valid(field, node)
end

--- Projects metadata control availability without changing source discovery.
--- @param content string Exact captured source bytes.
--- @param section string|nil Exact declared literal section.
--- @param legacy table|nil Recognized source-owned legacy fields.
--- @return table unavailable Boolean flags for the four existing controls.
function M.readonly_fields(content, section, legacy)
	content = joined(content, section)
	local parsed, committed = Reader.parse_text(content)
	local document, shapes = Codec.decode_with_shapes(content)
	legacy = type(legacy) == "table" and legacy or {}
	local unavailable = {}
	for _, field in ipairs({ "delay", "color", "show_tooltip", "priority" }) do
		local rows = { { section = KeyPath.render(section and { "_meta", "sections", section } or { "_meta" }), key = field } }
		if section and legacy[field] ~= nil then rows[#rows + 1] = { section = "_meta", key = field } end
		if section and field == "delay" then
			rows[#rows + 1] = { section = "_meta.section_delays", key = section }
		end
		local meta = committed == true and (section and (parsed.meta.sections or {})[section] or parsed.meta) or nil
		local value = type(meta) == "table" and meta[field] or nil
		local stored = section and (legacy.sections or {})[section] or legacy
		if type(stored) == "table" and stored[field] ~= nil then value = stored[field] end
		local source_available = true
		for _, row in ipairs(rows) do
			if not stored_field_available(document, shapes, row, field) then source_available = false; break end
		end
		unavailable[field] = committed ~= true or not source_available or not M.exact_rows_available(content, rows)
			or not M.valid(field, value) or (section and legacy[field] ~= nil and not M.valid(field, legacy[field])) or false
	end
	return unavailable
end

--- A section edit removes a masking legacy file leaf only after transferring
--- that inherited value into the file metadata; siblings keep their settings.
--- Unknown override fields and unrelated recognized leaves remain untouched.
--- @param content string Exact source bytes.
--- @param section string|nil Literal declared section, or nil for file metadata.
--- @param field string Existing metadata field.
--- @param value any Validated candidate or nil to clear.
--- @param legacy table|nil Recognized uniquely owned legacy override values.
--- @return table|nil plan { content, remove_file, remove_section }
function M.prepare(content, section, field, value, legacy)
	if type(content) ~= "string" or not M.valid(field, value)
		or (section ~= nil and (type(section) ~= "string" or section == "")) then return nil end
	local source, pending = joined(content, section)
	-- Clearing a setting of a section that has no table leaves the name alone.
	if not (pending and value == nil) then content = source end
	local parsed, committed = Reader.parse_text(content)
	if committed ~= true or type(parsed) ~= "table" then return nil end
	if section and type((parsed.sections or {})[section]) ~= "table" then return nil end
	legacy = type(legacy) == "table" and legacy or {}
	local rows, remove_file = {}, false
	if section and value ~= nil and legacy[field] ~= nil then
		if not M.valid(field, legacy[field]) then return nil end
		rows[#rows + 1] = { section = "_meta", key = field, value = legacy[field] }
		remove_file = true
	elseif not section then
		remove_file = legacy[field] ~= nil
	end
	rows[#rows + 1] = { section = KeyPath.render(section and { "_meta", "sections", section } or { "_meta" }),
		key = field, value = value, delete = value == nil and true or nil }
	-- The old delay spelling is a recognized alias. Remove only this section's
	-- leaf so a cleared or edited canonical delay cannot be masked on reload.
	if section and field == "delay" and type((parsed.meta or {}).section_delays) == "table"
		and parsed.meta.section_delays[section] ~= nil then
		rows[#rows + 1] = { section = "_meta.section_delays", key = section, delete = true, literal_key = true }
	end
	if not exact_row_owners(content, rows) then return nil, "ambiguous-metadata-owner" end
	if M.readonly_fields(content, section, legacy)[field] then return nil, "unavailable-metadata-owner" end
	local ok, detail, candidate = Writer.prepare_batch("personal-metadata.toml", rows,
		{ read_with_status = function() return content, "ok" end }, { status = "ok", content = content })
	if ok ~= true then return nil, detail end
	if pending then candidate = describe(candidate, section, pending) end
	local checked, valid = Reader.parse_text(candidate)
	if valid ~= true or type(checked) ~= "table" then return nil end
	local leaf = section and (legacy.sections or {})[section]
	return { content = candidate, remove_file = remove_file,
		remove_section = type(leaf) == "table" and leaf[field] ~= nil }
end

return M
