--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_guards.lua

--- ==============================================================================
--- MODULE: Hotstring registry guards
--- DESCRIPTION:
--- What the publication token and the publication owner notice, what a rollback
--- restores and reports, and the small records the group loaders keep.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.registry_groups_world")

local CALLBACKS = { "add", "sort_mappings", "is_section_enabled", "resolve_priority",
	"rebuild_lookup", "rebuild_tail_indexes", "drop_classify_cache" }

local function case(name, body)
	helpers.it(name, function() world.with(nil, body) end)
end

--- The group owner alone, over rebuild callbacks a case can script.
local function scripted(name, body)
	helpers.it(name, function()
		world.with({ uninitialized = true }, function(w)
			local calls = {}
			for _, callback in ipairs(CALLBACKS) do calls[callback] = function() return true end end
			w.state.mappings, w.state.groups = {}, { a = { enabled = true, sections = {} } }
			assert(w.groups.init(w.state, calls))
			body(w, w.groups, calls)
		end)
	end)
end

local function committed_owner(G, w)
	local owner = G.capture_publication_owner()
	assert(owner.run(function()
		w.state.groups.a.meta_description = "Candidate"
		return true
	end) == true)
	return owner
end

helpers.describe("publication token", function()
	scripted("any transaction moves it, and a restore moves it again", function(w, G)
		local token = G.publication_token()
		helpers.assert_eq(G.transaction("edit", function()
			w.state.groups.a.meta_description = "edited"
			return true
		end), true)
		helpers.assert_true(G.publication_token() > token)
		local owner = committed_owner(G, w)
		token = G.publication_token()
		helpers.assert_eq(owner.retry_inverse(), true)
		helpers.assert_true(G.publication_token() > token)
	end)

	case("later cache drops are still noticed after a restore", function(w)
		w.groups.register_lua_group("a", "A", {})
		local owner = committed_owner(w.groups, w)
		helpers.assert_eq(owner.retry_inverse(), true)
		helpers.assert_eq(owner.release(), true)
		local token = w.groups.publication_token()
		w.registry.drop_classify_cache()
		helpers.assert_true(w.groups.publication_token() > token)
	end)
end)

helpers.describe("publication owner: refused restores", function()
	scripted("a rebuild that does not acknowledge refuses the restore until it does", function(w, G, calls)
		local owner = committed_owner(G, w)
		calls.rebuild_tail_indexes = function() return false end
		helpers.assert_eq(owner.retry_inverse(), false)
		helpers.assert_eq(owner.release(), false)
		calls.rebuild_tail_indexes = function() return true end
		helpers.assert_eq(owner.retry_inverse(), true)
		helpers.assert_eq(owner.release(), true)
	end)

	scripted("a mutation noted during the restore revokes the owner", function(w, G, calls)
		local owner = committed_owner(G, w)
		calls.rebuild_lookup = function() G.note_registry_mutation() return true end
		helpers.assert_eq(owner.retry_inverse(), false)
		calls.rebuild_lookup = function() return true end
		helpers.assert_eq(owner.retry_inverse(), false)
		helpers.assert_eq(owner.release(), false)
	end)

	scripted("a rebuild that changes the restored registry revokes the owner", function(w, G, calls)
		local owner = committed_owner(G, w)
		calls.rebuild_lookup = function() w.state.current_group = "Foreign" return true end
		helpers.assert_eq(owner.retry_inverse(), false)
		calls.rebuild_lookup = function() return true end
		helpers.assert_eq(owner.retry_inverse(), false)
	end)

	scripted("an index replaced before the run refuses it", function(w, G)
		local owner = G.capture_publication_owner()
		w.state.mappings_lookup = {}
		helpers.assert_eq(owner.run(function() return true end), false)
	end)

	scripted("shared and cyclic records are compared, and a changed type is noticed", function(w, G)
		local shared = { "s" }
		local group = w.state.groups.a
		group.first, group.second, group.self, group.list = shared, shared, group, {}
		local owner = G.capture_publication_owner()
		helpers.assert_eq(owner.run(function() return true end), true)
		helpers.assert_eq(owner.current(), true)
		group.list = "text"
		helpers.assert_eq(owner.current(), false)
	end)
end)

helpers.describe("rollback reports", function()
	scripted("a failed index rebuild and cache drop are each reported", function(w, G, calls)
		local function fail() return G.transaction("edit", function() return false end) end
		calls.rebuild_lookup = function() error("lookup") end
		fail()
		helpers.assert_eq(w.logged("could not rebuild indexes"), 1)
		helpers.assert_eq(w.logged("classification cache"), 0)
		calls.rebuild_lookup = function() end
		calls.rebuild_tail_indexes = function() error("tail") end
		fail()
		helpers.assert_eq(w.logged("could not rebuild indexes"), 2)
		calls.rebuild_tail_indexes = function() end
		calls.drop_classify_cache = function() error("cache") end
		fail()
		helpers.assert_eq(w.logged("could not rebuild indexes"), 2)
		helpers.assert_eq(w.logged("could not clear the classification cache"), 1)
	end)

	case("delays changed in place are restored", function(w)
		w.state.SECTION_DELAYS.a = { one = 1 }
		w.groups.transaction("edit", function()
			w.state.SECTION_DELAYS.a.one = 9
			return false
		end)
		helpers.assert_eq(w.state.SECTION_DELAYS.a.one, 1)
	end)
end)

helpers.describe("group records", function()
	case("a Lua file group is enabled and of its kind", function(w)
		local path = os.tmpname()
		assert(w.groups.load_file("luag", path) == true)
		os.remove(path)
		helpers.assert_eq(w.groups.is_group_enabled("luag"), true)
		helpers.assert_eq(w.state.groups.luag.kind, "lua")
		helpers.assert_eq(w.state.groups.luag.group_order, 1)
	end)

	case("key and value sections register in the byte order of their keys", function(w)
		local entries = {}
		for index = 1, 30 do entries[string.format("k%02d", index)] = tostring(index) end
		entries.is_placeholder = false
		w.file("/bundled/a.toml", { "one" }, { one = entries })
		w.groups.load_toml("a", "/bundled/a.toml")
		local live = w.live()
		for index = 2, 30 do
			helpers.assert_true(live[string.format("k%02d", index - 1)].seq < live[string.format("k%02d", index)].seq)
		end
		helpers.assert_eq(w.state.groups.a.sections[1].count, 30)
		helpers.assert_nil(live.is_placeholder)
	end)

	case("disabling or enabling twice does nothing the second time", function(w)
		w.file("/bundled/a.toml", { "one" }, { one = { entries = { { trigger = "aaa", output = "A" } } } })
		w.groups.load_toml("a", "/bundled/a.toml")
		w.groups.enable_group("a")
		helpers.assert_eq(#w.parsed, 1)
		w.groups.disable_group("a")
		w.groups.disable_group("a")
		helpers.assert_eq(w.logged("disabled (0 mapping(s) remaining)"), 1)
	end)

	case("a rolled back mutation names its operation and group", function(w)
		w.groups.register_lua_group("a", "A", {})
		local logger = package.loaded["core.logger.engine.logger"]
		local boom = function() error("sink") end
		w.files["/bundled/a.toml"] = "throw"
		w.groups.load_toml("a", "/bundled/a.toml")
		w.groups.reload_toml("a", "/bundled/a.toml")
		w.groups.load_file("a", "/nowhere.lua")
		logger.debug = boom
		w.groups.disable_group("a")
		w.groups.unregister_group("a")
		for _, label in ipairs({ "load_toml:a", "reload_toml:a", "load_file:a", "disable_group:a",
			"unregister_group:a" }) do
			helpers.assert_true(w.logged("Registry mutation '" .. label .. "' rolled back") >= 1, label)
		end
		helpers.assert_eq(w.groups.is_group_enabled("a"), true)
	end)

	case("a Lua load is announced before it runs", function(w)
		w.groups.load_file("luag", "/nowhere.lua")
		helpers.assert_eq(w.logged("start Loading Lua mapping file"), 1)
	end)
end)

local PERSONAL = "personal-file:6d696e652e746f6d6c"

local function rules(w, path, entries)
	w.file(path, { "one" }, { one = { entries = entries } })
end

local function one(trigger)
	return { trigger = trigger, output = trigger:upper() }
end

helpers.describe("group loaders: counts and reports", function()
	case("a turned-off entry is left out of the menu count", function(w)
		rules(w, "/bundled/a.toml", { one("aaa"), one("bbb"),
			{ trigger = "ccc", output = "C", enabled = false } })
		w.groups.load_toml("a", "/bundled/a.toml")
		helpers.assert_eq(w.state.groups.a.sections[1].count, 2)
	end)

	case("an empty file is still reported after other groups loaded", function(w)
		rules(w, "/bundled/a.toml", { one("aaa") })
		rules(w, "/bundled/b.toml", {})
		w.groups.load_toml("a", "/bundled/a.toml")
		w.groups.load_toml("b", "/bundled/b.toml")
		helpers.assert_eq(w.logged("registered ZERO mappings"), 1)
		helpers.assert_eq(w.logged("are disabled"), 0)
	end)

	case("a loaded section counts as enabled, so an empty one is not called disabled", function(w)
		w.file("/bundled/a.toml", { "one", "two" }, { one = { entries = {} }, two = { entries = {} } })
		require("core.fs.adapters.storage").set(w.registry.section_setting_key("a", "two"), false)
		w.groups.load_toml("a", "/bundled/a.toml")
		helpers.assert_eq(w.logged("registered ZERO mappings"), 1)
	end)

	case("a Lua file's mappings carry the order of their group", function(w)
		w.groups.set_group_context("first")
		w.groups.set_group_context(nil)
		_G.__registry_world = w.registry
		local path = os.tmpname()
		local handle = assert(io.open(path, "w"))
		handle:write("__registry_world.add('lua', 'L', { is_case_sensitive = true })")
		handle:close()
		w.groups.load_file("luag", path)
		os.remove(path)
		_G.__registry_world = nil
		helpers.assert_eq(w.live().lua.group_order, 2)
	end)

	case("a disabled group's triggers stop being known at once", function(w)
		rules(w, "/bundled/a.toml", { one("aaa") })
		w.groups.load_toml("a", "/bundled/a.toml")
		local before = w.registry.classify_trigger("aaa")
		w.groups.disable_group("a")
		helpers.assert_true(before ~= w.registry.classify_trigger("aaa"))
	end)

	case("an autocorrection category accepts bound sections", function(w)
		rules(w, "/bundled/autocorrection.toml", { one("aaa") })
		rules(w, "/ext/autocorrection.toml", { one("bbb") })
		helpers.assert_eq(w.groups.load_toml("autocorrection", "/bundled/autocorrection.toml",
			{ { path = "/ext/autocorrection.toml", sections = { "one" } } }), true)
		helpers.assert_eq(w.live().bbb.repl, "BBB")
		helpers.assert_eq(#w.state.groups.autocorrection.sections, 1)
	end)
end)

helpers.describe("group loaders: refusals that stay silent", function()
	case("a projection without its two functions never opens a transaction", function(w)
		helpers.assert_eq(w.groups.with_hotstring_delays(nil, print), false)
		helpers.assert_eq(w.groups.with_hotstring_delays(print, nil), false)
		helpers.assert_eq(w.logged("rolled back"), 0)
	end)

	case("a source text or resolution of the wrong kind is refused before the load", function(w)
		local source = { id = PERSONAL, components = { "mine.toml" }, label = "mine" }
		rules(w, "/users/me/config/mine.toml", { one("aaa") })
		w.groups.load_toml(PERSONAL, "/users/me/config/mine.toml", nil, source)
		local resolution = { priority_reader = function() end, delay_resolver = function() return 1 end }
		for _, args in ipairs({ { 4 }, { "", "x" }, { "", { priority_reader = 1, delay_resolver = print } },
			{ "", { priority_reader = print, delay_resolver = 1 } }, { nil, resolution } }) do
			helpers.assert_eq(w.groups.load_toml(PERSONAL, "/users/me/config/mine.toml", nil, source,
				args[1], args[2]), false)
		end
		helpers.assert_eq(w.logged("start Loading TOML"), 1)
		helpers.assert_eq(w.logged("rolled back"), 0)
	end)

	case("a foreign group cannot take a personal source", function(w)
		w.state.groups.a = { kind = "toml", enabled = true, path = "/a.toml",
			personal_source = { id = PERSONAL, components = { "mine.toml" }, label = "mine" } }
		helpers.assert_eq(w.groups.replace_personal_source("a", "/a.toml", "", print), false)
		helpers.assert_eq(w.logged("rolled back"), 0)
		w.state.groups.a.kind = "lua"
		helpers.assert_nil(w.groups.personal_file_scope_binding("a"))
	end)

	case("a sparse or fractional section source list is refused", function(w)
		for _, sources in ipairs({ { [0] = { path = "/e", sections = { "s" } } },
			{ { path = "/e", sections = { "s" } }, [1.5] = true },
			{ { path = "/e", sections = { "s", [1.5] = "t" } } } }) do
			helpers.assert_eq(w.groups.load_toml("a", "/a.toml", sources), false)
		end
		helpers.assert_eq(#w.parsed, 0)
	end)
end)
