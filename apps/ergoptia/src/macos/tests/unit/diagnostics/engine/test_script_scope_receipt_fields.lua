--- tests/unit/diagnostics/engine/test_script_scope_receipt_fields.lua

--- The external judge of the Script-scope proof rejects a receipt with a field
--- it does not know or without one it requires.
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local world_of = require("tests.support.diagnostics.script_scope_world")

local NONCE = "0123456789abcdef0123456789abcdef"
local FIELDS = { "aliases", "bundle_id", "complete", "contract", "errors", "executable",
	"native_aliases_restored", "nonce", "participant_applied", "participant_reverted", "pid",
	"runtime_restored", "runtime_views", "schema_version", "sdk_clear", "sdk_readback", "sdk_void_set",
	"source_restored", "version" }

helpers.describe("native Script-scope receipt fields", function()
	helpers.it("publishes exactly the fields its judge accepts", function()
		world_of.scope({}, function(world, probe)
			probe.run("/private/receipt", "/private/source.toml", NONCE)
			local found = {}
			for key in pairs(Json.decode(world.files["/private/receipt"])) do found[#found + 1] = key end
			table.sort(found)
			helpers.assert_eq(found, FIELDS)
		end)
	end)
end)
