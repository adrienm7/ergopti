--- tests/unit/hotstrings/engine/catalogue/config/test_config_migrate_refused.lua

--- ==============================================================================
--- MODULE: A Refused Move Of The Default Delay (Linux)
--- DESCRIPTION:
--- The default delay of an earlier build stays in the override file while
--- config.toml refuses it: nothing is written, and nothing is said to have moved.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local LEGACY = "[_global]\ndelay = 2\n"

helpers.describe("a default delay config.toml refuses", function()
	helpers.it("is neither rewritten nor announced as migrated", function()
		World.run(function(w)
			World.write(w.override_path, LEGACY)
			World.boot(w)
			World.write(w.config_path, "[hotstrings\n= =\n")
			local publications = 0
			w.on.publish = function() publications = publications + 1 end
			w.config.migrate_legacy_delays()
			helpers.assert_eq(World.logged(w, "error", "could not move to config.toml"), 1)
			helpers.assert_eq(World.logged(w, "info", "Delay overrides migrated"), 0)
			helpers.assert_eq(publications, 0)
			helpers.assert_eq(World.read(w.override_path), LEGACY)
		end)
	end)
end)
