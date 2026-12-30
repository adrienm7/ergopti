--- _shared/tests/lua/i18n/core_fixture.lua

--- ==============================================================================
--- MODULE: Locale Core Fixture
--- DESCRIPTION:
--- A fresh locale core over an in-memory catalogue set whose reads are
--- recorded.
--- ==============================================================================

local M = {}

local CORE = "core.i18n.engine.core"

--- Runs a case over a freshly required, uninitialised core.
--- @param case function Receives the module.
function M.with_core(case)
	local previous = package.loaded[CORE]
	package.loaded[CORE] = nil
	local Core = require(CORE)
	local ok, detail = xpcall(function() case(Core) end, debug.traceback)
	package.loaded[CORE] = previous
	if not ok then error(detail, 0) end
end

--- Builds injected ports over mutable in-memory catalogues.
--- A catalogue value of nil is a missing file; the decoder answers the table
--- registered under the raw text, so every file is a fresh copy.
--- @param catalogues table code -> key/value table.
--- @return table world { opts, reads, logs, catalogues, raws, decoded }
function M.world(catalogues)
	local w = { reads = {}, logs = {}, catalogues = catalogues, raws = {}, decoded = {} }
	local function logger(level)
		return function(...) w.logs[#w.logs + 1] = { level, ... } end
	end
	w.opts = {
		resolve_locale_path = function(code) return "/locales/" .. code .. ".json" end,
		read_file = function(path)
			local code = assert(path:match("^/locales/(.+)%.json$"))
			w.reads[#w.reads + 1] = code
			if w.raws[code] ~= nil then return w.raws[code] end
			if w.catalogues[code] == nil then return nil end
			return code
		end,
		json_decode = function(raw)
			w.decoded[#w.decoded + 1] = raw
			local source = w.catalogues[raw]
			if source == nil then error("undecodable " .. raw) end
			if type(source) ~= "table" then return source end
			local copy = {}
			for key, value in pairs(source) do copy[key] = value end
			return copy
		end,
		log_debug = logger("debug"),
		log_warn = logger("warn"),
		log_error = logger("error"),
	}
	return w
end

function M.started(Core, catalogues)
	local w = M.world(catalogues)
	Core.init(w.opts)
	return w
end

function M.of_level(w, level)
	local found = {}
	for _, entry in ipairs(w.logs) do
		if entry[1] == level then found[#found + 1] = entry end
	end
	return found
end

function M.standard()
	return {
		fr = { present = "présent", french_only = "seulement", empty_in_de = "vide-fr" },
		en = { present = "present", english_only = "english", french_only = "" },
		de = { present = "vorhanden", empty_in_de = "" },
	}
end

return M
