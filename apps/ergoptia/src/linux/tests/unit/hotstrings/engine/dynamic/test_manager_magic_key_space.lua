--- tests/unit/hotstrings/engine/dynamic/test_manager_magic_key_space.lua

--- ==============================================================================
--- MODULE: The Space After A Date Or An @-Tag (Linux)
--- DESCRIPTION:
--- What the dynamic manager types when the daemon wants a space after a magic-key
--- expansion (hotstrings.magic_key_space_enabled): after a date and after one
--- personal field, never after several, which are typed in several places.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.dynamic_manager_world")

local FILE = '[info]\nfirst_name = "Ada"\nlast_name = "Byron"\niban = "FR76 ab"\n'
	.. '[letters]\np = "first_name"\nn = "last_name"\ni = "iban"\n'

--- Types the magic key after `buffer`; answers the event.
local function trigger(manager, world, buffer, space_after)
	local event
	Seams.logs(function()
		world.publication = World.destination()
		local _
		_, event = manager.on_trigger(buffer, "*", true, world.publication, World.in_time(world), space_after)
	end)
	return event
end

--- The values of the last fields typed.
local function typed(world)
	local call = world.injected[#world.injected]
	helpers.assert_eq(call[1], "fields")
	return call[3]
end

local function always() return " " end
local function never() return nil end

helpers.describe("the space after a dynamic hotstring", function()
	helpers.it("follows a named field and is told apart from its text", function()
		World.ready({ personal = FILE }, function(manager, world)
			local event = trigger(manager, world, "@iban*", always)
			helpers.assert_eq(event.replacement, "FR76 ab")
			helpers.assert_eq(event.space, " ")
			helpers.assert_eq(typed(world), { "FR76 ab " })
		end)
	end)

	helpers.it("does not follow several fields", function()
		World.ready({ personal = FILE }, function(manager, world)
			local event = trigger(manager, world, "@np*", always)
			helpers.assert_eq(event.space, nil)
			helpers.assert_eq(typed(world), { "Byron", "Ada" })
		end)
	end)

	helpers.it("is not typed when the daemon wants none", function()
		World.ready({ personal = FILE }, function(manager, world)
			for _, space_after in ipairs({ never, false }) do
				helpers.assert_eq(trigger(manager, world, "@iban*", space_after or nil).space, nil)
				helpers.assert_eq(typed(world), { "FR76 ab" })
			end
		end)
	end)
end)
