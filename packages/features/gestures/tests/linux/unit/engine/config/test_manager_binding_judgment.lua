--- tests/unit/gestures/engine/config/test_manager_binding_judgment.lua

--- ==============================================================================
--- MODULE: Gesture Binding Judgment
--- DESCRIPTION:
--- A key-combination binding is judged against the catalogue its own owner
--- published, and a binding no published catalogue can judge keeps its row.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")

local Publication = require("settings.engine.publication.binding_publication")
local Identity = require("settings.engine.publication.binding_identity")

local PAIR_OWNER = "tap_hold.engine.manager"
local MANAGER = "gestures.engine.manager"
local URL = "https://example.org"

--- A registered native pair owner publishing one ordered pair.
local function pair_owner()
	local owner = {}
	owner.published_binding_catalogue = function()
		return { prefix = "combination__", slots = { a_then_b = true } }
	end
	local previous = package.loaded[PAIR_OWNER]
	package.loaded[PAIR_OWNER] = nil
	Publication.register("combination", PAIR_OWNER, owner, owner.published_binding_catalogue)
	package.loaded[PAIR_OWNER] = previous
	return owner
end

helpers.describe("gestures: judging a key-combination binding", function()
	for binding, fits in pairs({ combination__a_then_b = true, combination__b_then_a = false }) do
		helpers.it("answers " .. tostring(fits) .. " for " .. binding, function()
			Fixture.with_manager({ stubs = { [PAIR_OWNER] = pair_owner() } }, function(manager)
				helpers.assert_eq({ manager.action_parameter_binding_fits(binding) },
					{ fits, Identity.RETIRED_COMBINATION })
			end)
		end)
	end
end)

helpers.describe("gestures: a binding no catalogue can judge", function()
	helpers.it("keeps its row whatever it is called, but never a nameless one", function()
		Fixture.with_manager({}, function(manager)
			local published = package.loaded[MANAGER]
			package.loaded[MANAGER] = nil
			local ok, failure = xpcall(function()
				helpers.assert_nil(manager.action_parameter_update("", "open_url", URL))
				for _, binding in ipairs({ "left_pedal", "mutated" }) do
					local row = manager.action_parameter_update(binding, "open_url", URL)
					helpers.assert_eq(row and row.key, binding .. "__open_url")
				end
			end, debug.traceback)
			package.loaded[MANAGER] = published
			if not ok then error(failure, 0) end
		end)
	end)
end)
