--- tests/unit/hotstrings/engine/catalogue/test_loader_turned_off.lua

--- ==============================================================================
--- MODULE: Turned-Off Personal Entries at Load (Linux)
--- DESCRIPTION:
--- The personal editor turns an entry off with `enabled = false`: the file
--- keeps it and the editor shows it, but the loader must register nothing for
--- it. The shared reader ignored the key, so a turned-off entry kept firing.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("turned-off personal entries (personal-enabled)", function()
	helpers.it("a turned-off entry is never registered and an entry turned on is (personal-enabled)", function()
		local path = os.tmpname()
		local handle = assert(io.open(path, "wb"))
		handle:write(table.concat({
			"[_meta]", "sections_order = [\"words\"]", "",
			"[[words]]",
			"\"off\" = { output = \"never\", is_word = false, auto_expand = true, is_case_sensitive = false, final_result = false, enabled = false }",
			"\"on\" = { output = \"always\", is_word = false, auto_expand = true, is_case_sensitive = false, final_result = false, enabled = true }",
			"\"plain\" = { output = \"enabled = false\", is_word = false, auto_expand = true, is_case_sensitive = false, final_result = false }",
			"",
		}, "\n"))
		handle:close()
		local loader = helpers.load_module("hotstrings.engine.loader")
		local catalogue = loader.load_catalogue({ path })
		os.remove(path)
		local by_trigger = {}
		for _, mapping in ipairs(catalogue.mappings) do by_trigger[mapping.trigger] = mapping end
		helpers.assert_nil(by_trigger.off, "a turned-off entry registers nothing")
		helpers.assert_not_nil(by_trigger.on, "enabled = true registers")
		helpers.assert_not_nil(by_trigger.plain, "the key spelled in an output is no key")
	end)
end)
