--- _shared/tests/lua/metrics/released_files.lua

--- ==============================================================================
--- MODULE: Released Metrics Files
--- DESCRIPTION:
--- Reads the metrics files the released code wrote
--- (_shared/tests/corpus/keystats/released_files) and checks that an updated
--- store holds every text of them once, for the update tests of the Lua drivers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

--- @param root string The _shared folder.
--- @param name string Path below released_files.
--- @return string bytes
function M.read(root, name)
	local handle = assert(io.open(root .. "/tests/corpus/keystats/released_files/" .. name, "rb"), name)
	local bytes = handle:read("*a")
	handle:close()
	return bytes
end

--- @param root string The _shared folder.
--- @return table content { machine_id, states, texts }
function M.content(root) return Json.decode_lossless(M.read(root, "content.json")) end

--- Checks the stored rows against what the released code was given.
--- @param content table content().
--- @param count integer Texts the store must hold, from the first.
--- @param rows table { typing, hotstring, llm }, each a list of { id, field = stored value }.
--- @param decrypt function(value) -> string
--- @param where string Names the moment in a failure.
function M.check(content, count, rows, decrypt, where)
	local function same(expected, stored, field)
		helpers.assert_eq(decrypt(stored), expected, where .. ", " .. field)
	end
	for _, kind in ipairs({ "typing", "hotstring", "llm" }) do
		helpers.assert_eq(#rows[kind], count, where .. ": no " .. kind .. " row is lost or repeated")
	end
	for index = 1, count do
		local text = content.texts[index]
		same(text, rows.typing[index].text, "text " .. index)
		helpers.assert_eq(Json.decode(decrypt(rows.typing[index].events_json))[1][1], text, where .. ", keys " .. index)
		same(text, rows.hotstring[index].trigger, "trigger " .. index)
		same(text .. "!", rows.hotstring[index].replacement, "replacement " .. index)
		same(text, rows.llm[index].context, "context " .. index)
		same(text, rows.llm[index].prediction, "prediction " .. index)
		same(text, rows.llm[index].deleted_text, "deleted text " .. index)
		helpers.assert_eq(Json.decode(decrypt(rows.llm[index].predictions_json))[1], text, where .. ", predictions " .. index)
	end
end

return M
