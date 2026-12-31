--- tests/unit/hotstrings/engine/expander/catalogue_index/test_section_migration.lua

--- ==============================================================================
--- MODULE: Historical Section Choices
--- DESCRIPTION:
--- Which choices saved under the historical key move to the current one, and
--- which are left where they are.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.section_store_world")

local function legacy(group, section) return "hotstrings_section_" .. group .. "_" .. section end

local function migrate(w) return w.registry.migrate_legacy_section_settings() end

helpers.describe("historical section choices", function()
	helpers.it("copies a saved yes or no to the current key, holding both", function()
		World.with(nil, function(w, s)
			s.group("g", "one")
			s.values[legacy("g", "one")] = false
			helpers.assert_eq(migrate(w), true)
			helpers.assert_eq(s.values[s.key("g", "one")], false)
			helpers.assert_eq(s.values[legacy("g", "one")], false)
			table.sort(s.keys)
			helpers.assert_eq(s.keys, { s.key("g", "one"), legacy("g", "one") })
			helpers.assert_nil(s.done.restore_owned, "a committed migration is not undone")
			helpers.assert_eq(w.registry.set_sections_enabled("g", { "one" }, true), true)
		end)
	end)

	helpers.it("leaves a current choice, and a value that is not yes or no", function()
		World.with(nil, function(w, s)
			s.group("g", "one", "two")
			s.values[legacy("g", "one")] = false
			s.values[s.key("g", "one")] = true
			s.values[legacy("g", "two")] = "off"
			helpers.assert_eq(migrate(w), true)
			helpers.assert_eq(s.values[s.key("g", "one")], true)
			helpers.assert_nil(s.values[s.key("g", "two")])
			helpers.assert_nil(s.done.acquire_owned)
		end)
	end)

	helpers.it("moves nothing from a historical key two sections share", function()
		World.with(nil, function(w, s)
			s.group("a_b", "c")
			s.group("a", "b_c")
			s.values[legacy("a_b", "c")] = false
			helpers.assert_eq(migrate(w), true)
			helpers.assert_nil(s.values[s.key("a_b", "c")])
			helpers.assert_nil(s.values[s.key("a", "b_c")])
			helpers.assert_nil(s.done.acquire_owned, "nothing to hold for an ambiguous key")
		end)
	end)

	helpers.it("still moves the choice of a section listed twice", function()
		World.with(nil, function(w, s)
			s.group("g", "one", "one")
			s.values[legacy("g", "one")] = true
			helpers.assert_eq(migrate(w), true)
			helpers.assert_eq(s.values[s.key("g", "one")], true)
		end)
	end)

	helpers.it("skips a section without a name", function()
		World.with(nil, function(w, s)
			s.group("g", "")
			s.values[legacy("g", "")] = true
			helpers.assert_eq(migrate(w), true)
			helpers.assert_nil(s.values[s.key("g", "")])
		end)
	end)

end)

helpers.describe("refused migrations", function()
	for label, failing in pairs({ historical = legacy("g", "one"), current = false }) do
		helpers.it("stops when the " .. label .. " key cannot be read", function()
			World.with(nil, function(w, s)
				s.group("g", "one")
				s.values[legacy("g", "one")] = true
				local key = failing or s.key("g", "one")
				s.answer.read_exact = function(asked)
					if asked == key then return false end
					return true, s.values[asked]
				end
				helpers.assert_eq(migrate(w), false)
				helpers.assert_nil(s.done.acquire_owned)
			end)
		end)
	end

	helpers.it("answers false when the store refuses to hold the keys", function()
		World.with(nil, function(w, s)
			s.group("g", "one")
			s.values[legacy("g", "one")] = true
			s.answer.acquire_owned = function() return false end
			helpers.assert_eq(migrate(w), false)
			helpers.assert_nil(s.values[s.key("g", "one")])
		end)
	end)
end)

helpers.describe("section state", function()
	helpers.it("reads the historical key only for names without an underscore", function()
		World.with(nil, function(w, s)
			s.values[legacy("g", "one")] = false
			s.values[legacy("_g", "one")] = false
			s.values[legacy("g", "_one")] = false
			helpers.assert_eq(w.registry.is_section_enabled("g", "one"), false)
			helpers.assert_eq(w.registry.is_section_enabled("_g", "one"), true)
			helpers.assert_eq(w.registry.is_section_enabled("g", "_one"), true)
		end)
	end)
end)
