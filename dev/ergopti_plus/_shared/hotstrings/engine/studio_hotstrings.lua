--- _shared/hotstrings/engine/studio_hotstrings.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings (Shared)
--- DESCRIPTION:
--- The user's own hotstrings as Ergopti Studio types a corpus with them
--- (LAYOUT_ANALYSIS_HOST.loadHotstrings, packages/analysis/analyzer/docs/layout-analysis.md « Typed
--- with the Ergopti+ shortcuts »): the catalogue sections enabled in their
--- configuration, the entries of their enabled personal sections, their end
--- characters and their cascade bound. The macOS and Linux hosts answer the
--- editor window's studio_hotstrings with it (layouts/engine/manager_bridge.lua).
---
--- FEATURES & RATIONALE:
--- 1. One list of sections: the page sends the ids of its generated catalogue
---    (hotstring_catalogue.js), and the host answers which of them are on, so
---    no host repeats the codegen's choice of groups.
--- 2. The driver's own readers: the driver injects its effective section gate,
---    its personal sources and the shared TOML reader it loads them with; this
---    module reads no file itself and holds no state.
--- 3. Literal entries only: a template, an action or a private entry types no
---    fixed text, so it is left out; the trigger stays as written (★ for the
---    magic key), the marker the Studio's stream types.
--- 4. JSON arrays: every list is an explicit array, so an empty one reaches the
---    page as [] and never as {}.
--- 5. Fail fast: a malformed request, an unreadable personal file or an
---    invalid end character refuses the whole answer with a code.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Priority = require("hotstrings.engine.priority")

-- The magic key's marker in the Studio's stream and in the catalogue's files.
M.MARKER = "★"
-- The refusal codes the page reads (comparer_page.js hotstrings_unreadable).
M.CODES = { request_invalid = "hotstrings_request_invalid", unreadable = "hotstrings_unreadable" }
-- The bound every host holds a request to, read once from its shared file.
local LIMITS_PATH = "hotstrings/data/studio_hotstrings.json"
-- A catalogue section id: « group.section ».
local ID_PATTERN = "^([a-z0-9_]+)%.([a-z0-9_]+)$"
-- The terminator slot of the magic key, whose character is the user's key.
local STAR_KEY = "star"




-- ===================================
-- ===================================
-- ======= 1/ Helpers ================
-- ===================================
-- ===================================

--- The most section ids one request may name (_shared/hotstrings/data/studio_hotstrings.json).
--- @param read_shared function The driver's reader: read_shared(relative) -> text or nil, absolute path.
--- @return integer max_sections
local function max_candidates(read_shared)
	local raw, path = read_shared(LIMITS_PATH)
	assert(raw, "the Studio hotstrings limits are unreadable: " .. tostring(path))
	local limits = Json.decode_shared(path, raw)
	local max = type(limits) == "table" and limits.max_sections or nil
	assert(type(max) == "number" and max >= 1 and max % 1 == 0, "the Studio hotstrings bound is not a whole number")
	return max
end

--- The candidate ids, checked.
--- @param candidates any
--- @param read_shared function As max_candidates takes it.
--- @return table|nil list
local function checked_candidates(candidates, read_shared)
	if type(candidates) ~= "table" or #candidates > max_candidates(read_shared) then return nil end
	local list = {}
	for index = 1, #candidates do
		local id = candidates[index]
		if type(id) ~= "string" or not id:match(ID_PATTERN) then return nil end
		list[index] = id
	end
	return list
end

--- Whether an entry types fixed text.
--- @param entry table A parsed TOML entry.
--- @return boolean
local function literal(entry)
	return type(entry.trigger) == "string" and entry.trigger ~= "" and type(entry.output) == "string"
		and entry.template ~= true and entry.action == nil and entry.is_private ~= true
end

--- The entries of one personal source's enabled sections.
--- @param source table { group, path }.
--- @param ports table
--- @param out table The list to fill.
local function read_personal(source, ports, out)
	local document, committed = ports.parse(source.path)
	if committed ~= true or type(document) ~= "table" then
		error({ code = M.CODES.unreadable, detail = "a personal hotstrings file could not be read" }, 0)
	end
	local meta = type(document.meta) == "table" and document.meta or {}
	local file_priority = type(meta.priority) == "number" and meta.priority or nil
	-- A section's own priority: [_meta.sections.<name>] priority, as the reader keeps it.
	local section_meta = type(meta.sections) == "table" and meta.sections or {}
	local sections = type(document.sections) == "table" and document.sections or {}
	for _, name in ipairs(document.sections_order or {}) do
		local section = sections[name]
		if name ~= "-" and type(section) == "table" and type(section.entries) == "table"
			and ports.section_enabled(source.group, name) == true then
			for _, entry in ipairs(section.entries) do
				-- `enabled = false`: turned off in the editor, no loader registers it.
				if entry.enabled ~= false and literal(entry) then
					out[#out + 1] = {
						trigger = entry.trigger,
						output = entry.output,
						is_word = entry.is_word == true,
						auto_expand = entry.auto_expand == true,
						is_case_sensitive = entry.is_case_sensitive == true,
						is_case_sensitive_strict = entry.is_case_sensitive_strict == true,
						final_result = entry.final_result == true,
						priority = Priority.resolve(entry.priority,
							type(section_meta[name]) == "table" and section_meta[name].priority or nil, file_priority,
							source.group, ports.tiers),
					}
				end
			end
		end
	end
end

--- The user's enabled end characters, the magic key's slot written as the marker.
--- @param terminators table { defs(), enabled(key), consume(key) }.
--- @return table list { {chars, consume}, ... }
local function read_terminators(terminators)
	local out = {}
	for _, def in ipairs(terminators.defs()) do
		if type(def) == "table" and type(def.key) == "string" and terminators.enabled(def.key) == true then
			local chars = def.key == STAR_KEY and { M.MARKER } or def.chars
			if type(chars) ~= "table" or #chars == 0 then
				error({ code = M.CODES.unreadable, detail = "the end character " .. def.key .. " has no character" }, 0)
			end
			local copy = {}
			for index, char in ipairs(chars) do copy[index] = char end
			out[#out + 1] = { chars = Json.array(copy), consume = terminators.consume(def.key) == true }
		end
	end
	return Json.array(out)
end




-- ===================================
-- ===================================
-- ======= 2/ Public API =============
-- ===================================
-- ===================================

--- Reads the user's hotstrings for Ergopti Studio.
--- @param candidates any The catalogue's section ids the page sent.
--- @param ports table section_enabled(group, section) -> boolean (the effective
---   gate: the group and the section on); personal_sources() -> { {group, path} };
---   parse(path) -> document, committed (the shared TOML reader); tiers (the
---   priority tiers, Priority.DEFAULT_TIERS when nil); terminators { defs(),
---   enabled(key), consume(key) }; cascade_max_arrows() -> integer;
---   read_shared(relative) -> text or nil, absolute path (a file of the shared tree).
--- @return boolean ok
--- @return table|string answer_or_code { sections, personal, terminators, cascade_max_arrows }.
--- @return string|nil detail
function M.read(candidates, ports)
	local list = checked_candidates(candidates, ports.read_shared)
	if not list then return false, M.CODES.request_invalid, "the section ids are invalid" end
	local ok, result = pcall(function()
		local sections = {}
		for _, id in ipairs(list) do
			local group, section = id:match(ID_PATTERN)
			if ports.section_enabled(group, section) == true then sections[#sections + 1] = id end
		end
		local personal = {}
		for _, source in ipairs(ports.personal_sources()) do read_personal(source, ports, personal) end
		local cascade = ports.cascade_max_arrows()
		if type(cascade) ~= "number" or cascade % 1 ~= 0 then
			error({ code = M.CODES.unreadable, detail = "the cascade bound is not a whole number" }, 0)
		end
		return { sections = Json.array(sections), personal = Json.array(personal),
			terminators = read_terminators(ports.terminators), cascade_max_arrows = cascade }
	end)
	if ok then return true, result end
	if type(result) == "table" and result.code then return false, result.code, result.detail end
	return false, M.CODES.unreadable, tostring(result)
end

return M
