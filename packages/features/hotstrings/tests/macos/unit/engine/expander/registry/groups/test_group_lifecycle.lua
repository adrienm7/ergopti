--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_lifecycle.lua

--- ==============================================================================
--- MODULE: Hotstring group lifecycle
--- DESCRIPTION:
--- What a hotstring group answers and keeps as it is registered, disabled,
--- enabled and unregistered, and what the registry refuses before it is ready.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.registry_groups_world")

local function case(name, body, options)
	helpers.it(name, function() world.with(options, body) end)
end

--- A programmatic group with one mapping, through the group context.
local function programmatic(w, name, trigger)
	w.groups.register_lua_group(name, "About " .. name, { { name = "s" } })
	w.groups.set_group_context(name)
	w.registry.add(trigger, trigger:upper(), { is_case_sensitive = true })
	w.groups.set_group_context(nil)
	w.registry.sort_mappings()
end

helpers.describe("hotstring groups: before initialization", function()
	case("every operation refuses, naming itself and the missing call", function(w)
		local G = w.groups
		local refusals = {
			load_file = function() return G.load_file("g", "/g.lua") end,
			load_toml = function() return G.load_toml("g", "/g.toml") end,
			transaction = function() return G.transaction("t", function() return true end) end,
			with_hotstring_delays = function() return G.with_hotstring_delays(print, print) end,
			hotstring_delay_inventory = function() return G.hotstring_delay_inventory() end,
			reload_toml = function() return G.reload_toml("g", "/g.toml") end,
			reroute_toml = function() return G.reroute_toml("g", "/g.toml") end,
			replace_personal_source = function() return G.replace_personal_source("g", "/g", "", print) end,
			set_group_context = function() return G.set_group_context("g") end,
			set_post_load_hook = function() return G.set_post_load_hook("g", print) end,
			disable_group = function() return G.disable_group("g") end,
			unregister_group = function() return G.unregister_group("g") end,
			personal_file_scope_binding = function() return G.personal_file_scope_binding("g") end,
			register_lua_group = function() return G.register_lua_group("g") end,
			enable_group = function() return G.enable_group("g") end,
			capture_publication_owner = function() return G.capture_publication_owner() end,
		}
		local token = G.publication_token()
		for name, call in pairs(refusals) do
			w.lines = {}
			helpers.assert_true(not call(), name)
			helpers.assert_eq(w.logged("M.init()"), 1, name)
			helpers.assert_eq(w.logged(name), 1, name)
			helpers.assert_eq(w.logged("shared state not initialized"), 1, name)
		end
		helpers.assert_eq(G.publication_token(), token)
		helpers.assert_eq(G.is_group_enabled("g"), false)
		helpers.assert_nil(next(G.list_groups()))
		helpers.assert_eq(#G.list_toml_groups(), 0)
	end, { uninitialized = true })

	case("incomplete dependencies are refused and named", function(w)
		local complete = {}
		for _, name in ipairs({ "add", "sort_mappings", "is_section_enabled", "resolve_priority",
			"rebuild_lookup", "rebuild_tail_indexes", "drop_classify_cache" }) do complete[name] = print end
		helpers.assert_eq(w.groups.init("state", complete), false)
		helpers.assert_eq(w.logged("state must be a table"), 1)
		helpers.assert_eq(w.groups.init(w.state, nil), false)
		complete.add, complete.sort_mappings = nil, "no"
		helpers.assert_eq(w.groups.init(w.state, complete), false)
		helpers.assert_eq(w.logged("missing callback(s) add, sort_mappings — initialization refused"), 1)
		complete.add, complete.sort_mappings = print, print
		helpers.assert_eq(w.groups.init(w.state, complete), true)
		helpers.assert_eq(w.groups.init(w.state, complete), true)
		helpers.assert_eq(w.logged("warn M.init() called more than once"), 1)
		helpers.assert_eq(w.groups.init({}, complete), false)
		helpers.assert_eq(w.groups.init(w.state, nil), false)
		local other = {}
		for name, value in pairs(complete) do other[name] = value end
		other.drop_classify_cache = type
		helpers.assert_eq(w.groups.init(w.state, other), false)
		helpers.assert_eq(w.logged("different dependencies are already active"), 3)
	end, { uninitialized = true })
end)

helpers.describe("hotstring groups: registration and disabling", function()
	case("a registered group is listed enabled with its description", function(w)
		programmatic(w, "a", "aa")
		helpers.assert_eq(w.state.groups.a.meta_description, "About a")
		helpers.assert_eq(w.state.groups.a.sections[1].name, "s")
		helpers.assert_eq(w.groups.list_groups().a, true)
		helpers.assert_eq(w.groups.is_group_enabled("a"), true)
		helpers.assert_eq(w.groups.is_group_enabled("b"), false)
		helpers.assert_eq(#w.groups.list_toml_groups(), 0)
		w.groups.register_lua_group("bare", nil, "none")
		helpers.assert_eq(#w.state.groups.bare.sections, 0)
		helpers.assert_eq(w.logged("debug Lua group"), 2)
	end)

	case("a group without a name is not registered", function(w)
		w.groups.register_lua_group("")
		w.groups.register_lua_group(7)
		helpers.assert_nil(next(w.groups.list_groups()))
		helpers.assert_eq(w.logged("name must be a non-empty string"), 2)
	end)

	case("disabling removes only that group's mappings and its delays", function(w)
		programmatic(w, "a", "aa")
		programmatic(w, "b", "bb")
		w.state.SECTION_DELAYS.a = { s = 3 }
		helpers.assert_eq(w.groups.disable_group("a"), true)
		helpers.assert_nil(w.live().aa)
		helpers.assert_eq(w.live().bb.repl, "BB")
		helpers.assert_eq(w.registry.has_exact_trigger("aa"), false)
		helpers.assert_eq(w.groups.is_group_enabled("a"), false)
		helpers.assert_nil(w.state.SECTION_DELAYS.a)
		helpers.assert_eq(w.logged("disabled (1 mapping(s) remaining)"), 1)
		local token = w.groups.publication_token()
		helpers.assert_eq(w.groups.disable_group("a"), true)
		helpers.assert_true(w.groups.publication_token() ~= token)
	end)

	case("unknown groups are reported, not invented", function(w)
		helpers.assert_eq(w.groups.disable_group("x"), false)
		helpers.assert_eq(w.logged("warn disable_group: unknown group 'x'"), 1)
		helpers.assert_eq(w.groups.enable_group("x"), false)
		helpers.assert_eq(w.logged("warn enable_group: unknown group 'x'"), 1)
		helpers.assert_eq(w.groups.unregister_group("x"), false)
		helpers.assert_eq(w.logged("error unregister_group: unknown group"), 1)
		helpers.assert_nil(next(w.groups.list_groups()))
	end)
end)

helpers.describe("hotstring groups: enabling a programmatic group", function()
	case("the post-load hook brings the mappings back, sorted", function(w)
		programmatic(w, "a", "aa")
		w.groups.set_post_load_hook("a", function()
			w.groups.set_group_context("a")
			w.registry.add("a", "short", { is_case_sensitive = true })
			w.registry.add("aaaa", "long", { is_case_sensitive = true })
			w.groups.set_group_context(nil)
		end)
		w.groups.disable_group("a")
		w.registry.defer_sort()
		w.registry.flush_sort()
		helpers.assert_eq(w.groups.enable_group("a"), true)
		helpers.assert_eq(w.state.mappings[1].trigger, "aaaa")
		helpers.assert_eq(w.groups.is_group_enabled("a"), true)
		helpers.assert_eq(w.logged("Enabling group"), 1)
		helpers.assert_eq(w.logged("(kind: lua)"), 1)
		local token = w.groups.publication_token()
		helpers.assert_eq(w.groups.enable_group("a"), true)
		helpers.assert_eq(#w.state.mappings, 2)
		helpers.assert_true(w.groups.publication_token() ~= token)
	end)

	case("a failing hook leaves the group disabled", function(w)
		programmatic(w, "a", "aa")
		w.groups.disable_group("a")
		w.groups.set_post_load_hook("a", function() error("hook") end)
		helpers.assert_eq(w.groups.enable_group("a"), false)
		helpers.assert_eq(w.groups.is_group_enabled("a"), false)
		helpers.assert_eq(w.logged("Registry mutation 'enable_group:a' rolled back"), 1)
	end)

	case("a hook that is not a function is refused", function(w)
		programmatic(w, "a", "aa")
		w.groups.set_post_load_hook("a", "later")
		helpers.assert_eq(w.logged("f must be a function"), 1)
		helpers.assert_nil(w.state.group_post_load_hooks.a)
		w.groups.disable_group("a")
		helpers.assert_eq(w.groups.enable_group("a"), true)
	end)

	case("unregistering forgets the group, its mappings and its hook", function(w)
		programmatic(w, "a", "aa")
		w.groups.set_post_load_hook("a", function() end)
		helpers.assert_eq(w.groups.unregister_group("a"), true)
		helpers.assert_nil(w.groups.list_groups().a)
		helpers.assert_nil(w.live().aa)
		helpers.assert_nil(w.state.group_post_load_hooks.a)
		helpers.assert_eq(w.logged("unregistered"), 1)
	end)
end)

helpers.describe("hotstring groups: transactions", function()
	case("only an exact true commits; anything else restores the corpus", function(w)
		programmatic(w, "a", "aa")
		for _, result in ipairs({ "nil", "false", "throw", "one" }) do
			local committed = w.groups.transaction("edit", function()
				w.groups.disable_group("a")
				w.state.current_group = "stray"
				w.state.WORD_TIMEOUT_SEC = 99
				if result == "throw" then error("boom") end
				if result == "false" then return false end
				if result == "one" then return 1 end
				return nil
			end)
			helpers.assert_eq(committed, false, result)
			helpers.assert_eq(w.live().aa.repl, "AA")
			helpers.assert_eq(w.registry.has_exact_trigger("aa"), true)
			helpers.assert_eq(w.groups.is_group_enabled("a"), true)
			helpers.assert_eq(w.state.current_group, nil)
			helpers.assert_true(w.state.WORD_TIMEOUT_SEC ~= 99)
		end
		helpers.assert_eq(w.logged("'edit' rolled back (details withheld; terminal type: nil)"), 1)
		helpers.assert_eq(w.groups.transaction("edit", function() return true end), true)
		helpers.assert_eq(w.groups.transaction("edit", "not a function"), false)
		helpers.assert_eq(w.logged("mutation must be a function"), 1)
	end)

	case("a rolled back edit of a live mapping restores its fields", function(w)
		programmatic(w, "a", "aa")
		local mapping = w.live().aa
		w.groups.transaction("edit", function()
			w.groups.note_mapping_change(mapping)
			mapping.repl, mapping.added = "changed", true
			w.groups.note_mapping_change(mapping)
			mapping.repl = "changed twice"
			return false
		end)
		helpers.assert_eq(mapping.repl, "AA")
		helpers.assert_nil(mapping.added)
		helpers.assert_eq(w.live().aa, mapping)
	end)
end)

helpers.describe("hotstring groups: file origin", function()
	case("a file under the configuration folder is the user's", function(w)
		helpers.assert_eq(w.groups.file_origin("/users/me/config/pack.toml"), "user")
		helpers.assert_eq(w.groups.file_origin("/bundled/pack.toml"), "bundled")
		for _, unknown in ipairs({ "", 4 }) do
			w.config_dir = unknown
			helpers.assert_eq(w.groups.file_origin("/bundled/pack.toml"), "origin unknown")
		end
		for _, module in ipairs({ {}, "paths", { get_config_dir = function() error("x") end } }) do
			package.loaded["settings.engine.paths"] = module
			helpers.assert_eq(w.groups.file_origin("/users/me/config/pack.toml"), "origin unknown")
		end
		package.loaded["settings.engine.paths"] = nil
		package.preload["settings.engine.paths"] = function() error("no paths") end
		local origin = w.groups.file_origin("/users/me/config/pack.toml")
		package.preload["settings.engine.paths"] = nil
		helpers.assert_eq(origin, "origin unknown")
	end)
end)
