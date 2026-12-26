--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_legacy_sections.lua

--- ==============================================================================
--- MODULE: Section Choices Under A Personal File's Old Name
--- DESCRIPTION:
--- Toggling one section of an adopted personal file leaves the others as chosen.
---
--- ROOT CAUSE ENCODED: the choices were read either from the new owner's table
--- or from the old name's, never both; the first toggle wrote one section under
--- the new owner and every other old choice was then ignored.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")
local Files = require("hotstrings.engine.catalogue.personal_files")
local ID = Files.describe({ "mine", "words.toml" }).id

helpers.describe("legacy personal section choices", function()
	helpers.it("keep the other section off when one is toggled", function()
		World.run(function(w)
			w.found[w.hot] = { World.put(w, "hotstrings/mine/words.toml", "[[hc]]\n\"pq\" = { output = \"r\" }\n") }
			World.write(w.config_path, "[hotstrings.groups]\nwords = true\n[hotstrings.modules.words]\nhc = false\nsx = false\n")
			w.categories = { [ID] = { sections = { hc = {}, sx = {} } } }
			World.boot(w)
			helpers.assert_eq(w.config.is_section_checked(ID, "sx"), false)
			helpers.assert_eq(w.config.toggle_section(ID, "hc"), true)
			helpers.assert_eq(w.config.is_section_checked(ID, "sx"), false, "toggling hc must not turn sx on")
		end)
	end)
end)
return helpers
