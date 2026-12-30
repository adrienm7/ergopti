--- tests/unit/hotstrings/engine/catalogue/test_extension_broken_beside.lua

--- ==============================================================================
--- MODULE: Hotstrings Beside a Broken Extension (Linux)
--- DESCRIPTION:
--- One extension nobody can read refused the whole catalogue: the daemon started
--- without any hotstring and every switch was refused. It is left out alone, over
--- the real files and the real loader; the others still load and switch, and the
--- broken one keeps its stored choices and its files.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local LOADER = "hotstrings.engine.loader"
local CONFIG = "hotstrings.engine.catalogue.config"
local BROKEN_TOML = "[[near\n= = =\n"
local CHOICES = '[hotstrings.groups]\n"ext:alpha:words" = true\n"ext:good:words" = true\nmagickey = true\n'
	.. '[hotstrings.modules]\n"ext:alpha:words" = { near = true }\n"ext:good:words" = { near = true }\n'
	.. "magickey = { text_expansion_git = true }\n"

--- One section holding one rule.
local function rule(section, trigger)
	return "[[" .. section .. ']]\n"' .. trigger .. '" = { output = "b" }\n'
end

--- A manifest that supplies the magic key's text expansion from one of its files.
local function binding(stem)
	return "[extension.hotstring_bindings." .. stem .. ']\ncategory = "magickey"\n'
		.. 'feature_section = "hotstrings.magic_key"\nsource = "common"\nsections = ["text_expansion_git"]\n'
end

--- Runs body over the real loader, the extension "good" and the given files.
--- @param files table Map of path below the extension folder to text.
--- @param body function body(world)
local function with_extensions(files, body)
	World.run(function(w)
		package.loaded[LOADER], package.loaded[CONFIG] = nil, nil
		w.config = require(CONFIG)
		World.put(w, "config.toml", CHOICES)
		World.put(w, "ext/good/hotstrings/words.toml", rule("near", "zzgood"))
		for path, text in pairs(files) do World.put(w, "ext/" .. path, text) end
		w.roots = { w.dir .. "/ext" }
		w.reread = function()
			for path, text in pairs(files) do
				helpers.assert_eq(World.read(w.dir .. "/ext/" .. path), text, path .. " is never rewritten")
			end
		end
		body(w)
	end)
end

--- The extension or category a live trigger comes from, nil when it does not run.
local function group_of(w, trigger)
	for _, mapping in ipairs(w.engine.live or {}) do
		if mapping.trigger == trigger then return mapping.group end
	end
	return nil
end

--- Starts, switches "good" off, on and off again, and reads what is left.
local function start_and_switch(w)
	helpers.assert_true(w.config.init(w.engine, w.hot, w.on_change))
	local _, started = w.config.load_all(nil, true)
	helpers.assert_eq(started, true, "the start keeps the other hotstrings")
	helpers.assert_eq(group_of(w, "zzgood"), "ext:good:words")
	helpers.assert_eq(w.config.toggle_group("ext:good:words"), true, "off")
	helpers.assert_nil(group_of(w, "zzgood"))
	helpers.assert_eq(w.config.set_category_scope_enabled({ "ext:good:words" }, true), true, "on")
	helpers.assert_eq(group_of(w, "zzgood"), "ext:good:words")
	helpers.assert_true(w.config.disable_all() > 0, "every category off")
	local stored = require("core.text.engine.toml_codec").decode(World.read(w.config_path)).hotstrings
	helpers.assert_eq(stored.groups["ext:alpha:words"], true, "the broken one keeps its choice")
	helpers.assert_eq(stored.modules["ext:alpha:words"], { near = true })
	helpers.assert_nil(stored.groups["ext:good:words"], "and the other one is off")
	w.reread()
end

helpers.describe("a broken extension beside healthy ones", function()
	helpers.it("(broken-beside) costs itself when its file is no hotstring file", function()
		with_extensions({ ["alpha/hotstrings/words.toml"] = BROKEN_TOML,
			["alpha/hotstrings/more.toml"] = rule("near", "zzmore") }, function(w)
			start_and_switch(w)
			helpers.assert_true(w.config.get_category("ext:alpha:more") ~= nil, "its other file still loads")
			helpers.assert_nil(w.config.get_category("ext:alpha:words"))
			helpers.assert_true(World.logged(w, "error", "alpha/hotstrings/words.toml' cannot be read and is left out") > 0,
				"the log names the file")
		end)
	end)

	helpers.it("(broken-beside) costs itself when its manifest cannot be read", function()
		with_extensions({ ["alpha/manifest.toml"] = "[extension]\nname = 5\n",
			["alpha/hotstrings/words.toml"] = rule("near", "zzalpha") }, function(w)
			start_and_switch(w)
			helpers.assert_true(World.logged(w, "error", "Extension 'alpha' is left out: ") > 0)
		end)
	end)

	helpers.it("(broken-beside) gives a built-in section back when its file for it is broken", function()
		with_extensions({ ["alpha/manifest.toml"] = binding("mine"), ["alpha/hotstrings/mine.toml"] = BROKEN_TOML,
			["alpha/hotstrings/words.toml"] = rule("near", "zzalpha") }, function(w)
			start_and_switch(w)
			local section = w.config.get_category("magickey").sections.text_expansion_git
			helpers.assert_true(section.count > 1, "the shipped section loads instead")
			helpers.assert_nil(section.extension)
			helpers.assert_nil(w.config.get_category("ext:alpha:words"), "the extension is left out whole")
			helpers.assert_true(World.logged(w, "error", "Extension 'alpha' is left out: its file '") > 0)
		end)
	end)

	helpers.it("(broken-beside) comes back once its file is repaired", function()
		with_extensions({ ["alpha/manifest.toml"] = binding("mine"), ["alpha/hotstrings/mine.toml"] = BROKEN_TOML }, function(w)
			w.config.init(w.engine, w.hot, w.on_change)
			w.config.load_all(nil, true)
			World.put(w, "ext/alpha/hotstrings/mine.toml", rule("text_expansion_git", "zzmine"))
			w.config.reload()
			helpers.assert_eq(group_of(w, "zzmine"), "magickey")
		end)
	end)

	helpers.it("(broken-beside) leaves another copy of the same extension in its place", function()
		with_extensions({}, function(w)
			World.put(w, "first/alpha/manifest.toml", binding("mine"))
			World.put(w, "first/alpha/hotstrings/mine.toml", rule("text_expansion_git", "zzfirst"))
			World.put(w, "later/alpha/manifest.toml", binding("mine"))
			World.put(w, "later/alpha/hotstrings/mine.toml", BROKEN_TOML)
			w.roots = { w.dir .. "/first", w.dir .. "/ext", { pack = w.dir .. "/later/alpha" } }
			w.config.init(w.engine, w.hot, w.on_change)
			helpers.assert_eq(select(2, w.config.load_all(nil, true)), true)
			helpers.assert_eq(group_of(w, "zzfirst"), "magickey")
			helpers.assert_eq(group_of(w, "zzgood"), "ext:good:words")
		end)
	end)

	helpers.it("(broken-beside) lets the first of two that supply one section keep it", function()
		with_extensions({ ["beta/manifest.toml"] = binding("mine"), ["beta/hotstrings/mine.toml"] = rule("text_expansion_git", "zzbeta") },
			function(w)
				World.put(w, "first/zeta/manifest.toml", binding("words"))
				World.put(w, "first/zeta/hotstrings/words.toml", rule("text_expansion_git", "zzzeta"))
				w.roots = { w.dir .. "/first", w.dir .. "/ext" }
				helpers.assert_true(w.config.init(w.engine, w.hot, w.on_change))
				helpers.assert_eq(select(2, w.config.load_all(nil, true)), true)
				helpers.assert_eq(group_of(w, "zzzeta"), "magickey", "the first found, whatever its name")
				helpers.assert_nil(group_of(w, "zzbeta"))
				helpers.assert_true(World.logged(w, "error", "Extension 'beta' is left out: Two extensions bind") > 0)
				start_and_switch(w)
			end)
	end)

	helpers.it("(broken-beside) starts beside a broken file of the user's own too", function()
		with_extensions({}, function(w)
			World.put(w, "hotstrings/rolls.toml", BROKEN_TOML)
			start_and_switch(w)
			helpers.assert_eq(World.read(w.hot .. "/rolls.toml"), BROKEN_TOML, "the file is never rewritten")
		end)
	end)
end)
