--- common/dictionary/engine/init.lua

--- ==============================================================================
--- MODULE: Dictionary Layer Data (Shared)
--- DESCRIPTION:
--- What the macOS and Linux drivers read beside the word engine
--- ({ergoptia.docs}/design/dictionary-autocorrect.md): the languages a release
--- publishes words for, and the applications where nothing is corrected. The
--- corrections and the completions are word_owner.lua's.
--- ==============================================================================

local Json = require("core.text.engine.json")

local M = {}

--- A JSON file of the dictionary data; a missing or malformed one is a broken install.
local function document(data_dir, name, read_file)
	local text = assert(read_file(data_dir .. "/" .. name), "dictionary " .. name .. " missing under " .. data_dir)
	return assert(Json.decode(text), "dictionary " .. name .. " is not JSON")
end

--- The languages whose words a release publishes.
--- @param data_dir string
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return table Sorted language codes.
function M.available_languages(data_dir, read_file)
	local out = {}
	for _, language in ipairs(document(data_dir, "word_downloads.json", read_file).languages) do
		out[#out + 1] = language.code
	end
	table.sort(out)
	return out
end


--- The size of the next-word model of each language a release publishes one for (word_downloads.json), which the
--- menu says before it is downloaded.
--- @param data_dir string
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return table code -> bytes
function M.model_sizes(data_dir, read_file)
	local Json = require("core.text.engine.json")
	local text = assert(read_file(join(data_dir, "word_downloads.json")), "word_downloads.json missing under " .. data_dir)
	local out = {}
	for _, entry in ipairs(assert(Json.decode(text)).languages) do
		if entry.next_word then out[entry.code] = entry.next_word.bytes end
	end
	return out
end



--- The matcher of the shipped exclusions (terminals, code editors) on one
--- platform: excluded_apps.json has the schema of common/data/secure_apps.json
--- and the same identities, so it reuses that matcher and its validation.
--- @param data_dir string
--- @param platform string "windows", "macos" or "linux".
--- @param read_file function read_file(path): string|nil, the driver's file reader.
--- @return function matches(identity): boolean
function M.excluded_app_matcher(data_dir, platform, read_file)
	local SecureApps = require("apps.engine.secure_apps")
	return SecureApps.matcher(document(data_dir, "excluded_apps.json", read_file), platform)
end

return M
