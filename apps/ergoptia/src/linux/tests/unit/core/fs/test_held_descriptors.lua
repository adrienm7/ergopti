--- tests/unit/core/fs/test_held_descriptors.lua

--- ==============================================================================
--- MODULE: Descriptors A Body Left Open, The Helper Itself
--- DESCRIPTION:
--- The tests that prove a file is closed rely on this helper. It must name a file
--- the body forgot, even one nobody refers to any more, and must not blame a body
--- for what an earlier test closes meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")
local Held = require("tests.support.core.fs.held_descriptors")

helpers.describe("held descriptors (held-descriptors)", function()
	helpers.it("names a file the body forgot, even once nothing refers to it", function()
		local before = Held.take()
		assert(io.open("/dev/zero", "r"))
		local left = Held.since(before)
		helpers.assert_eq(#left, 1)
		helpers.assert_true(left[1]:find("/dev/zero", 1, true) ~= nil, left[1])
	end)

	helpers.it("blames nobody for a descriptor an earlier test closes meanwhile", function()
		local earlier = assert(io.open("/dev/zero", "r"))
		local before = Held.take()
		earlier:close()
		helpers.assert_eq(Held.since(before), {})
	end)

	helpers.it("still names a leak while another descriptor closes", function()
		local earlier = assert(io.open("/dev/zero", "r"))
		local before = Held.take()
		local forgotten = assert(io.open("/dev/full", "r"))
		earlier:close()
		helpers.assert_eq(#Held.since(before), 1)
		forgotten:close()
	end)
end)
