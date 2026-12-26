--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_inverse.lua

--- ==============================================================================
--- MODULE: Owed Inverse Settlement Tests (Linux)
--- DESCRIPTION:
--- Refuses one step of an inverse at a time and requires the lease to stay held,
--- then a later retry to finish exactly what was left, without redoing the rest.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local ID = World.ID
local LEGACY = "[words]\ncolor = \"#111111\"\n[words.hc]\ncolor = \"#222222\"\n"

--- Breaks a metadata edit after both of its writes, then runs `inverse` hooks on
--- the publications that take them back.
local function owed(inverse, body)
	World.personal({ overrides = LEGACY }, function(w, config)
		local before = { source = World.read(w.source), overrides = World.read(w.override_path) }
		local moved = function() w.engine.script({ "unknown" }) end
		World.on_publish(w, w.source, moved, inverse.source)
		World.on_publish(w, w.override_path, false, inverse.override)
		if inverse.releases then World.refuse_release(w, inverse.releases) end
		helpers.assert_eq(config.set_personal_metadata(ID, "hc", "color", "#333333"), false)
		helpers.assert_eq(config.publication_pending(), true)
		body(w, config, before)
	end)
end

--- The retry finishes, and both files are as they were before the edit.
local function settled(w, config, before)
	local loads = w.engine.loads
	w.refuse.publish = false
	helpers.assert_eq(config.retry_personal_cleanup(), true)
	helpers.assert_eq(config.publication_pending(), false)
	helpers.assert_eq(World.read(w.source), before.source)
	helpers.assert_eq(World.read(w.override_path), before.overrides)
	helpers.assert_eq(w.engine.loads, loads)
	helpers.assert_eq(config.retry_personal_cleanup(), true)
end

helpers.describe("an owed source inverse", function()
	helpers.it("waits for a file that refuses, then writes it", function()
		owed({ source = function(w) w.refuse.publish = true end }, function(w, config, before)
			helpers.assert_true(World.read(w.source) ~= before.source)
			helpers.assert_eq(config.retry_personal_cleanup(), false)
			settled(w, config, before)
		end)
	end)

	helpers.it("is not written twice once acknowledged", function()
		owed({ source = function(w) w.engine.script({ "unknown" }) end }, settled)
	end)

	helpers.it("waits while another check of the runtime fails after it", function()
		owed({ source = function(w) w.engine.script({ [2] = "unknown" }) end }, settled)
	end)
end)

helpers.describe("an owed override inverse", function()
	helpers.it("waits for a file that refuses, then writes it", function()
		owed({ override = function(w) w.refuse.publish = true end }, function(w, config, before)
			helpers.assert_true(World.read(w.override_path) ~= before.overrides)
			helpers.assert_eq(config.retry_personal_cleanup(), false)
			settled(w, config, before)
		end)
	end)

	helpers.it("waits when the runtime moves under it", function()
		owed({ override = function(w) w.engine.script({ "unknown" }) end }, function(_, config)
			helpers.assert_eq(config.publication_pending(), true)
		end)
	end)

	helpers.it("is not acknowledged by a retry whose last check fails", function()
		for _, script in ipairs({ { "unknown" }, { [2] = "unknown" } }) do
			owed({ source = function(w) w.refuse.publish = true end }, function(w, config)
				w.refuse.publish = false
				World.on_publish(w, w.override_path, function() w.engine.script(script) end)
				helpers.assert_eq(config.retry_personal_cleanup(), false)
				helpers.assert_eq(config.publication_pending(), true)
			end)
		end
	end)

	helpers.it("leaves a finished source alone while it waits", function()
		owed({ override = function(w) w.refuse.publish = true end }, function(w, config)
			World.write(w.source, World.SOURCE .. "\n# mine\n")
			w.refuse.publish = false
			helpers.assert_eq(config.retry_personal_cleanup(), true)
			helpers.assert_true(World.read(w.source):find("# mine", 1, true) ~= nil)
		end)
	end)

	helpers.it("is not written twice when only the release is refused", function()
		owed({ releases = 1 }, settled)
	end)

	helpers.it("holds the lease while the release stays refused", function()
		owed({ releases = 2 }, function(w, config, before)
			helpers.assert_eq(config.retry_personal_cleanup(), false)
			helpers.assert_eq(config.publication_pending(), true)
			settled(w, config, before)
		end)
	end)

	helpers.it("belongs to the lease it was owed under", function()
		World.personal({ overrides = LEGACY }, function(w, config)
			local owners = World.owners(w)
			World.on_publish(w, w.source, function() w.refuse.publish = true end)
			helpers.assert_eq(config.set_personal_metadata(ID, "hc", "color", "#333333"), false)
			helpers.assert_eq(config.publication_pending(), true)
			assert(config.release(owners[1]))
			assert(config.acquire(owners[1]))
			w.refuse.publish = false
			helpers.assert_eq(config.retry_personal_cleanup(), false)
		end)
	end)
end)

return helpers
