--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_personal.lua

--- ==============================================================================
--- MODULE: Personal Hotstring Source Tests (Linux)
--- DESCRIPTION:
--- Adopts real personal files and checks which of them the owner admits, which
--- earlier choices and overrides follow a file to its own identity, and which
--- file it never treats as an independent owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local CONTENT = "[[hc]]\n\"pq\" = { output = \"r\" }\n"
local Files = require("hotstrings.engine.catalogue.personal_files")
local ID = Files.describe({ "mine", "words.toml" }).id

local function add(w, relative, content)
	local path = World.put(w, "hotstrings/" .. relative, content or CONTENT)
	w.found[w.hot] = w.found[w.hot] or {}
	table.insert(w.found[w.hot], path)
	return path
end

--- Boots over mine/words.toml with the given config.toml and override bytes.
local function booted(choices, overrides, body, prepare)
	World.run(function(w)
		add(w, "mine/words.toml")
		if choices then World.write(w.config_path, choices) end
		if overrides then World.write(w.override_path, overrides) end
		w.categories = w.categories[ID] and w.categories or { [ID] = { sections = { hc = {} } } }
		w.mappings = { { trigger = "pq", replacement = "r", group = ID, section = "hc",
			_catalogue_priority = true } }
		if prepare then prepare(w) end
		World.boot(w)
		body(w, w.config)
	end)
end

local OLD = "[hotstrings.groups]\nwords = true\n[hotstrings.modules.words]\nhc = true\n"

helpers.describe("a personal file that was never chosen", function()
	helpers.it("starts enabled with its own sections", function()
		booted(nil, nil, function(w, config)
			helpers.assert_eq(config.is_group_enabled(ID), true)
			helpers.assert_eq(config.is_section_checked(ID, "hc"), true)
			helpers.assert_eq(config.is_section_checked(ID, ""), false)
			helpers.assert_not_nil(config.personal_file_scope_binding(ID))
			helpers.assert_eq(#w.engine.live, 1)
		end)
	end)

	helpers.it("leaves an identity no file supplies off", function()
		booted(nil, nil, function(_, config)
			local unknown = Files.describe({ "mine", "gone.toml" }).id
			helpers.assert_eq(config.is_group_enabled(unknown), false)
			helpers.assert_eq(config.is_section_checked(unknown, "hc"), false)
		end)
	end)
end)

helpers.describe("choices made under the earlier file name", function()
	helpers.it("follow the file to its own identity", function()
		booted(OLD, nil, function(_, config)
			helpers.assert_eq(config.is_group_enabled(ID), true)
			helpers.assert_eq(config.is_section_checked(ID, "hc"), true)
		end)
		booted("[hotstrings.groups]\nwords = false\n", nil, function(_, config)
			helpers.assert_eq(config.is_group_enabled(ID), false)
		end)
	end)

	for _, name in ipairs({ "hc", "x.y" }) do
		helpers.it("keep " .. name .. " off until the user turns it on", function()
			local off = "[hotstrings.groups]\nwords = true\n[hotstrings.modules.words]\n\"" .. name .. "\" = false\n"
			booted(off, nil, function(w, config)
				helpers.assert_eq(config.is_section_checked(ID, name), false)
				helpers.assert_eq(config.toggle_section(ID, name), true)
				helpers.assert_eq(config.is_section_checked(ID, name), true)
				helpers.assert_true(config.init(w.engine, w.hot))
				config.load_all()
				helpers.assert_eq(config.is_section_checked(ID, name), true)
			end, function(w) w.categories = { [ID] = { sections = { [name] = {} } } } end)
		end)
	end

	helpers.it("keep the earlier override until the file has its own", function()
		local earlier = "[words]\ncolor = \"#111111\"\npriority = 61\n"
		booted(OLD, earlier, function(w, config)
			helpers.assert_eq(config.resolve(ID).color, "#111111")
			helpers.assert_eq(w.engine.live[1].priority, 61)
		end)
		local own = earlier .. "[\"" .. ID .. "\"]\ncolor = \"#222222\"\n"
		booted(OLD, own, function(w, config)
			helpers.assert_eq(config.resolve(ID).color, "#222222")
			helpers.assert_true(w.engine.live[1].priority ~= 61)
		end)
	end)
end)

helpers.describe("personal files the owner does not admit", function()
	local function unadmitted(w, config, id)
		helpers.assert_nil(config.personal_file_scope_binding(id))
		helpers.assert_eq(config.is_group_enabled(id), false)
		helpers.assert_eq(config.is_section_checked(id, "hc"), false)
		helpers.assert_eq(w.config.is_section_enabled(id, "hc"), false)
	end

	helpers.it("include a second name of the primary personal file", function()
		for _, suffix in ipairs({ "", "/" }) do
			World.run(function(w)
				local primary = World.put(w, "hotstrings/personal_hotstrings.toml", CONTENT)
				local alias = w.hot .. "/mine/words.toml"
				assert(os.execute("mkdir -p '" .. w.hot .. "/mine' && ln '" .. primary .. "' '" .. alias .. "'"))
				w.found[w.hot .. suffix] = { alias }
				w.categories = { [ID] = { sections = { hc = {} } } }
				helpers.assert_true(w.config.init(w.engine, w.hot .. suffix))
				w.config.load_all()
				unadmitted(w, w.config, ID)
			end)
		end
	end)

	helpers.it("include a copy the shipped category of the same name shadows", function()
		local shadow = Files.describe({ "rolls.toml" }).id
		World.run(function(w)
			add(w, "rolls.toml")
			local root = require("core.fs.engine.paths").shared("hotstrings/data/catalogue")
			w.found[root] = { root .. "/rolls.toml" }
			w.categories = { [shadow] = { sections = { hc = {} } } }
			World.boot(w)
			unadmitted(w, w.config, shadow)
		end)
	end)

	helpers.it("include the user's copy of a category an extension binds", function()
		local copy = Files.describe({ "rolls.toml" }).id
		World.run(function(w)
			add(w, "rolls.toml")
			World.put(w, "ext/demo/manifest.toml", "[extension.hotstring_bindings.rolls]\ncategory = \"rolls\"\n"
				.. "feature_section = \"hotstrings.rolls\"\nsource = \"common\"\n")
			w.roots = { { pack = w.dir .. "/ext/demo" } }
			w.found[w.dir .. "/ext/demo/hotstrings"] = { w.dir .. "/ext/demo/hotstrings/rolls.toml" }
			w.categories = { [copy] = { sections = { hc = {} } } }
			World.boot(w)
			helpers.assert_eq(#w.paths[1].extension.id, 4, "the fixture extension must bind the category")
			unadmitted(w, w.config, copy)
		end)
	end)

	helpers.it("include a file listed twice", function()
		World.run(function(w)
			local path = add(w, "mine/words.toml")
			table.insert(w.found[w.hot], path)
			w.categories = { [ID] = { sections = { hc = {} } } }
			World.boot(w)
			unadmitted(w, w.config, ID)
		end)
	end)
end)

helpers.describe("clearing a personal file's override", function()
	helpers.it("needs a field, and hands it to the file's own editor", function()
		booted(nil, nil, function(_, config)
			local calls = {}
			config.set_personal_metadata = function(...) calls[#calls + 1] = { n = select("#", ...), ... }; return true end
			helpers.assert_eq(config.clear_override(ID, "hc", nil), false)
			helpers.assert_eq(#calls, 0)
			helpers.assert_eq(config.clear_override(ID, "hc", "color"), true)
			helpers.assert_eq(calls, { { n = 4, ID, "hc", "color" } })
		end)
	end)
end)

return helpers
