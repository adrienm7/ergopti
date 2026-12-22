--- tests/unit/hotstrings/engine/expander/expansion/test_insertion_policy.lua

--- ==============================================================================
--- MODULE: Shared Insertion Policy
--- DESCRIPTION:
--- Replays the shared insertion-policy vectors against this driver.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Decodes one shared JSON file.
local function shared_json(relative)
	local file = assert(io.open(require("core.fs.engine.paths").shared(relative), "rb"))
	local decoded = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	return decoded
end

require("tests.lua.hotstrings.insertion_policy_contract")(helpers,
	shared_json("tests/corpus/hotstrings/insertion_policy_vectors.json"),
	shared_json("shortcuts/data/actions/send_keys.json"), 116)
