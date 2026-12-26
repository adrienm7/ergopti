--- tests/unit/settings/preferences/test_delimiter_broken_record_add.lua

--- ==============================================================================
--- MODULE: Adding A Delimiter Beside A Broken Record Of The Same Key
--- DESCRIPTION:
--- A stored record the reader rejects (here an empty label) hides nothing: the
--- menu must still be able to add that delimiter again, keeping the broken
--- record for the user to fix or delete.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.delimiter_world")
local Codec = require("core.text.engine.toml_codec")

helpers.describe("word-delimiter settings: re-adding a delimiter whose record is broken", function()
	helpers.it("publishes the new record after the broken one", function()
		local broken = '[hotstrings]\nterminators = [{ key = "custom_¤", char = "¤", label = "", consume = true }]\n'
		World.run(broken, function(world)
			helpers.assert_true(world.settings.load())
			assert(world.catalogue.add_custom_terminator("custom_¤", "¤", "¤", true))
			helpers.assert_true(world.settings.persist(), world.said())
			helpers.assert_eq(#Codec.decode(world.read()).hotstrings.terminators, 2)
		end)
	end)
end)
