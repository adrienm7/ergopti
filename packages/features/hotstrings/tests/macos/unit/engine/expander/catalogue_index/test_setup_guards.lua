--- tests/unit/hotstrings/engine/expander/catalogue_index/test_setup_guards.lua

--- ==============================================================================
--- MODULE: Registry Setup Guards
--- DESCRIPTION:
--- What every registry call answers before the registry is set up, which log
--- line names the missing step, and how setting it up twice or wrongly is
--- refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.registry_groups_world")

--- Runs body over a registry nobody initialized.
local function cold(body)
	World.with({ uninitialized = true }, function(w)
		-- The load itself reports the priority tiers; a case judges only its calls.
		w.lines = {}
		body(w)
	end)
end

--- Asserts the one error line a guarded call writes, naming itself and the step.
local function assert_named(w, name, step)
	helpers.assert_eq(#w.lines, 1, name .. ": " .. table.concat(w.lines, " | "))
	local line = w.lines[1]
	helpers.assert_contains(line, "error ")
	helpers.assert_contains(line, name)
	helpers.assert_contains(line, step)
	helpers.assert_contains(line, "shared state not initialized")
end

--- Each registry call, what it takes and what it answers while there is no state.
local GUARDED = {
	{ "sort_mappings", {}, nil },
	{ "add", { "ab", "xyz" }, nil },
	{ "collision_report", {}, nil },
	{ "palette_mappings", {}, {} },
	{ "field_run_candidates", {}, {} },
	{ "update_trigger_char", { "!" }, false },
	{ "migrate_legacy_section_settings", {}, false, "M.setup()" },
	{ "set_groups_sections_enabled", { {}, true }, false, "M.setup()" },
	{ "set_category_scope_enabled", { {}, true }, false, "M.setup()" },
	{ "apply_hotstring_preferences", { {} }, false, "M.setup()" },
	{ "get_sections", { "g" }, nil, "M.setup()" },
	{ "get_meta_description", { "g" }, nil, "M.setup()" },
}

helpers.describe("registry calls before set-up", function()
	for _, case in ipairs(GUARDED) do
		local name, arguments, answer, step = case[1], case[2], case[3], case[4] or "M.init()"
		helpers.it(name .. " refuses and names the step still missing", function()
			cold(function(w)
				helpers.assert_eq(w.registry[name](table.unpack(arguments)), answer)
				assert_named(w, name, step)
			end)
		end)
	end

	helpers.it("answers every keystroke lookup with nothing, without failing", function()
		cold(function(w)
			local registry = w.registry
			helpers.assert_nil(registry.mappings_for_tail("a"))
			helpers.assert_nil(registry.mappings_for_star_tail("a"))
			helpers.assert_nil(registry.mappings_for_literal_magic_tail("a"))
			helpers.assert_eq({ registry.classify_trigger("a") }, { false, false, false })
			helpers.assert_nil(registry.is_known_trigger("a"))
		end)
	end)
end)

helpers.describe("registry set-up", function()
	helpers.it("answers nothing for a lookup key that is not text", function()
		World.with(nil, function(w)
			helpers.assert_nil(w.registry.mappings_for_tail(nil))
			helpers.assert_nil(w.registry.mappings_for_star_tail(5))
			helpers.assert_nil(w.registry.mappings_for_literal_magic_tail(nil))
			helpers.assert_nil(w.registry.is_known_trigger(nil))
			helpers.assert_eq({ w.registry.classify_trigger(5) }, { false, false, false })
		end)
	end)

	helpers.it("takes its state once and says so", function()
		cold(function(w)
			helpers.assert_eq(w.registry.init(w.state), true)
			helpers.assert_eq(w.logged("debug Registry initialized."), 1)
		end)
	end)

	helpers.it("accepts the same state again with a warning and refuses another one", function()
		World.with(nil, function(w)
			helpers.assert_eq(w.registry.init(w.state), true)
			helpers.assert_eq(w.logged("warn M.init() called more than once"), 1)
			helpers.assert_eq(w.registry.init({}), false)
			helpers.assert_eq(w.logged("error M.init(): a different state is already active"), 1)
		end)
	end)

	helpers.it("refuses a state that is not a table", function()
		cold(function(w)
			helpers.assert_eq(w.registry.init("state"), false)
			helpers.assert_eq(w.logged("error M.init(): core_state must be a table (got string)"), 1)
			helpers.assert_eq(w.registry.setup("state"), false)
			helpers.assert_eq(w.logged("error M.setup(): core_state must be a table"), 1)
		end)
	end)

	helpers.it("sets the section side up once", function()
		cold(function(w)
			helpers.assert_eq(w.registry.setup(w.state), true)
			helpers.assert_eq(w.registry.setup(w.state), true)
			helpers.assert_eq(w.logged("warn M.setup() called more than once"), 1)
			helpers.assert_eq(w.registry.setup({}), false)
			helpers.assert_eq(w.logged("error M.setup(): a different state is already active"), 1)
		end)
	end)

	helpers.it("stays unusable when the group loader already holds another state", function()
		cold(function(w)
			local other = { mappings = {}, mappings_lookup = {}, groups = {} }
			local noop = function() return true end
			helpers.assert_eq(w.groups.init(other, { add = noop, sort_mappings = noop, is_section_enabled = noop,
				resolve_priority = noop, rebuild_lookup = noop, rebuild_tail_indexes = noop,
				drop_classify_cache = noop }), true)
			helpers.assert_eq(w.registry.init(w.state), false)
			helpers.assert_eq(w.logged("error M.init(): group registry dependency initialization refused"), 1)
			helpers.assert_nil(w.registry.add("ab", "xyz"))
			helpers.assert_eq(#w.state.mappings, 0)
		end)
	end)

	helpers.it("stays unusable when the section side already holds another state", function()
		cold(function(w)
			helpers.assert_eq(w.registry.setup({ groups = {} }), true)
			helpers.assert_eq(w.registry.init(w.state), false)
			helpers.assert_eq(w.logged("error M.init(): registry index dependency initialization refused"), 1)
			helpers.assert_eq(w.registry.update_trigger_char("!"), false)
			helpers.assert_eq(w.state.magic_key, World.STAR)
		end)
	end)
end)
