--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_metadata.lua

--- ==============================================================================
--- MODULE: Personal File Metadata Publication Tests (Linux)
--- DESCRIPTION:
--- Edits a personal file's delay and colour and checks the bytes that reach the
--- file and the override file, and every state in which nothing is written.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

local ID = World.ID
local LEGACY = "[words]\ncolor = \"#111111\"\npriority = 61\n[words.hc]\ncolor = \"#222222\"\n"

local function booted(body, options)
	World.personal(options or {}, body)
end

local function legacy(body)
	booted(body, { overrides = LEGACY })
end

--- Refused: nothing written and the engine never asked to reload.
local function refused(w, ...)
	local source, overrides = World.read(w.source), World.read(w.override_path)
	helpers.assert_eq(w.config.set_personal_metadata(...), false)
	helpers.assert_eq(World.read(w.source), source)
	helpers.assert_eq(World.read(w.override_path), overrides)
	helpers.assert_eq(w.engine.loads, 0)
end

helpers.describe("a metadata edit", function()
	helpers.it("reaches the file and hands back its new owner", function()
		booted(function(w, config)
			local committed, binding = config.set_personal_metadata(ID, "hc", "color", "#333333")
			helpers.assert_eq(committed, true)
			helpers.assert_eq(binding.path, w.source)
			helpers.assert_eq(binding.current(), true)
			helpers.assert_true(World.read(w.source):find("#333333", 1, true) ~= nil)
			helpers.assert_eq(config.resolve(ID, "hc").color, "#333333")
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(config.publication_pending(), false)
			config.load_all()
			helpers.assert_nil(w.inverse[1])
		end)
	end)

	helpers.it("moves the earlier name's section override into the file", function()
		legacy(function(w, config)
			helpers.assert_eq(config.set_personal_metadata(ID, "hc", "color", "#333333"), true)
			local overrides = World.read(w.override_path)
			helpers.assert_nil(overrides:find("#222222", 1, true))
			helpers.assert_nil(overrides:find("#111111", 1, true))
			helpers.assert_true(overrides:find("priority = 61", 1, true) ~= nil)
			helpers.assert_eq(config.resolve(ID, "hc").color, "#333333")
			helpers.assert_eq(config.set_override("rolls", nil, "color", "#444444"), true)
		end)
	end)

	helpers.it("removes a section leaf that has no file leaf beside it", function()
		booted(function(w, config)
			helpers.assert_eq(config.set_personal_metadata(ID, "hc", "color", "#333333"), true)
			helpers.assert_nil(World.read(w.override_path):find("#222222", 1, true))
		end, { overrides = "[words.hc]\ncolor = \"#222222\"\n" })
	end)

	helpers.it("is refused for a field the file does not have", function()
		booted(function(w) refused(w, ID, "hc", "volume", 1) end)
	end)

	helpers.it("is refused for a file the owner does not hold", function()
		booted(function(w) refused(w, World.OTHER, "hc", "color", "#333333") end)
	end)

end)

helpers.describe("a metadata edit, continued", function()
	helpers.it("is refused once the file changed on disk", function()
		booted(function(w)
			World.write(w.source, World.SOURCE .. "\n# edited\n")
			refused(w, ID, "hc", "color", "#333333")
		end)
	end)

	helpers.it("prepares no override write while that file is unreadable", function()
		booted(function(w)
			local prepared = 0
			w.on.prepare = function(_, path) if path == w.override_path then prepared = prepared + 1 end end
			refused(w, ID, "hc", "color", "#333333")
			helpers.assert_eq(prepared, 0)
		end, { overrides = "[broken\n" })
	end)

	helpers.it("is refused when the override edit cannot be prepared", function()
		legacy(function(w)
			w.on.prepare = function(_, path) w.refuse.prepare = path == w.override_path end
			refused(w, ID, "hc", "color", "#333333")
		end)
	end)

	helpers.it("waits for the scope that holds the configuration", function()
		booted(function(w, config)
			config.acquire({})
			refused(w, ID, "hc", "color", "#333333")
		end)
	end)

	helpers.it("settles an owed release before it starts", function()
		booted(function(w, config)
			World.refuse_release(w, 1)
			helpers.assert_eq(config.set_personal_metadata(ID, "hc", "color", "#333333"), false)
			helpers.assert_eq(config.set_personal_metadata(ID, "hc", "color", "#444444"), true)
		end)
	end)

	helpers.it("keeps the publication when only the release is refused", function()
		booted(function(w, config)
			World.refuse_release(w, 2)
			helpers.assert_eq(config.set_personal_metadata(ID, "hc", "color", "#333333"), false)
			helpers.assert_eq(config.publication_pending(), true)
			helpers.assert_eq(config.retry_personal_cleanup(), false)
			local loads = w.engine.loads
			helpers.assert_eq(config.retry_personal_cleanup(), true)
			helpers.assert_eq(config.publication_pending(), false)
			helpers.assert_eq(w.engine.loads, loads)
			helpers.assert_true(World.read(w.source):find("#333333", 1, true) ~= nil)
		end)
	end)
end)

return helpers
