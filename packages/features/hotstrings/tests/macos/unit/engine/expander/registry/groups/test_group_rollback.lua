--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_rollback.lua

--- ==============================================================================
--- MODULE: Hotstring registry rollback
--- DESCRIPTION:
--- A refused mutation leaves every part of the registry as it was, and the
--- group records keep a stable order, delays and state across their lifecycle.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.registry_groups_world")

local PERSONAL = "personal-file:6d696e652e746f6d6c"

local function case(name, body)
	helpers.it(name, function() world.with(nil, body) end)
end

local function rules(w, path, section, trigger, extra)
	local entry = { trigger = trigger, output = trigger:upper() }
	for key, value in pairs(extra or {}) do entry[key] = value end
	w.file(path, { section }, { [section] = { entries = { entry } } })
end

local function programmatic(w, name, trigger)
	w.groups.register_lua_group(name, name, {})
	w.groups.set_group_context(name)
	w.registry.add(trigger, trigger:upper(), { is_case_sensitive = true })
	w.groups.set_group_context(nil)
	w.registry.sort_mappings()
end

helpers.describe("registry rollback: counters, hooks and resolver", function()
	case("a refused mutation forgets new hooks, order numbers and delay resolver", function(w)
		programmatic(w, "a", "aa")
		local seq, order = w.state.seq_counter, w.state.group_order_counter
		helpers.assert_eq(w.groups.transaction("edit", function()
			w.groups.set_post_load_hook("a", print)
			programmatic(w, "b", "bb")
			assert(w.groups.with_hotstring_delays(function() return 7 end, function() return true end))
			return false
		end), false)
		helpers.assert_nil(w.state.group_post_load_hooks.a)
		helpers.assert_eq(w.state.seq_counter, seq)
		helpers.assert_eq(w.state.group_order_counter, order)
		rules(w, "/bundled/c.toml", "one", "ccc")
		w.groups.load_toml("c", "/bundled/c.toml")
		helpers.assert_nil(w.state.SECTION_DELAYS.c.one)
		helpers.assert_eq(w.state.groups.c.delay_resolved, false)
	end)

	case("a resolver refused by its projection is not used by a later load", function(w)
		rules(w, "/bundled/a.toml", "one", "aaa")
		w.groups.load_toml("a", "/bundled/a.toml")
		helpers.assert_eq(w.groups.with_hotstring_delays(function() return 7 end, function() return false end), false)
		w.groups.reload_toml("a", "/bundled/a.toml")
		helpers.assert_nil(w.state.SECTION_DELAYS.a.one)
	end)

	case("a publication owner restores a mapping edited without notice", function(w)
		programmatic(w, "a", "aa")
		local owner = w.groups.capture_publication_owner()
		helpers.assert_eq(owner.run(function()
			w.state.mappings[1].repl = "edited"
			w.state.groups.a.sections[1] = { name = "new" }
			return false
		end), false)
		helpers.assert_eq(w.state.mappings[1].repl, "AA")
		helpers.assert_eq(#w.state.groups.a.sections, 0)
		helpers.assert_eq(owner.release(), true)
	end)

	case("a nested refused mutation leaves no journal behind", function(w)
		programmatic(w, "a", "aa")
		local mapping = w.state.mappings[1]
		w.groups.transaction("outer", function()
			w.groups.transaction("inner", function() return true end)
			return true
		end)
		w.groups.note_mapping_change(mapping)
		mapping.repl = "later"
		w.groups.transaction("edit", function() return false end)
		helpers.assert_eq(mapping.repl, "later")
	end)
end)

helpers.describe("registry rollback: group records", function()
	case("order numbers follow registration and survive a reload", function(w)
		rules(w, "/bundled/a.toml", "one", "aaa")
		w.groups.set_group_context("first")
		w.groups.set_group_context("")
		helpers.assert_eq(w.state.current_group, "")
		w.groups.set_group_context(nil)
		w.groups.load_toml("a", "/bundled/a.toml")
		helpers.assert_eq(w.state.groups.first.group_order, 1)
		helpers.assert_eq(w.state.groups.first.kind, "pending")
		helpers.assert_eq(w.state.groups.first.enabled, true)
		helpers.assert_eq(w.state.groups.a.group_order, 2)
		w.groups.set_group_context("first")
		w.groups.set_group_context(nil)
		helpers.assert_eq(w.state.group_order_counter, 2)
		helpers.assert_nil(w.state.groups[""])
		w.groups.register_lua_group("bare", nil, {})
		w.groups.set_group_context("bare")
		helpers.assert_eq(w.state.groups.bare.group_order, 3)
		helpers.assert_eq(w.state.groups.bare.kind, "lua")
		w.groups.set_group_context(nil)
	end)

	case("a registry without an order counter starts at one", function(w)
		w.state.group_order_counter = nil
		w.groups.set_group_context("first")
		helpers.assert_eq(w.state.groups.first.group_order, 1)
		w.groups.set_group_context(nil)
	end)

	case("registering a group again drops its stale delays and resizes the timeout", function(w)
		local resized = 0
		w.state.recompute_word_timeout = function() resized = resized + 1 end
		w.state.SECTION_DELAYS.a = { one = 2 }
		w.groups.register_lua_group("a", "A", {})
		helpers.assert_nil(w.state.SECTION_DELAYS.a)
		helpers.assert_eq(resized, 1)
		w.groups.with_hotstring_delays(function() return 1 end, function() return true end)
		helpers.assert_eq(resized, 2)
	end)

	case("TOML categories are listed by name, only while enabled", function(w)
		for _, name in ipairs({ "d", "b", "c", "a" }) do
			rules(w, "/bundled/" .. name .. ".toml", "one", name .. name)
			w.groups.load_toml(name, "/bundled/" .. name .. ".toml")
		end
		helpers.assert_eq(table.concat(w.groups.list_toml_groups(), " "), "a b c d")
		w.groups.disable_group("b")
		helpers.assert_eq(table.concat(w.groups.list_toml_groups(), " "), "a c d")
	end)

	case("every visible change moves the publication token", function(w)
		programmatic(w, "a", "aa")
		local G = w.groups
		local function moves(operation)
			local token = G.publication_token()
			operation()
			helpers.assert_true(G.publication_token() > token)
		end
		moves(function() G.set_group_context(nil) end)
		moves(function() G.set_post_load_hook("a", print) end)
		moves(function() G.register_lua_group("b", "B", {}) end)
		moves(function() G.enable_group("a") end)
		moves(function() G.disable_group("a") end)
		moves(function() G.disable_group("a") end)
	end)
end)

helpers.describe("registry rollback: lifecycle details", function()
	case("enabling a file group also runs its hook, then sorts", function(w)
		rules(w, "/bundled/a.toml", "one", "a")
		w.groups.load_toml("a", "/bundled/a.toml")
		w.groups.set_post_load_hook("a", function()
			w.groups.set_group_context("a")
			w.registry.add("hooked", "H", { is_case_sensitive = true })
			w.groups.set_group_context(nil)
		end)
		w.groups.disable_group("a")
		helpers.assert_eq(w.groups.enable_group("a"), true)
		helpers.assert_eq(w.state.mappings[1].trigger, "hooked")
	end)

	case("a file group whose file is gone stays disabled", function(w)
		rules(w, "/bundled/a.toml", "one", "aaa")
		w.groups.load_toml("a", "/bundled/a.toml")
		w.groups.disable_group("a")
		w.files["/bundled/a.toml"] = nil
		local ran = false
		w.groups.set_post_load_hook("a", function() ran = true end)
		helpers.assert_eq(w.groups.enable_group("a"), false)
		helpers.assert_eq(ran, false)
		helpers.assert_eq(w.groups.is_group_enabled("a"), false)
	end)

	case("a reload keeps the personal source only on its own path", function(w)
		local source = { id = PERSONAL, components = { "mine.toml" }, label = "mine" }
		rules(w, "/users/me/config/mine.toml", "one", "aaa")
		rules(w, "/elsewhere.toml", "one", "bbb")
		w.groups.load_toml(PERSONAL, "/users/me/config/mine.toml", nil, source)
		w.groups.reload_toml(PERSONAL, "/users/me/config/mine.toml")
		helpers.assert_eq(w.state.groups[PERSONAL].personal_source.label, "mine")
		w.groups.reload_toml(PERSONAL, "/elsewhere.toml")
		helpers.assert_nil(w.state.groups[PERSONAL].personal_source)
	end)

	case("a word the user turned off is not registered", function(w)
		package.loaded["hotstrings.engine.expander.language_filter"].is_disabled = function(group, section, trigger)
			return group == "a" and section == "one" and trigger == "aaa"
		end
		rules(w, "/bundled/a.toml", "one", "aaa")
		w.groups.load_toml("a", "/bundled/a.toml")
		helpers.assert_nil(w.live().aaa)
	end)

	case("an action entry keeps its action and workflow", function(w)
		rules(w, "/bundled/a.toml", "one", "aaa", { action = "run_workflow", workflow = "daily" })
		w.groups.load_toml("a", "/bundled/a.toml")
		helpers.assert_eq(w.live().aaa.action, "run_workflow")
		helpers.assert_eq(w.live().aaa.workflow, "daily")
	end)

	case("a template entry is compiled, and an unknown key in it is refused", function(w)
		rules(w, "/bundled/a.toml", "one", "aaa", { template = true, output = "A{date}" })
		rules(w, "/bundled/b.toml", "one", "bbb", { template = true, output = "A{NoSuchThing}" })
		w.groups.load_toml("a", "/bundled/a.toml")
		w.groups.load_toml("b", "/bundled/b.toml")
		helpers.assert_eq(type(w.live().aaa.template), "table")
		helpers.assert_nil(w.live().bbb)
		helpers.assert_eq(w.logged("A template hotstring of"), 1)
	end)
end)
