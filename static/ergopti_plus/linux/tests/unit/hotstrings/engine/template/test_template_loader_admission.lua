--- tests/unit/hotstrings/engine/template/test_template_loader_admission.lua

--- ==============================================================================
--- MODULE: Hotstring Template Loader Admission (Linux)
--- DESCRIPTION:
--- The Linux loader now has an executor: a `template = true` entry loads with
--- its compiled template (and no output key tokens of its own), an entry
--- without the flag is untouched, and an invalid template is refused at load
--- instead of being typed with its braces.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("template loader admission (hotstring-templates)", function()
	local function write(text)
		local path = os.tmpname()
		local handle = assert(io.open(path, "wb"))
		handle:write(text)
		handle:close()
		return path
	end

	helpers.it("a template entry carries its compiled template and types no braces itself (hotstring-templates)", function()
		local path = write(table.concat({
			"[_meta]", "sections_order = [\"words\"]", "",
			"[[words]]",
			"\"@sheet\" = { output = \"https://x/{clipboard|trim}/\", is_word = false, auto_expand = true, is_case_sensitive = true, final_result = false, template = true }",
			"\"plain\" = { output = \"keep {braces}\", is_word = false, auto_expand = true, is_case_sensitive = true, final_result = false }",
			"\"bad\" = { output = \"{nope}\", is_word = false, auto_expand = true, is_case_sensitive = true, final_result = false, template = true }",
			"",
		}, "\n"))
		local loader = helpers.load_module("hotstrings.engine.loader")
		local catalogue = loader.load_catalogue({ path })
		os.remove(path)
		local by_trigger = {}
		for _, mapping in ipairs(catalogue.mappings) do by_trigger[mapping.trigger] = mapping end
		helpers.assert_not_nil(by_trigger["@sheet"].template, "admitted with its compiled template")
		helpers.assert_eq(by_trigger["@sheet"].has_key_tokens, true)
		helpers.assert_eq(by_trigger["@sheet"].replacement, "https://x/{clipboard|trim}/", "the output as written, never typed")
		helpers.assert_nil(by_trigger.plain.template, "an entry without the flag is untouched")
		helpers.assert_nil(by_trigger.bad, "an invalid template is refused at load, never typed as a literal")
	end)
end)
