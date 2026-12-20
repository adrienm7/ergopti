--- _shared/core/fs/engine/shared_json.lua

--- ==============================================================================
--- MODULE: Shared JSON Readers
--- DESCRIPTION:
--- Reads and decodes JSON files of the shared tree for the Lua drivers' layout
--- modules, with the cache each caller needs: a strict one that decodes a file
--- once and raises on any failure, and a revalidating one that answers nil and
--- an error and decodes again only when the file's bytes changed.
---
--- FEATURES & RATIONALE:
--- 1. One reader per behaviour on both Lua drivers: the macOS and Linux layout
---    emulation and layout registry each carried a copy.
--- 2. The driver injects how a shared path resolves and how a file is read, so
---    a test that stubs either is honoured at call time.
--- 3. Identical bytes decode to the identical, read-only value: the layout
---    registry resolves its settings for every call (twice per keyboard-layout
---    menu rebuild).
--- ==============================================================================

local Json = require("core.text.engine.json")

local M = {}

--- A reader that decodes each file once and raises on an unreadable or
--- invalid one.
--- @param owner string The caller, named in the errors.
--- @param resolve function resolve(rel) -> absolute path of a shared file.
--- @param read function read(path) -> string|nil
--- @return function read_json(rel, lossless) -> table
function M.strict(owner, resolve, read)
	local cache = {}
	return function(rel, lossless)
		if cache[rel] == nil then
			local text = read(resolve(rel))
			if type(text) ~= "string" then error(owner .. ": " .. rel .. " is unreadable") end
			local decoded = lossless and Json.decode_lossless(text) or Json.decode(text)
			if type(decoded) ~= "table" then error(owner .. ": " .. rel .. " is not valid JSON") end
			cache[rel] = decoded
		end
		return cache[rel]
	end
end

--- A reader that keeps the last decode of each file with the exact text it came
--- from, and answers nil and an error for an unreadable or invalid file.
--- @param resolve function resolve(rel) -> absolute path, or nil when the tree is unreachable.
--- @param read function read(path) -> string|nil
--- @return function read_json(rel) -> table|nil, string|nil
function M.revalidating(resolve, read)
	local known_by_path = {}
	return function(rel)
		local path = resolve(rel)
		local raw = type(path) == "string" and read(path) or nil
		if type(raw) ~= "string" then return nil, "_shared/" .. rel .. " is unreadable" end
		local known = known_by_path[path]
		if known ~= nil and known.raw == raw then return known.decoded, nil end
		-- The shared core/text/engine/json.lua answers nil to invalid JSON rather than raising.
		local ok, decoded = pcall(Json.decode, raw)
		if not ok or type(decoded) ~= "table" then return nil, "_shared/" .. rel .. " is not valid JSON" end
		known_by_path[path] = { raw = raw, decoded = decoded }
		return decoded, nil
	end
end

return M
