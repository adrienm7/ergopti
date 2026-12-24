--- _shared/core/text/engine/toml_codec/reader.lua

--- ==============================================================================
--- MODULE: TOML Reader (shared)
--- DESCRIPTION:
--- Parses the hotstrings TOML format produced by the generation scripts.
--- Canonical source shared by all Lua-based drivers (Hammerspoon, future Linux
--- driver). Previously lived at hammerspoon/infra/toml_reader.lua; moved here so
--- both drivers share one implementation without duplication.
---
--- FEATURES & RATIONALE:
--- 1. Lightweight and robust: designed to be extremely lightweight and robust
---    against malformed syntax — parses only the subset of TOML used by the
---    hotstrings format, avoiding a full-spec parser dependency.
--- 2. Structured output: returns a table with `meta`, `sections_order`, and
---    `sections` fields so callers can iterate sections in declared order.
--- 3. Metadata-aware: handles `[_meta]`, `[_meta.sections]`, and
---    `[_meta.sections.<name>]` blocks for per-section descriptions, delays,
---    colors, and show_tooltip flags.
--- ==============================================================================

local M = {}
-- Logger is resolved SOFTLY so this shared module genuinely loads on every Lua
-- runtime (the Linux daemon, LuaJIT test runners, build scripts) — not only the
-- macOS driver. The macOS driver logger (ring buffer + file, read by the
-- healthcheck diagnostic) is preferred when present so on-macOS routing is
-- unchanged; otherwise the platform-neutral print shim takes over. A hard
-- require("core.logger.engine.logger") here was the impurity that forced the Linux driver to
-- fork its own TOML parser (audit SS-2).
local _ok_log, Logger = pcall(require, "core.logger.engine.logger")
if not _ok_log or type(Logger) ~= "table" then
	Logger = require("core.logger.engine.shim")
end
local LOG    = "toml_reader"
local Bom    = require("core.text.engine.toml_codec.bom")
local BasicString = require("core.text.engine.toml_codec.basic_string")
local Codec = require("core.text.engine.toml_codec.codec")
local KeyPath = require("core.text.engine.toml_codec.key_path")
local RecordScanner = require("core.text.engine.toml_codec.record_scanner")
local SourceOpen = require("core.text.engine.toml_codec.source_open")
local TextUtils = require("core.text.engine.utils_core")

-- Optional disk-cache provider, injected by the host driver via
-- M.set_cache_provider(). Stays nil in pure/test contexts so parsing is
-- unaffected. When present it must expose load(path)->table|nil,
-- capture_source(path)->opaque, and store(path, parsed, opaque). The optional
-- read_snapshot(path, opaque)->string supplies exact closed bytes to parse.
-- Kept as an
-- injected hook so this shared module owns no host-specific cache filesystem
-- policy. The slow character-level parse below is bypassed entirely when an
-- unchanged snapshot already exists on disk.
local _cache_provider = nil
local PARSE_ERROR = {}





-- ========================================
-- ========================================
-- ======= 1/ String Parser Helpers =======
-- ========================================
-- ========================================

--- Parses a TOML double-quoted string starting at an index.
--- @param s string The input string.
--- @param i number The starting index.
--- @return string|nil, number Returns parsed string and next index.
local function parse_dq_string(s, i)
	if type(s) ~= "string" or type(i) ~= "number" then return nil, i end
	if s:sub(i, i) ~= "\"" then return nil, i end

	-- Most strings hold no escape: the first quote or backslash is their end.
	local close = s:find('[\\"]', i + 1)
	if close == nil then return nil, i end
	if s:sub(close, close) == "\"" then
		local decoded = BasicString.unescape_body(s:sub(i + 1, close - 1))
		if decoded == nil then return nil, i end
		return decoded, close + 1
	end

	local raw = {}
	local j = i + 1
	local n = #s

	while j <= n do
		-- Everything up to the next quote or backslash is copied in one slice.
		local stop = s:find('[\\"]', j)
		if stop == nil then return nil, i end
		if stop > j then raw[#raw + 1] = s:sub(j, stop - 1) end
		j = stop
		local c = s:sub(j, j)
		if c == "\\" then
			if j == n then return nil, i end
			raw[#raw + 1] = s:sub(j, j + 1)
			j = j + 2
		else
			local decoded = BasicString.unescape_body(table.concat(raw))
			if decoded == nil then return nil, i end
			return decoded, j + 1
		end
	end

	return nil, i
end

--- Parses a quoted value starting at an index: a one-line string, or a
--- triple-quoted text, whose first two quotes read alone would be an empty string.
--- @param s string The input string.
--- @param i number The starting index.
--- @return string|nil, number Returns parsed string and next index.
local function parse_string_value(s, i)
	if s:sub(i, i + 2) ~= '"""' then return parse_dq_string(s, i) end
	local j = s:find('[\\"]', i + 3)
	while j do
		if s:sub(j, j + 2) == '"""' then
			local finish = RecordScanner.closing_quote_end(s, j)
			-- The codec owns the text's grammar: its first newline, continuations, escapes.
			local document = Codec.decode("text = " .. s:sub(i, finish - 1))
			if document == nil then return nil, i end
			return document.text, finish
		end
		j = s:find('[\\"]', j + (s:sub(j, j) == "\\" and 2 or 1))
	end
	return nil, i
end

--- Skips whitespace at a position and returns the new position.
--- @param s string The input string.
--- @param i number The starting index.
--- @return number The index after skipping whitespace.
local function skip_ws(s, i)
	if type(s) ~= "string" or type(i) ~= "number" then return i end
	if i > #s then return i end
	return s:find("%S", i) or (#s + 1)
end

--- Parses a TOML inline array of double-quoted strings.
--- @param s string The input string.
--- @return table A list of strings.
local function parse_string_array(s)
	local result = {}
	if type(s) ~= "string" then return result end

	local i = skip_ws(s, 1)
	if s:sub(i, i) ~= "[" then return result end

	i = skip_ws(s, i + 1)
	while i <= #s do
		if s:sub(i, i) == "]" then break end

		if s:sub(i, i) == "," then
			i = skip_ws(s, i + 1)
		elseif s:sub(i, i) == "\"" then
			local val, ni = parse_string_value(s, i)
			if val then
				result[#result + 1] = val
				i = skip_ws(s, ni)
			else
				return PARSE_ERROR
			end
		else
			break
		end
	end

	return result
end

--- Parses an inline array of double-quoted strings inside an entry's table.
--- An entry's `conflicts = ["de", "en"]` is the one array member; the bare-value
--- branch would cut it at its first comma and misread every later member.
--- @param s string The entry line.
--- @param i number Index of the opening bracket.
--- @return table|nil list The strings, nil for a malformed array.
--- @return number next The index after the closing bracket.
local function parse_entry_string_array(s, i)
	local list = {}
	i = skip_ws(s, i + 1)
	while i <= #s do
		local c = s:sub(i, i)
		if c == "]" then return list, i + 1 end
		if c ~= "\"" then return nil, i end
		local val, ni = parse_string_value(s, i)
		if val == nil then return nil, i end
		list[#list + 1] = val
		i = skip_ws(s, ni)
		if s:sub(i, i) == "," then i = skip_ws(s, i + 1) end
	end
	return nil, i
end





-- ===============================
-- ===============================
-- ======= 2/ Line Parsers =======
-- ===============================
-- ===============================

local QUOTE, OPENING_BRACKET = string.byte("\"[", 1, 2)

--- Parses a hotstring entry line.
--- In a hotstring section (`hotstring`, a section the document's
--- `[_meta] sections_order` lists) the two short forms Windows' toml_loader.ahk
--- loads are entries too (maintainer decision HSE-002, 2026-11-12): a bare key
--- (`par = { output = … }`, which the 1.0.9 editor wrote) and the simple form
--- (`"bbq" = "text"`, a word hotstring with an end character, case-conform and
--- final, as Windows' CreateCaseSensitiveHotstrings registers it). Elsewhere a
--- line keeps its plain key-value meaning (constants.toml, the tap-hold
--- defaults, the tooltip configuration).
--- @param line string The line to parse.
--- @param hotstring boolean|nil Whether the line belongs to a hotstring section.
--- @return table|nil Returns a structured table, PARSE_ERROR, or nil.
local function parse_entry(line, hotstring)
	if type(line) ~= "string" then return nil end

	local i = skip_ws(line, 1)
	local trigger, j
	if line:sub(i, i) == "\"" then
		trigger, j = parse_dq_string(line, i)
		if trigger == nil then return PARSE_ERROR end
	elseif hotstring then
		local bare = line:match("^[A-Za-z0-9_%-]+", i)
		if not bare then return nil end
		trigger, j = bare, i + #bare
	else
		return nil
	end

	i = j
	i = skip_ws(line, i)
	if line:sub(i, i) ~= "=" then return PARSE_ERROR end

	i = skip_ws(line, i + 1)
	if hotstring and line:sub(i, i) == "\"" then
		local output, k = parse_string_value(line, i)
		if output == nil then return PARSE_ERROR end
		local rest = skip_ws(line, k)
		if rest <= #line and line:sub(rest, rest) ~= "#" then return PARSE_ERROR end
		return {
			trigger = trigger, output = output,
			is_word = true, auto_expand = false, is_case_sensitive = false,
			is_case_sensitive_strict = false, final_result = true, priority = nil,
		}
	end
	if line:sub(i, i) ~= "{" then return nil end
	i = i + 1

	local result = {}
	local seen = {}
	while i <= #line do
		-- One member per turn: an optional comma, a key, an equals sign. Anything
		-- else ends the table, its closing brace first.
		local key, value_at = line:match("^%s*,?%s*([%w_]+)%s*=%s*()", i)
		if key == nil then
			local bare = line:match("^%s*,?%s*([%w_]+)", i)
			if bare and seen[bare] then return PARSE_ERROR end
			break
		end
		if seen[key] then return PARSE_ERROR end
		seen[key] = true
		i = value_at

		local first = line:byte(i)
		if first == QUOTE then
			local val, ni = parse_string_value(line, i)
			if val == nil then return PARSE_ERROR end
			result[key] = val
			i = ni
		elseif first == OPENING_BRACKET then
			local list, ni = parse_entry_string_array(line, i)
			if list == nil then return PARSE_ERROR end
			result[key] = list
			i = ni
		elseif line:find("^true", i) then
			result[key] = true
			i = i + 4
		elseif line:find("^false", i) then
			result[key] = false
			i = i + 5
		else
			-- Numeric (or otherwise bare) value: capture the raw token up to the
			-- next separator and coerce it. Without this an inline-table number
			-- such as `priority = 75` would be skipped and silently lost.
			local vs = i
			i = line:find("[,}]", i) or (#line + 1)
			local raw = TextUtils.trim(line:sub(vs, i - 1))
			result[key] = tonumber(raw) or result[key]
		end
	end

	-- An entry that runs an action may type nothing (hotstrings/engine/matcher/action_entry.lua)
	if not result.output and result.action == nil then return nil end

	return {
		trigger           = trigger,
		output            = result.output or "",
		-- The action entry's fields, checked by action_entry.fields where loaded:
		-- carried as written, since this record is a fixed field set.
		action            = result.action,
		workflow          = result.workflow,
		erase_trigger     = result.erase_trigger,
		is_word           = result.is_word           or false,
		auto_expand       = result.auto_expand       or false,
		is_case_sensitive = result.is_case_sensitive or false,
		-- Optional in the schema, so it must be carried explicitly: the returned
		-- table is a fixed field set, not a pass-through of `result`, and every key
		-- absent from this list is silently dropped. It was, which made the flag
		-- unreachable from TOML on both Lua drivers — the engines read it, the
		-- loaders forwarded it, and the value they forwarded was always false.
		-- 1 302 shared entries declare it.
		is_case_sensitive_strict = result.is_case_sensitive_strict or false,
		final_result      = result.final_result      or false,
		-- Opt-in output template (packages/features/hotstrings/docs/hotstring-templates.md): absent means false.
		template          = result.template == true,
		-- A personal entry the user turned off (`enabled = false`): the file keeps
		-- it, the editor shows it, the loaders register nothing. Absent means on.
		enabled           = result.enabled ~= false,
		-- The other results of a template and how one is taken: as written, admission checks them.
		alternatives      = result.alternatives,
		pick              = result.pick,
		-- Individual collision-priority override (top of the cascade). nil when
		-- the entry has no `priority` key, so the loader falls back to the
		-- section/file/source default via resolve_priority.
		priority          = type(result.priority) == "number" and result.priority or nil,
		-- Languages in which a word fires this entry (tools/build/tag-hotstring-conflicts.cjs),
		-- carried as written; the loaders check the codes (hotstrings/engine/catalogue/language_conflicts.lua).
		conflicts         = type(result.conflicts) == "table" and result.conflicts or nil,
	}
end

--- Parses a TOML inline table.
--- Expected format: { key = "val", key2 = 1.0, key3 = true, … }
--- @param s string The input string.
--- @param i number The starting index (must point at '{').
--- @return table|nil, number Returns parsed table and next index, or nil on failure.
local function parse_inline_table(s, i)
	if type(s) ~= "string" or s:sub(i, i) ~= "{" then return nil, i end
	local result = {}
	local seen = {}
	i = skip_ws(s, i + 1)
	while i <= #s do
		if s:sub(i, i) == "}" then
			return result, i + 1
		end
		if s:sub(i, i) == "," then
			i = skip_ws(s, i + 1)
		end

		-- Parse the key (unquoted identifier)
		local ks = i
		while i <= #s and s:sub(i, i):match("[%w_%-]") do i = i + 1 end
		local key = s:sub(ks, i - 1)
		if key == "" then return nil, ks end
		if seen[key] then return PARSE_ERROR, ks end
		seen[key] = true

		i = skip_ws(s, i)
		if s:sub(i, i) ~= "=" then return nil, ks end
		i = skip_ws(s, i + 1)

		-- Parse the value (quoted string, number, or boolean)
		local val, ni
		local c = s:sub(i, i)
		if c == "\"" then
			val, ni = parse_string_value(s, i)
			if val == nil then return PARSE_ERROR, i end
		elseif s:sub(i, i + 3) == "true" then
			val, ni = true, i + 4
		elseif s:sub(i, i + 4) == "false" then
			val, ni = false, i + 5
		else
			-- Numeric value
			local k = i
			while k <= #s do
				local cc = s:sub(k, k)
				if cc:match("[%s,}]") or cc == "#" then break end
				k = k + 1
			end
			local raw = s:sub(i, k - 1)
			val = tonumber(raw)
			ni = k
		end

		if val == nil and s:sub(i, i) ~= "}" then return nil, ks end
		result[key] = val
		i = skip_ws(s, ni)
	end
	return nil, i
end

--- Parses a plain key equals value line where the value is a quoted string or inline table.
--- @param line string The line to parse.
--- @return string|nil, string|table|nil Returns key and value.
local function parse_kv_string(line)
	if type(line) ~= "string" then return nil, nil end

	local i = skip_ws(line, 1)
	local key, j
	local quoted_key = line:sub(i, i) == "\""

	if quoted_key then
		key, j = parse_dq_string(line, i)
		if key == nil then return nil, PARSE_ERROR end
	else
		j = i
		while j <= #line and line:sub(j, j):match("[%w_%-]") do j = j + 1 end
		key = line:sub(i, j - 1)
	end

	if not key or key == "" then return nil, nil end

	i = skip_ws(line, j)
	if line:sub(i, i) ~= "=" then
		if quoted_key then return nil, PARSE_ERROR end
		return nil, nil
	end

	i = skip_ws(line, i + 1)
	if line:sub(i, i) == "{" then
		local tbl = select(1, parse_inline_table(line, i))
		return key, tbl
	end
	if line:sub(i, i) ~= "\"" then return nil, nil end

	local val = select(1, parse_string_value(line, i))
	if val == nil then return key, PARSE_ERROR end
	return key, val
end

--- Parses a key=value line where the value can be a quoted string, a number,
--- or a boolean. Used for the `_meta` scalar fields (`defaut`, `color`).
--- @param line string The line to parse.
--- @return string|nil, any Returns key and typed value.
local function parse_kv_value(line)
	if type(line) ~= "string" then return nil, nil end

	local i = skip_ws(line, 1)
	local key, j
	local quoted_key = line:sub(i, i) == "\""

	if quoted_key then
		key, j = parse_dq_string(line, i)
		if key == nil then return nil, PARSE_ERROR end
	else
		j = i
		while j <= #line and line:sub(j, j):match("[%w_%-]") do j = j + 1 end
		key = line:sub(i, j - 1)
	end

	if not key or key == "" then return nil, nil end

	i = skip_ws(line, j)
	if line:sub(i, i) ~= "=" then
		if quoted_key then return nil, PARSE_ERROR end
		return nil, nil
	end
	i = skip_ws(line, i + 1)

	local c = line:sub(i, i)
	if c == "{" then
		local tbl = select(1, parse_inline_table(line, i))
		return key, tbl
	elseif c == "\"" then
		local val = select(1, parse_string_value(line, i))
		if val == nil then return key, PARSE_ERROR end
		return key, val
	elseif line:sub(i, i + 3) == "true" then
		return key, true
	elseif line:sub(i, i + 4) == "false" then
		return key, false
	else
		-- Numeric value: stop at whitespace, comment, or end of line
		local k = i
		while k <= #line do
			local cc = line:sub(k, k)
			if cc:match("%s") or cc == "#" then break end
			k = k + 1
		end
		local raw = line:sub(i, k - 1)
		local num = tonumber(raw)
		if num then return key, num end
		return key, nil
	end
end





-- =============================
-- =============================
-- ======= 3/ Public API =======
-- =============================
-- =============================



-- =============================
-- ===== 3.1) Parse Method =====
-- =============================

--- Trims a physical line in linear time (the pattern form backtracks on every
--- line of a 466 KB hotstring pack).
local trim_line = TextUtils.trim

local function empty_document()
	return {
		meta = { description = "", sections = {}, sections_order = {}, section_delays = {} },
		sections_order = {},
		source_entries = {},
		sections = {}
	}
end

--- Parses either source through the same semantic state machine.
--- @param lines function Factory returning a line iterator.
--- @return table document Parsed document or an empty rejected document.
--- @return boolean committed Whether every source line was accepted.
local function parse_lines(lines)
	local result = {
		meta           = { description = "", sections = {}, sections_order = {}, section_delays = {} },
		sections_order = {},
		source_entries = {},
		sections       = {},
	}

	-- Raw file order (order [[sec]] headers appear) — used as fallback
	local file_order = {}

	-- Lazily creates a meta-section entry so per-section metadata (description,
	-- defaut, color) can be filled in any order regardless of how the TOML
	-- declares them ([_meta.sections] flat form vs [_meta.sections.<name>] table)
	local function ensure_meta_section(name)
		local entry = result.meta.sections[name]
		if type(entry) ~= "table" then
			entry = { description = "" }
			result.meta.sections[name] = entry
		end
		return entry
	end

	-- Parser state
	local mode             = "top"   -- "top" | "meta" | "meta_sections" | "meta_section" | "section"
	local current_sec      = nil
	-- The sections [_meta] sections_order lists: only their lines may use the
	-- short entry forms (parse_entry).
	local hotstring_sections = {}
	local current_meta_sec = nil
	local first_line       = true
	local semantic_ok      = true
	local section_definitions = {}
	local value_depth, value_quote = 0, nil
	local value_lines = {}   -- The lines of the open value, without their comments

	local function claim_section_definition(section, key)
		local seen = section_definitions[section]
		if not seen then
			seen = {}
			section_definitions[section] = seen
		end
		if seen[key] then return false end
		seen[key] = true
		return true
	end

	local read_ok = pcall(function()
		for raw_line in lines() do
			if first_line then
				raw_line = Bom.strip_prefix(raw_line)
				first_line = false
			end
			local line = trim_line(raw_line)

			-- A table-looking physical line inside an assignment is value data.
			-- Share the writer's lexical state instead of interpreting it as a header.
			-- The lines of one value are read together once it closes: its first line
			-- alone would give a list without its names.
			local fragment, comment = raw_line, nil
			if value_depth > 0 or value_quote ~= nil then
				value_depth, value_quote, comment = RecordScanner.advance(raw_line, value_depth, value_quote)
			elseif not line or line == "" or line:sub(1, 1) == "#" then
				-- Skip blank lines and TOML comments outside an open value.
				goto continue
			elseif line:sub(1, 1) ~= "[" then
				local _, value = RecordScanner.split_assignment(line)
				if value then
					value_depth, value_quote, comment = RecordScanner.advance(value, 0, nil)
					fragment, comment = line, comment and #line - #value + comment
				end
			end
			if #value_lines > 0 or value_depth > 0 or value_quote ~= nil then
				value_lines[#value_lines + 1] = comment and fragment:sub(1, comment - 1) or fragment
				if value_depth > 0 or value_quote ~= nil then goto continue end
				line = trim_line(table.concat(value_lines, "\n"))
				value_lines = {}
			end

			-- Only a line that opens with a bracket can be a header: an entry, of which
			-- a catalogue holds thousands, goes straight to its value.
			if line:sub(1, 1) == "[" then
				-- Header comments are source-owned and are not part of a section name.
				-- The scanner keeps a # inside a quoted semantic segment intact.
				local _, _, comment_offset = RecordScanner.advance(line, 0, nil)
				if comment_offset then
					line = TextUtils.trim(line:sub(1, comment_offset - 1))
				elseif line:sub(1, 2) == "[[" and not KeyPath.header(line, true).segments then
					-- Historical raw names can contain an unmatched quote, so the
					-- value scanner cannot see their trailing comment. Recover only
					-- rejected, unambiguous lines; never rename a complete identity
					-- or reopen a bare # that the original scanner already rejected.
					local boundary, cursor = nil, 3
					while true do
						local closing = line:find("%]%][ \t]*#", cursor)
						if not closing then break end
						if boundary then boundary = nil; break end
						boundary, cursor = closing, closing + 1
					end
					if boundary then
						local recovered = line:sub(1, boundary + 1)
						if KeyPath.header(recovered, true).segments then line = recovered end
					end
				end
				-- Detect section headers
				if line == "[_meta.sections]" then
					mode = "meta_sections"
					goto continue
				end

				-- Per-section meta block: [_meta.sections.<name>]
				local metadata_header = KeyPath.header(line, true)
				-- A partial header must not replace a healthy source with an empty parse.
				if not metadata_header.segments then semantic_ok = false; return end
				local metadata_parts = metadata_header and not metadata_header.array and metadata_header.segments
				local meta_sec_name = metadata_parts and #metadata_parts == 3
					and metadata_parts[1] == "_meta" and metadata_parts[2] == "sections" and metadata_parts[3]
				if meta_sec_name then
					mode             = "meta_section"
					current_meta_sec = meta_sec_name
					ensure_meta_section(current_meta_sec)
					goto continue
				end

				-- Per-section delay overrides: [_meta.section_delays] with
				-- `<section> = <seconds>` lines. Kept separate from [_meta.sections]
				-- (which holds inline lang-map descriptions) to avoid a TOML key clash.
				if line == "[_meta.section_delays]" then
					mode = "meta_section_delays"
					goto continue
				end

				if line == "[_meta]" then
					mode = "meta"
					goto continue
				end

				-- Hotstring table array: [[name]]
				local sec_name = line:match("^%[%[(.-)%]%]$")
				if sec_name then
					mode        = "section"
					current_sec = sec_name
					if not result.sections[current_sec] then
						table.insert(file_order, current_sec)
						local existing_meta = result.meta.sections[current_sec]
						local desc = (type(existing_meta) == "table") and existing_meta.description or ""
						result.sections[current_sec] = {
							description = desc,
							entries     = {},
						}
					end
					goto continue
				end

				-- Simple table header: [name]
				local simple_sec_name = line:match("^%[([%w_%-]+)%]$")
				if simple_sec_name then
					mode        = "section"
					current_sec = simple_sec_name
					if not result.sections[current_sec] then
						table.insert(file_order, current_sec)
						result.sections[current_sec] = {
							description = "",
							entries     = {},
						}
					end
					goto continue
				end

				-- Any other [table] header resets mode (safety)
				mode = "top"
				goto continue
			end

			-- Content lines processing
			if mode == "meta" then
				local arr_val = line:match("^sections_order%s*=%s*(%[.*)$")
				if arr_val then
					local order = parse_string_array(arr_val)
					if order == PARSE_ERROR then semantic_ok = false; return end
					result.meta.sections_order = order
					for _, name in ipairs(order) do hotstring_sections[name] = true end
				else
					local key, val = parse_kv_value(line)
					if val == PARSE_ERROR then semantic_ok = false; return end
					if key == "description" and (type(val) == "string" or type(val) == "table") then
						result.meta.description = val
					elseif key == "delay" and type(val) == "number" then
						result.meta.delay = val
					elseif key == "color" and type(val) == "string" then
						result.meta.color = val
					elseif key == "show_tooltip" and type(val) == "boolean" then
						result.meta.show_tooltip = val
					elseif key == "priority" and type(val) == "number" then
						result.meta.priority = val
					elseif key == "glyph" or key == "glyph_name_key" then
						-- Kept whatever its type: category_glyph.lua refuses a value
						-- that is not one symbol, and the driver logs the refusal.
						result.meta[key] = val
					end
				end

			elseif mode == "meta_sections" then
				local key, val = parse_kv_string(line)
				if val == PARSE_ERROR then semantic_ok = false; return end
				if key and val then
					local entry = ensure_meta_section(key)
					entry.description = val
					-- Back-fill description for already-created sections
					if result.sections[key] then
						result.sections[key].description = val
					end
				end

			elseif mode == "meta_section" and current_meta_sec then
				local key, val = parse_kv_value(line)
				if val == PARSE_ERROR then semantic_ok = false; return end
				if key then
					local entry = ensure_meta_section(current_meta_sec)
					if key == "description" and (type(val) == "string" or type(val) == "table") then
						entry.description = val
						if result.sections[current_meta_sec] then
							result.sections[current_meta_sec].description = val
						end
					elseif key == "delay" and type(val) == "number" then
						entry.delay = val
					elseif key == "color" and type(val) == "string" then
						entry.color = val
					elseif key == "show_tooltip" and type(val) == "boolean" then
						entry.show_tooltip = val
					elseif key == "priority" and type(val) == "number" then
						entry.priority = val
					end
				end

			elseif mode == "meta_section_delays" then
				local key, val = parse_kv_value(line)
				if val == PARSE_ERROR then semantic_ok = false; return end
				if key and type(val) == "number" then
					result.meta.section_delays[key] = val
				end

			elseif mode == "section" and current_sec then
				local entry = parse_entry(line, hotstring_sections[current_sec] == true)
				if entry == PARSE_ERROR then
					semantic_ok = false
					return
				elseif entry then
					if not claim_section_definition(current_sec, entry.trigger) then
						semantic_ok = false
						return
					end
					table.insert(result.sections[current_sec].entries, entry)
					table.insert(result.source_entries, {
						section = current_sec, index = #result.sections[current_sec].entries,
					})
				else
					-- Try parsing as a plain key-value pair (e.g. constants.toml)
					local key, val = parse_kv_value(line)
					if val == PARSE_ERROR then semantic_ok = false; return end
					if key then
						if not claim_section_definition(current_sec, key) then
							semantic_ok = false
							return
						end
						result.sections[current_sec][key] = val
					end
				end
			end

			::continue::
		end
	end)

	if not read_ok or not semantic_ok or value_depth > 0 or value_quote ~= nil then
		return empty_document(), false
	end

	-- Rebuild sections_order from TOML metadata order when available;
	-- otherwise fall back to the order sections appeared in the file.
	-- Sections not mentioned in meta.sections_order are appended at the end
	local meta_order = result.meta.sections_order
	if type(meta_order) == "table" and #meta_order > 0 then
		local seen = {}
		for _, item in ipairs(meta_order) do
			if type(item) == "string" then
				if item == "-" then
					table.insert(result.sections_order, "-")
				elseif result.sections[item] then
					table.insert(result.sections_order, item)
					seen[item] = true
				elseif result.meta.sections[item] then
					-- Section listed in order with a description but no [[]] block —
					-- create an empty placeholder so keymap.lua can detect it
					local meta_entry = result.meta.sections[item]
					local desc = (type(meta_entry) == "table") and meta_entry.description or meta_entry
					result.sections[item] = {
						description    = desc or "",
						entries        = {},
						is_placeholder = true,
					}
					table.insert(result.sections_order, item)
					seen[item] = true
				end
			end
		end
		-- Append sections present in the file but absent from the meta order
		for _, name in ipairs(file_order) do
			if not seen[name] then
				table.insert(result.sections_order, name)
			end
		end
	else
		-- Fallback: use file order (no separators)
		result.sections_order = file_order
	end

	return result, true
end

--- Parses an already validated text snapshot without file or disk-cache access.
--- @param content string Complete TOML source.
--- @return table document Parsed metadata and sections, empty on rejection.
--- @return boolean committed Whether the complete text was accepted.
function M.parse_text(content)
	if type(content) ~= "string" then return empty_document(), false end
	return parse_lines(function() return (content .. "\n"):gmatch("([^\n]*)\n") end)
end

--- Parses a given TOML file and returns a structured table.
--- @param path string The absolute path to the TOML file.
--- @return table The structured metadata and sections.
--- @return boolean committed True only after the complete file was read and closed.
function M.parse(path)
	if type(path) ~= "string" then return empty_document(), false end
	local cache_provider = _cache_provider

	-- A cache miss or provider failure falls through to the canonical parser
	if cache_provider and type(cache_provider.load) == "function" then
		local ok_load, cached = pcall(cache_provider.load, path)
		if ok_load and type(cached) == "table" and type(cached.source_entries) == "table" then
			return cached, true
		end
	end

	-- Capture before reading; the provider revalidates identity before publication
	local source_identity = nil
	if cache_provider and type(cache_provider.capture_source) == "function" then
		local ok_capture, captured = pcall(cache_provider.capture_source, path)
		if ok_capture then source_identity = captured end
	end

	local result, committed
	local read_snapshot = cache_provider and cache_provider.read_snapshot
	if source_identity ~= nil and read_snapshot ~= nil then
		local read_ok, source = false, nil
		if type(read_snapshot) == "function" then read_ok, source = pcall(read_snapshot, path, source_identity) end
		if read_ok and type(source) == "string" then
			-- Parse the exact closed snapshot owned by this token, not a second
			-- file stream that can change A-B-A before store revalidates A.
			result, committed = M.parse_text(source)
		else
			-- A legacy file parse may still succeed, but this refused receipt
			-- cannot authorize publication of different, unattested bytes.
			source_identity = nil
		end
	end
	if result == nil then
		Logger.debug(LOG, "Parsing TOML file…")
		-- Never stdio on the path itself: opening a FIFO waits for a writer.
		local ok, f = pcall(SourceOpen.open, path)
		if not ok or not f then
			Logger.warn(LOG, "TOML file open failed (failure content withheld).")
			return empty_document(), false
		end
		result, committed = parse_lines(function() return f:lines() end)
		local close_ok, closed = pcall(f.close, f)
		if not close_ok or closed ~= true then committed = false end
	end
	if not committed then
		Logger.error(LOG, "TOML file read did not commit (failure content withheld).")
		return empty_document(), false
	end

	-- Refresh the on-disk snapshot so the next boot takes the fast path. Wrapped
	-- so a read-only cache dir can never break a successful parse.
	if source_identity ~= nil
		and cache_provider
		and type(cache_provider.store) == "function" then
		pcall(cache_provider.store, path, result, source_identity)
	end

	Logger.info(LOG, "TOML file parsed successfully.")
	return result, true
end

--- Returns entry identities in the category's registration order.
--- Common autocorrection preserves physical order across section boundaries;
--- other categories retain their historical declared section order.
--- @param data table Parsed hotstring document.
--- @param category string Native category identity.
--- @param section_entries table|nil Native normalized entries by section.
--- @return table records Section and one-based entry index pairs.
function M.registration_order(data, category, section_entries)
	if category == "autocorrection" and data.registration_order ~= "sections" then
		assert(type(data.source_entries) == "table", "hotstring source order is unavailable")
		return data.source_entries
	end
	local records = {}
	for _, section in ipairs(data.sections_order or {}) do
		local entries = section_entries and section_entries[section]
			or (data.sections[section] and data.sections[section].entries)
		-- A caller's registrations have holes where an entry was skipped (refused,
		-- turned off, « never correct this word »): ipairs stopped at the first
		-- hole, so one skipped entry dropped every later entry of its section.
		local last = 0
		for index in pairs(entries or {}) do
			if type(index) == "number" and index > last then last = index end
		end
		for index = 1, last do
			records[#records + 1] = { section = section, index = index }
		end
	end
	return records
end

--- Injects an optional disk-cache provider so repeat parses of an unchanged
--- TOML file skip the slow character-level parse and load a precompiled
--- snapshot instead. Pass nil to disable. The provider keeps this shared module
--- filesystem-free (port-adapter purity); the host driver supplies the actual
--- read/write implementation.
--- @param provider table|nil ``{ load, capture_source, store, read_snapshot? }`` cache provider.
function M.set_cache_provider(provider)
	_cache_provider = provider
end




-- ============================
-- ===== 3.2) Load Method =====
-- ============================

--- Loads all hotstring entries from a path and registers them into the keymap.
--- @param path          string The absolute path to the TOML file.
--- @param keymap_module table  The target keymap engine reference.
--- @return number Total number of entries loaded.
function M.load(path, keymap_module)
	if type(path) ~= "string" or type(keymap_module) ~= "table" then return 0 end
	if type(keymap_module.add) ~= "function" then return 0 end

	Logger.debug(LOG, "Loading entries from TOML file into keymap…")
	local data  = M.parse(path)
	local count = 0

	for _, sec_name in ipairs(data.sections_order) do
		local section = data.sections[sec_name]
		if section and type(section.entries) == "table" then
			for _, entry in ipairs(section.entries) do
				pcall(keymap_module.add, entry.trigger, entry.output, {
					is_word           = entry.is_word,
					auto_expand       = entry.auto_expand,
					is_case_sensitive = entry.is_case_sensitive,
				})
				count = count + 1
			end
		end
	end

	Logger.info(LOG, string.format("Successfully loaded %d entries.", count))
	return count
end

return M
