--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_priority.lua

--- ==============================================================================
--- MODULE: Owed Priority Publication Tests (Linux)
--- DESCRIPTION:
--- Reorders a category and breaks the end of that publication: what a refused
--- release keeps, and what a failed last check takes back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local function booted(body)
	World.booted({ choices = "[hotstrings.groups]\nrolls = true\n", overrides = "[rolls]\npriority = 40\n",
		categories = { rolls = {} }, mappings = { { trigger = "a", group = "rolls", _catalogue_priority = true } } }, body)
end

local function reorder(config) return config.set_override("rolls", nil, "priority", 7) end

helpers.describe("a priority publication", function()
	helpers.it("keeps what it published while only its release is refused", function()
		booted(function(w, config)
			World.refuse_release(w, 2)
			helpers.assert_eq(reorder(config), false)
			helpers.assert_eq(config.publication_pending(), true)
			helpers.assert_eq(config.retry_personal_cleanup(), false)
			local loads = w.engine.loads
			helpers.assert_eq(config.retry_personal_cleanup(), true)
			helpers.assert_eq(config.publication_pending(), false)
			helpers.assert_eq(w.engine.loads, loads)
			helpers.assert_eq(w.engine.live[1].priority, 7)
			helpers.assert_true(World.read(w.override_path):find("priority = 7", 1, true) ~= nil)
		end)
	end)

	helpers.it("takes the written file and the image back when its last check fails", function()
		booted(function(w, config)
			local before = World.read(w.override_path)
			World.on_publish(w, w.override_path, function() w.engine.script({ "unknown" }) end)
			helpers.assert_eq(reorder(config), false)
			helpers.assert_eq(config.publication_pending(), false)
			helpers.assert_eq(World.read(w.override_path), before)
			helpers.assert_eq(w.engine.live[1].priority, 40)
			helpers.assert_eq(config.resolve("rolls").priority, 40)
		end)
	end)
end)

return helpers
