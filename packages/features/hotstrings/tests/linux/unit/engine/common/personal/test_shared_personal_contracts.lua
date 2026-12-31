--- tests/unit/hotstrings/engine/common/personal/test_shared_personal_contracts.lua

--- The shared personal-source vectors, replayed with the hotstring tests: the
--- editor's rewrite, the metadata value types and the adoption policy.
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local shared = require("core.fs.engine.paths").shared

for contract, corpus in pairs({
	personal_editor_preservation_contract = "personal_editor_preservation",
	personal_metadata_type_contract = "personal_metadata_types",
	personal_file_adoption_contract = "personal_file_adoption",
}) do
	local file = assert(io.open(shared("tests/corpus/hotstrings/" .. corpus .. ".json"), "rb"))
	local vectors = assert(Json.decode(assert(file:read("*a"))))
	file:close()
	require("tests.lua.hotstrings." .. contract).run(helpers, vectors)
end

require("tests.lua.hotstrings.personal_model_contract").register(helpers)
