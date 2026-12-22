--- apps/ergoptia/macos/tests/unit/hotstrings/engine/expander/registry/test_turned_off.lua

--- ==============================================================================
--- MODULE: Turned-Off Personal Entries at Load (macOS)
--- DESCRIPTION:
--- The personal editor turns an entry off with `enabled = false`: the file
--- keeps it and the editor shows it, but the registry must register nothing for
--- it. The shared reader ignored the key, so a turned-off entry kept firing.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("Registry — turned-off personal entries (personal-enabled)", function()
	local Registry = helpers.load_with_stubs("hotstrings.engine.expander.registry")

	helpers.it("a turned-off entry is never registered and an entry turned on is (personal-enabled)", function()
		local path = os.tmpname()
		local handle = assert(io.open(path, "wb"))
		handle:write(table.concat({
			"[_meta]", "sections_order = [\"words\"]", "",
			"[[words]]",
			"\"off\" = { output = \"never\", is_word = false, auto_expand = true, is_case_sensitive = false, final_result = false, enabled = false }",
			"\"on\" = { output = \"always\", is_word = false, auto_expand = true, is_case_sensitive = false, final_result = false, enabled = true }",
			"",
		}, "\n"))
		handle:close()
		local state = {
			groups = { test_group = { enabled = true, sections = { words = { enabled = true } } } },
			mappings = {},
			mappings_lookup = {},
			mappings_by_tail_char = {},
			mappings_by_star_tail_char = {},
			SECTION_DELAYS = {},
			recompute_word_timeout = function() end,
			seq_counter = 0,
			magic_key = "★",
		}
		-- The shared reader itself, so the entry fields are the ones a real file gives.
		local previous_reader = package.loaded["core.text.engine.toml.reader"]
		local SharedReader = require("core.text.engine.toml_codec.reader")
		package.loaded["core.text.engine.toml.reader"] = { parse = SharedReader.parse }

		Registry.init(state)
		local ok, err = pcall(Registry.load_toml, "test_group", path)
		package.loaded["core.text.engine.toml.reader"] = previous_reader
		os.remove(path)
		assert(ok, err)

		local seen = {}
		for _, mapping in pairs(state.mappings) do
			if type(mapping) == "table" and type(mapping.trigger) == "string" then
				seen[mapping.trigger:lower()] = true
			end
		end
		helpers.assert_nil(seen.off, "a turned-off entry registers nothing")
		-- The turned-off entry comes first: a skipped entry used to stop every
		-- later entry of its section from registering on macOS.
		helpers.assert_eq(seen.on, true, "enabled = true registers, after a skipped entry")
	end)
end)
