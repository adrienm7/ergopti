--- _shared/hotstrings/engine/template/entry.lua

--- ==============================================================================
--- MODULE: Hotstring Template Entry Admission
--- DESCRIPTION:
--- The loader hook of `template = true` hotstring entries. A driver's loader
--- calls `admit` for every parsed entry: an entry without the flag passes
--- untouched (its output stays literal, braces and all); an entry with the flag
--- is compiled once, at load, and either carries its compiled template on the
--- mapping (`mapping.template`) or is refused with a closed reason the loader
--- logs once and the editor shows.
---
--- FEATURES & RATIONALE:
--- 1. Fail fast: an invalid template never reaches the matcher, so no keystroke
---    is ever typed literally by mistake.
--- 2. A driver that cannot execute the operation list yet says so with
---    `executor = false`; its template entries are refused with
---    `executor_missing` instead of typing their braces.
--- 3. An action entry types nothing, so it cannot also be a template.
--- 4. An entry with several results (results.lua) compiles each of them here.
---
--- Pure: no logger, no I/O (the loader owns both), runs on Lua 5.4 and LuaJIT.
--- ==============================================================================

local Results = require("hotstrings.engine.template.results")

local M = {}

--- The refusals of this module, besides the parser's vocabulary.
M.REFUSALS = {
	executor_missing = "executor_missing",
	template_with_action = "template_with_action",
	template_not_boolean = "template_not_boolean",
}

--- Reads and indexes the registry file at a path.
--- @param path string Absolute path of template_variables.json.
--- @param read function The driver's file reader: read(path) -> text, or nil when it cannot be opened.
--- @return table engine A template engine (`hotstrings.engine.template`).
function M.load_engine(path, read)
	local Json = require("core.text.engine.json")
	local raw = assert(read(path), "template registry is unreadable: " .. tostring(path))
	return require("hotstrings.engine.template").new(assert(Json.decode(raw), "template registry is not JSON"))
end

-- The engine of the shared registry, built on first use (the registry is immutable).
local _shared_engine = nil

--- The registry file under the shared tree.
M.REGISTRY_REL_PATH = "hotstrings/data/template_variables.json"

--- The engine over the shared registry, read once and kept like the collision tiers.
--- @param shared_path function The driver's shared-path resolver (core.fs.engine.paths.shared).
--- @param read function The driver's file reader, as load_engine takes it.
--- @return table engine
function M.shared_engine(shared_path, read)
	if not _shared_engine then _shared_engine = M.load_engine(shared_path(M.REGISTRY_REL_PATH), read) end
	return _shared_engine
end

--- Decides whether a parsed entry is admitted, and compiles its template.
--- @param engine table From `load_engine`.
--- @param entry table A parsed entry (output, template, action...).
--- @param options table { os = "windows"|"macos"|"linux", executor = boolean }
--- @return table|nil admitted nil when the entry is refused; `{}` for a plain
---   entry, `{ template = compiled }` for a template entry.
--- @return table|nil refusal { reason, pos, name, result } when refused; `result` is the
---   place of the broken text in an entry with several.
function M.admit(engine, entry, options)
	assert(type(options) == "table" and type(options.os) == "string", "template admission needs the driver's os")
	if entry.template == nil or entry.template == false then
		if Results.has_several(entry) then return nil, { reason = Results.REFUSALS.alternatives_without_template } end
		return {}
	end
	if entry.template ~= true then return nil, { reason = M.REFUSALS.template_not_boolean } end
	if entry.action ~= nil then return nil, { reason = M.REFUSALS.template_with_action } end
	local compiled, refusal
	if Results.has_several(entry) then
		compiled, refusal = Results.compile(engine, entry, { os = options.os })
		if not compiled then return nil, refusal end
	else
		compiled = engine.compile(entry.output, { os = options.os })
		if not compiled.ok then return nil, { reason = compiled.reason, pos = compiled.pos, name = compiled.name } end
	end
	if options.executor ~= true then return nil, { reason = M.REFUSALS.executor_missing } end
	return { template = compiled }
end

return M
