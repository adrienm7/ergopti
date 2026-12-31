--- tests/unit/hotstrings/engine/expander/catalogue_index/test_category_scope.lua

--- ==============================================================================
--- MODULE: Category Scope Switching
--- DESCRIPTION:
--- Which groups and sections one category switch touches, and when it refuses,
--- personal files included.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.section_store_world")

local function scope(w, targets, enabled, excluded)
	return w.registry.set_category_scope_enabled(targets, enabled, nil, excluded)
end

--- A personal file's id, its adoption doubles and what each of them answers.
local function personal_world(answers, body)
	local record = { admitted = true }
	World.with({ modules = {
		["hotstrings.engine.catalogue.personal_hotstrings"] = {
			adoption = function() return answers.record ~= false and record or nil end,
			adoption_current = function() return answers.current ~= false end,
		},
		["settings.engine.preferences.preferences"] = {
			personal_choices_available = function() return answers.available ~= false end,
		},
	} }, function(w, s)
		local id = require("hotstrings.engine.catalogue.personal_files").describe({ "mine.toml" }).id
		s.group(id, "one")
		require("hotstrings.engine.expander.registry_groups").personal_file_scope_binding = function()
			if answers.binding == false then return nil end
			return { current = function() return answers.native ~= false end }
		end
		body(w, s, id)
	end)
end

helpers.describe("category scope", function()
	helpers.it("switches the gate and every actionable section of each target", function()
		World.with(nil, function(w, s)
			w.registry.register_lua_group("g", "G", { { name = "one" }, { name = "-" },
				{ name = "mod", is_module_placeholder = true }, { name = "two" }, { name = "bound" } })
			s.group("h", "three")
			helpers.assert_eq(scope(w, { "g", "h" }, true, { g = { bound = true } }), true)
			for _, leaf in ipairs({ { "g", "one" }, { "g", "two" }, { "h", "three" } }) do
				helpers.assert_eq(s.values[s.key(leaf[1], leaf[2])], true, leaf[2])
			end
			helpers.assert_nil(s.values[s.key("g", "mod")])
			helpers.assert_nil(s.values[s.key("g", "bound")])
			helpers.assert_eq(scope(w, { "g" }, false), true)
			helpers.assert_eq({ w.registry.is_group_enabled("g"), w.registry.is_group_enabled("h") },
				{ false, true })
		end)
	end)

	helpers.it("refuses exclusions that are not a table, and an unknown target", function()
		World.with(nil, function(w, s)
			s.group("g", "one")
			helpers.assert_eq(scope(w, { "g" }, true, "one"), false)
			helpers.assert_eq(s.logged("error set_category_scope_enabled: excluded sections must be a table"), 1)
			helpers.assert_eq(scope(w, { "other" }, true), false)
			helpers.assert_eq(s.logged("error Category selection refused: "), 1)
			helpers.assert_nil(s.done.acquire_owned)
		end)
	end)

	helpers.it("switches a personal file whose adoption is current", function()
		personal_world({}, function(w, s, id)
			helpers.assert_eq(scope(w, { id }, true), true)
			helpers.assert_eq(s.values[s.key(id, "one")], true)
		end)
	end)

	for label, answers in pairs({
		["has no adoption record"] = { record = false },
		["has no bound owner"] = { binding = false },
		["has a superseded owner"] = { native = false },
		["has a stale adoption"] = { current = false },
		["cannot save its choices"] = { available = false },
	}) do
		helpers.it("refuses a personal file that " .. label, function()
			personal_world(answers, function(w, s, id)
				helpers.assert_eq(scope(w, { id }, true), false)
				helpers.assert_nil(s.done.acquire_owned)
			end)
		end)
	end

	helpers.it("asks whether personal choices can be saved only for a personal file", function()
		World.with({ modules = { ["settings.engine.preferences.preferences"] = {
			personal_choices_available = function() return false end } } }, function(w, s)
			s.group("g", "one")
			helpers.assert_eq(scope(w, { "g" }, true), true)
		end)
	end)
end)
