--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_publication.lua

--- ==============================================================================
--- MODULE: Hotstring group publication
--- DESCRIPTION:
--- Delay projections and personal source publications: what commits, what is
--- restored when a publisher refuses, and when a publication owner loses its
--- right to restore.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.registry_groups_world")

local PERSONAL = "personal-file:6d696e652e746f6d6c"
local PATH = "/users/me/config/mine.toml"

local function case(name, body, options)
	helpers.it(name, function() world.with(options, body) end)
end

local function source()
	return { id = PERSONAL, components = { "mine.toml" }, label = "mine" }
end

local function content(trigger)
	return '[[one]]\n"' .. trigger .. '" = { output = "' .. trigger:upper() .. '" }\n'
end

--- A personal group loaded from the held document.
local function personal(w)
	w.file(PATH, { "one" }, { one = { entries = { { trigger = "old", output = "OLD" } } } })
	assert(w.groups.load_toml(PERSONAL, PATH, nil, source()))
end

--- A category with two real sections, a separator and a placeholder.
local function category(w, meta)
	w.file("/bundled/a.toml", { "one", "-", "module", "two" }, {
		one = { entries = { { trigger = "aaa", output = "A" } } }, module = { is_placeholder = true },
		two = { entries = { { trigger = "bbb", output = "B" } } },
	}, meta)
	assert(w.groups.load_toml("a", "/bundled/a.toml"))
end

helpers.describe("hotstring delay projection", function()
	case("every enabled TOML section takes its resolved delay, then keeps the resolver", function(w)
		category(w, { marker = "corpus" })
		w.groups.register_lua_group("lua", "Lua", { { name = "kept" } })
		w.file("/bundled/off.toml", { "one" }, { one = {} })
		w.groups.load_toml("off", "/bundled/off.toml")
		w.groups.disable_group("off")
		local asked, published = {}, 0
		local function resolve(group, section, metadata)
			asked[#asked + 1] = group .. "/" .. section .. "/" .. tostring(metadata.marker)
			return section == "one" and 0 or 4
		end
		helpers.assert_eq(w.groups.with_hotstring_delays(resolve, function() published = published + 1 return true end), true)
		helpers.assert_eq(table.concat(asked, " "), "a/one/corpus a/two/corpus")
		helpers.assert_eq(published, 1)
		helpers.assert_eq(w.state.SECTION_DELAYS.a.one, 0)
		helpers.assert_eq(w.state.SECTION_DELAYS.a.two, 4)
		helpers.assert_eq(w.state.groups.a.delay_resolved, true)
		w.groups.enable_group("off")
		helpers.assert_eq(w.state.SECTION_DELAYS.off.one, 4 - 4)
		helpers.assert_eq(w.state.groups.off.delay_resolved, true)
	end)

	case("a refused publication or delay restores the previous delays", function(w)
		category(w, { section_delays = { one = 1 } })
		local before = w.state.WORD_TIMEOUT_SEC
		for _, delay in ipairs({ -1, 0 / 0, math.huge, "2", false }) do
			local publisher = 0
			helpers.assert_eq(w.groups.with_hotstring_delays(function() return delay end,
				function() publisher = publisher + 1 return true end), false, tostring(delay))
			helpers.assert_eq(publisher, 0)
		end
		for _, answer in ipairs({ false, "yes" }) do
			helpers.assert_eq(w.groups.with_hotstring_delays(function() return 9 end,
				function() return answer end), false)
		end
		helpers.assert_eq(w.state.SECTION_DELAYS.a.one, 1)
		helpers.assert_nil(w.state.SECTION_DELAYS.a.two)
		helpers.assert_eq(w.state.WORD_TIMEOUT_SEC, before)
		w.groups.reload_toml("a", "/bundled/a.toml")
		helpers.assert_eq(w.state.SECTION_DELAYS.a.one, 1, "a refused resolver is not kept")
		helpers.assert_eq(w.groups.with_hotstring_delays(nil, print), false)
		helpers.assert_eq(w.groups.with_hotstring_delays(print, nil), false)
	end)

	case("a resolver that answers badly refuses a later load", function(w)
		local bad = false
		helpers.assert_eq(w.groups.with_hotstring_delays(function() if bad then return bad end return 1 end,
			function() return true end), true)
		w.file("/bundled/a.toml", { "one", "-", "module" }, { one = {}, module = { is_placeholder = true } })
		for _, delay in ipairs({ -1, 0 / 0, math.huge, "2" }) do
			bad = delay
			helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml"), false, tostring(delay))
		end
		bad = false
		helpers.assert_eq(w.groups.load_toml("a", "/bundled/a.toml"), true)
		helpers.assert_eq(w.state.SECTION_DELAYS.a.one, 1)
		helpers.assert_nil(w.state.SECTION_DELAYS.a["-"])
		helpers.assert_nil(w.state.SECTION_DELAYS.a.module)
	end)

	case("the inventory lists real sections with a detached copy of the metadata", function(w)
		category(w, { nested = { value = 1 } })
		w.groups.register_lua_group("lua", "Lua", { { name = "s" } })
		local inventory = w.groups.hotstring_delay_inventory()
		helpers.assert_eq(table.concat(inventory.a.sections, " "), "one two")
		helpers.assert_nil(inventory.lua)
		inventory.a.metadata.nested.value = 2
		helpers.assert_eq(w.state.groups.a.delay_metadata.nested.value, 1)
	end)
end)

helpers.describe("personal source publication", function()
	case("an accepted publication replaces the rules of the source", function(w)
		personal(w)
		local seen
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, content("new"), function()
			seen = w.live().new ~= nil
			return true
		end), true)
		helpers.assert_eq(seen, true)
		helpers.assert_nil(w.live().old)
		helpers.assert_eq(w.groups.is_group_enabled(PERSONAL), true)
		helpers.assert_eq(w.state.groups[PERSONAL].personal_source.label, "mine")
	end)

	case("a disabled source stays disabled after its publication", function(w)
		personal(w)
		w.groups.disable_group(PERSONAL)
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, content("new"),
			function() return true end), true)
		helpers.assert_eq(w.groups.is_group_enabled(PERSONAL), false)
		helpers.assert_nil(w.live().new)
	end)

	case("a refused publisher or candidate keeps the previous rules", function(w)
		personal(w)
		for _, answer in ipairs({ false, "done" }) do
			helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, content("new"),
				function() return answer end), false)
		end
		local published = 0
		local function publish() published = published + 1 return true end
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, "[[one]\nbroken = ", publish), false)
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, "/elsewhere", content("new"), publish), false)
		helpers.assert_eq(w.groups.replace_personal_source("unknown", PATH, content("new"), publish), false)
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, content("new"), "publish"), false)
		helpers.assert_eq(published, 0)
		helpers.assert_eq(w.live().old.repl, "OLD")
		w.state.groups[PERSONAL].personal_source = nil
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, content("new"), publish), false)
	end)

end)

helpers.describe("personal source text and binding", function()
	case("source text is loaded only for the registered source at its own path", function(w)
		personal(w)
		local G, text = w.groups, content("new")
		helpers.assert_eq(G.load_toml(PERSONAL, PATH, nil, nil, 4), false)
		helpers.assert_eq(G.load_toml("a", PATH, nil, nil, text), false)
		helpers.assert_eq(G.load_toml(PERSONAL, "/elsewhere", nil, nil, text), false)
		for _, resolution in ipairs({ "x", {}, { priority_reader = print }, { delay_resolver = print } }) do
			helpers.assert_eq(G.load_toml(PERSONAL, PATH, nil, nil, text, resolution), false)
		end
		helpers.assert_eq(G.load_toml(PERSONAL, PATH, nil, source(), nil,
			{ priority_reader = print, delay_resolver = print }), false)
		helpers.assert_eq(w.live().old.repl, "OLD")
		helpers.assert_eq(G.load_toml(PERSONAL, PATH, nil, source(), text,
			{ priority_reader = function() return 17 end, delay_resolver = function() return 6 end }), true)
		helpers.assert_eq(w.live().new.priority, 17)
		helpers.assert_eq(w.state.SECTION_DELAYS[PERSONAL].one, 6)
		helpers.assert_eq(w.live().new.personal_source.id, PERSONAL)
		w.state.groups[PERSONAL].personal_source = nil
		helpers.assert_eq(G.load_toml(PERSONAL, PATH, nil, nil, text), false)
	end)

	case("the file binding stays current until the group is loaded again", function(w)
		personal(w)
		w.groups.register_lua_group("lua", "Lua", {})
		helpers.assert_nil(w.groups.personal_file_scope_binding("lua"))
		helpers.assert_nil(w.groups.personal_file_scope_binding("unknown"))
		local binding = w.groups.personal_file_scope_binding(PERSONAL)
		helpers.assert_eq(binding.path, PATH)
		helpers.assert_eq(binding.source.id, PERSONAL)
		helpers.assert_eq(binding.current(), true)
		local owner = w.groups.capture_publication_owner()
		owner.run(function()
			helpers.assert_eq(binding.current(), false)
			return true
		end)
		owner.release()
		helpers.assert_eq(binding.current(), true)
		w.groups.reload_toml(PERSONAL, PATH)
		helpers.assert_eq(binding.current(), false)
	end)
end)

helpers.describe("personal publication refusals", function()
	case("a candidate that cannot be loaded is never published", function(w)
		personal(w)
		local published = 0
		helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, content("new"),
			function() published = published + 1 return true end,
			{ priority_reader = function() return nil end, delay_resolver = function() return -1 end }), false)
		helpers.assert_eq(published, 0)
		helpers.assert_eq(w.live().old.repl, "OLD")
		helpers.assert_eq(w.logged("'replace_personal_source:" .. PERSONAL .. "' rolled back"), 1)
	end)

	for _, step in ipairs({ 1, 2 }) do
		case("a refused disable stops the publication at step " .. step, function(w)
			personal(w)
			if step == 2 then w.groups.disable_group(PERSONAL) end
			local published, seen = 0, 0
			package.loaded["core.logger.engine.logger"].debug = function(_, message)
				if message:find("disabled (", 1, true) then
					seen = seen + 1
					if seen == 1 then error("sink") end
				end
			end
			helpers.assert_eq(w.groups.replace_personal_source(PERSONAL, PATH, content("new"),
				function() published = published + 1 return true end), false)
			helpers.assert_eq(published, 0)
		end)
	end

	case("unregistering stops when the group cannot be disabled", function(w)
		personal(w)
		package.loaded["core.logger.engine.logger"].debug = function(_, message)
			if message:find("disabled (", 1, true) then error("sink") end
		end
		helpers.assert_eq(w.groups.unregister_group(PERSONAL), false)
		helpers.assert_eq(w.groups.list_groups()[PERSONAL], true)
	end)
end)
