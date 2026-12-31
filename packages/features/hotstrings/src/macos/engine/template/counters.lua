--- hotstrings/engine/template/counters.lua

--- ==============================================================================
--- MODULE: Template Counters (macOS)
--- DESCRIPTION:
--- The persistent counters of `{counter:NAME}`: one integer per name, kept in a
--- small JSON file of the configuration folder. The renderer asks for the NEXT
--- value (`next_value`) and returns it as a commit; the executor persists the
--- commits only after the whole operation list ran (`commit`), so a refused or
--- cancelled expansion never burns a number.
---
--- FEATURES & RATIONALE:
--- 1. Fail fast: a file that cannot be read or decoded makes `next_value`
---    answer nil (the renderer refuses with `counter_unavailable`) instead of
---    restarting from 1 and overwriting the user's numbers.
--- 2. Commit-after-write: the in-memory value moves only when the file write
---    succeeded, so memory and disk never disagree.
--- 3. Injected ports: the file system and the JSON codec are parameters, so the
---    module runs in the unit suite without Hammerspoon.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Identifiers = require("core.text._generated.identifiers")

local LOG = "hotstrings.template.counters"

--- The file under the configuration folder.
M.FILE_NAME = Identifiers.hotstring_template.counters_file

--- The layout version of the file; a newer file is refused, never rewritten.
local FORMAT_VERSION = 1

--- Builds a store over its ports.
--- @param ports table {
---   path = function() -> absolute path of the counters file,
---   read = function(path) -> content|nil, status ("ok"|"absent"|"error"),
---   write = function(path, content) -> boolean,
---   encode = function(value) -> string, decode = function(string) -> value|nil }
--- @return table store { load, next_value, commit }
function M.new(ports)
	local store = {}
	local values = nil
	local failure = nil

	--- Reads the file once; an absent file is an empty store.
	--- @return boolean usable
	function store.load()
		if values ~= nil then return true end
		if failure ~= nil then return false end
		local content, status = ports.read(ports.path())
		if status == "absent" then
			values = {}
			return true
		end
		local decoded = status == "ok" and ports.decode(content) or nil
		if type(decoded) ~= "table" or decoded.version ~= FORMAT_VERSION or type(decoded.counters) ~= "table" then
			failure = status == "ok" and "unreadable_content" or "unreadable_file"
			Logger.error(LOG, "The template counters file cannot be used (%s); counters are refused until it is fixed.", failure)
			return false
		end
		values = {}
		for name, value in pairs(decoded.counters) do
			if type(name) == "string" and math.type(value) == "integer" and value >= 0 then values[name] = value end
		end
		return true
	end

	--- The next value of a counter, not persisted.
	--- @param name string
	--- @return integer|nil value nil when the store cannot be read.
	function store.next_value(name)
		if not store.load() then return nil end
		return (values[name] or 0) + 1
	end

	--- Persists the commits of one successful expansion.
	--- @param commits table { { counter = name, value = integer }... }
	--- @return boolean written
	function store.commit(commits)
		if #commits == 0 then return true end
		if not store.load() then return false end
		local candidate = {}
		for name, value in pairs(values) do candidate[name] = value end
		for _, commit in ipairs(commits) do candidate[commit.counter] = commit.value end
		local written = ports.write(ports.path(), ports.encode({ version = FORMAT_VERSION, counters = candidate }))
		if not written then
			Logger.error(LOG, "The template counters file could not be written; %d counter(s) keep their value.", #commits)
			return false
		end
		values = candidate
		return true
	end

	return store
end

return M
