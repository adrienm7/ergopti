--- tests/unit/hotstrings/engine/expander/catalogue_index/test_small_answers.lua

--- ==============================================================================
--- MODULE: Registry Small Answers
--- DESCRIPTION:
--- The repeat switch, group descriptions, single section switches and the
--- group loader answers the registry passes through.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.section_store_world")

helpers.describe("magic key repeat switch", function()
	helpers.it("takes a yes or no, says which and announces a change", function()
		World.with(nil, function(w, s)
			local Groups = require("hotstrings.engine.expander.registry_groups")
			local before = Groups.publication_token()
			helpers.assert_eq(w.registry.set_repeat_feature_enabled(false), true)
			helpers.assert_true(Groups.publication_token() > before)
			helpers.assert_eq(w.registry.is_repeat_feature_enabled(), false)
			helpers.assert_eq(w.registry.set_repeat_feature_enabled(true), true)
			helpers.assert_eq(s.logged("debug Magic-key repeat engine: off."), 1)
			helpers.assert_eq(s.logged("debug Magic-key repeat engine: on."), 1)
			helpers.assert_eq(w.registry.set_repeat_feature_enabled("off"), false)
			helpers.assert_eq(s.logged("error Magic-key repeat state must be a boolean."), 1)
			helpers.assert_eq(w.registry.is_repeat_feature_enabled(), true)
		end)
	end)
end)

helpers.describe("group descriptions", function()
	helpers.it("gives the text of the active language, then French, then nothing", function()
		local code = "de"
		World.with({ modules = { ["core.i18n.engine.i18n"] = setmetatable(
			{ get_locale = function() return code end },
			{ __index = function() return function() return "" end end }) } }, function(w)
			w.registry.register_lua_group("g", { de = "Hallo", fr = "Salut" }, {})
			w.registry.register_lua_group("h", "plain", {})
			w.registry.register_lua_group("i", { en = "Hi" }, {})
			helpers.assert_eq(w.registry.get_meta_description("g"), "Hallo")
			helpers.assert_eq(w.registry.get_meta_description("h"), "plain")
			helpers.assert_nil(w.registry.get_meta_description("i"))
			helpers.assert_nil(w.registry.get_meta_description("unknown"))
			code = "es"
			helpers.assert_eq(w.registry.get_meta_description("g"), "Salut")
		end)
	end)
end)

helpers.describe("single section switches", function()
	helpers.it("answers for one section, several or none", function()
		World.with(nil, function(w, s)
			s.group("g", "one")
			helpers.assert_eq(w.registry.disable_section("g", "one"), true)
			helpers.assert_eq(s.values[s.key("g", "one")], false)
			helpers.assert_eq(w.registry.enable_section("g", "one"), true)
			helpers.assert_eq(w.registry.disable_section("unknown", "one"), false)
			helpers.assert_eq(w.registry.set_sections_enabled("g", {}, true), true)
		end)
	end)
end)

helpers.describe("group loader answers", function()
	for _, case in ipairs({
		{ "load_file", "load_file" }, { "load_toml", "load_toml" },
		{ "replace_personal_source", "replace_personal_source" },
		{ "list_toml_groups", "list_toml_groups" },
		{ "hotstring_delay_inventory", "hotstring_delay_inventory" },
		{ "personal_file_scope_binding", "personal_file_scope_binding" },
	}) do
		helpers.it(case[1] .. " gives the loader's answer", function()
			World.with(nil, function(w)
				local Groups = require("hotstrings.engine.expander.registry_groups")
				local answer, seen = {}, nil
				Groups[case[2]] = function(first) seen = first return answer end
				helpers.assert_true(w.registry[case[1]]("g") == answer)
				if seen ~= nil then helpers.assert_eq(seen, "g") end
			end)
		end)
	end
end)
