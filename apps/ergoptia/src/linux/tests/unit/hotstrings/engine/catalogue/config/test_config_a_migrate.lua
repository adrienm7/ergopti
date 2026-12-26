--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_migrate.lua

--- ==============================================================================
--- MODULE: Legacy Delay Migration Tests (Linux)
--- DESCRIPTION:
--- Moves the delays of earlier builds into the stored form and checks the exact
--- override bytes left behind: no record, comment or neighbouring table of the
--- user's file is lost, and a refused write keeps every old spelling on disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local function booted(source, body, prepare)
	World.run(function(w)
		if source then World.write(w.override_path, source) end
		if prepare then prepare(w) end
		World.boot(w)
		body(w, w.config)
	end)
end

local function migrated(source, expected, prepare)
	booted(source, function(w, config)
		config.migrate_legacy_delays()
		helpers.assert_eq(World.read(w.override_path), expected)
		helpers.assert_eq(World.logged(w, "info", "Delay overrides migrated to offsets"), 1)
		helpers.assert_eq(World.logged(w, "error", "delay"), 0)
	end, prepare)
end

local ROLLS = "[rolls]\ncolor = \"#111111\"\n"
local LEGACY = "[_global]\ndelay = 2\n"

helpers.describe("migrating the default delay record of earlier builds", function()
	helpers.it("moves it to config.toml and removes the emptied table and its blank lines", function()
		booted(LEGACY .. "\n\n" .. ROLLS, function(w, config)
			config.migrate_legacy_delays()
			helpers.assert_eq(World.read(w.override_path), ROLLS)
			helpers.assert_contains(World.read(w.config_path), "expansion_delay = 2")
			helpers.assert_eq(config.get_base_delay(), 2)
		end)
	end)

	helpers.it("removes it at the end of a file without touching the lines before", function()
		migrated(ROLLS .. "\n" .. LEGACY, ROLLS .. "\n")
	end)

	helpers.it("removes a header followed by blank lines only", function()
		migrated(ROLLS .. LEGACY .. "\n\n", ROLLS)
	end)

	helpers.it("removes a header followed by a single blank line", function()
		migrated(LEGACY .. "\n" .. ROLLS, ROLLS)
	end)

	helpers.it("keeps a header followed by a comment at the end of the file", function()
		migrated(ROLLS .. LEGACY .. "# mine\n", ROLLS .. "[_global]\n# mine\n")
	end)

	helpers.it("publishes once when it has no header it can remove", function()
		booted("[\"_global\"]\ndelay = 2\n" .. ROLLS, function(w, config)
			local publications = 0
			w.on.publish = function() publications = publications + 1 end
			config.migrate_legacy_delays()
			helpers.assert_eq(publications, 1)
		end)
	end)

	helpers.it("moves nothing to config.toml when only section delays are old", function()
		booted("[rolls]\ndelay = 3\n", function(w, config)
			World.write(w.config_path, "[hotstrings\n= =\n")
			config.migrate_legacy_delays()
			helpers.assert_eq(World.logged(w, "error", "could not move"), 0)
		end)
	end)

	helpers.it("keeps the last line of a file that has no final newline", function()
		migrated(LEGACY .. "[rolls]\ncolor = \"#111111\"", ROLLS)
	end)

	helpers.it("keeps a table whose header still introduces a comment", function()
		migrated(LEGACY .. "# mine\n" .. ROLLS, "[_global]\n# mine\n" .. ROLLS)
	end)

	helpers.it("keeps a comment that names the table above its header", function()
		migrated("# was [_global]\n" .. LEGACY .. ROLLS, "# was [_global]\n" .. ROLLS)
	end)

	helpers.it("keeps the user's table whose name only starts like it", function()
		migrated("[_global_mine]\n" .. ROLLS .. LEGACY, "[_global_mine]\n" .. ROLLS)
	end)

	helpers.it("leaves a header written in a spelling it does not rewrite", function()
		migrated("[\"_global\"]\ndelay = 2\n" .. ROLLS, "[\"_global\"]\n" .. ROLLS)
	end)
end)

helpers.describe("what a migration leaves usable", function()
	helpers.it("accepts later edits over the rewritten file", function()
		booted(LEGACY .. ROLLS, function(w, config)
			config.migrate_legacy_delays()
			helpers.assert_eq(config.set_override("rolls", nil, "color", "#222222"), true)
			helpers.assert_eq(World.read(w.override_path), "[rolls]\ncolor = \"#222222\"\n")
		end)
	end)

	helpers.it("accepts later edits when removing the empty header is refused", function()
		booted(LEGACY .. ROLLS, function(w, config)
			local publications = 0
			w.on.publish = function()
				publications = publications + 1
				w.refuse.publish = publications == 2
			end
			config.migrate_legacy_delays()
			helpers.assert_eq(World.read(w.override_path), "[_global]\n" .. ROLLS)
			helpers.assert_eq(config.set_override("rolls", nil, "color", "#222222"), true)
		end)
	end)

	helpers.it("keeps the record when config.toml refuses the delay", function()
		booted(LEGACY .. "[rolls]\ndelay = 3\n", function(w, config)
			World.write(w.config_path, "[hotstrings\n= =\n")
			config.migrate_legacy_delays()
			helpers.assert_eq(World.logged(w, "error", "could not move to config.toml"), 1)
			helpers.assert_contains(World.read(w.override_path), LEGACY)
			helpers.assert_contains(World.read(w.override_path), "delay_offset = ")
		end)
	end)

	helpers.it("names a rewrite it could not publish and keeps the old bytes", function()
		booted(LEGACY .. ROLLS, function(w, config)
			w.refuse.publish = true
			config.migrate_legacy_delays()
			helpers.assert_eq(World.logged(w, "error", "could not be rewritten as offsets"), 1)
			helpers.assert_eq(World.read(w.override_path), LEGACY .. ROLLS)
		end)
	end)
end)

helpers.describe("migrating absolute delays", function()
	helpers.it("stores an offset that follows the base delay afterwards", function()
		booted("[rolls]\ndelay = 3\n", function(w, config)
			local base = config.get_base_delay()
			config.migrate_legacy_delays()
			helpers.assert_contains(World.read(w.override_path), "delay_offset = ")
			helpers.assert_eq(config.resolve("rolls").delay, 3)
			helpers.assert_eq(config.set_base_delay(base + 1), true)
			helpers.assert_eq(config.resolve("rolls").delay, 4)
			helpers.assert_eq(World.logged(w, "error", "could not move"), 0)
		end)
	end)

	helpers.it("keeps an empty default table the user still has", function()
		booted("[_global]\n[rolls]\ndelay = 3\n", function(w, config)
			config.migrate_legacy_delays()
			helpers.assert_contains(World.read(w.override_path), "[_global]\n")
		end)
	end)

	helpers.it("writes nothing and says nothing when there is nothing to move", function()
		for _, source in ipairs({ ROLLS, false }) do
			booted(source or nil, function(w, config)
				config.migrate_legacy_delays()
				helpers.assert_eq(World.read(w.override_path), source or nil)
				helpers.assert_eq(World.logged(w, "info", "Delay overrides migrated"), 0)
				if not source then helpers.assert_eq(World.logged(w, "warn", "expansion_delay"), 0) end
			end, function(w) World.write(w.config_path, "[hotstrings]\nexpansion_delay = -1\n") end)
		end
	end)
end)

return helpers
