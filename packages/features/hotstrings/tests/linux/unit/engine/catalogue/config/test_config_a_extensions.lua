--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_extensions.lua

--- ==============================================================================
--- MODULE: Hotstring Extension Routing Tests (Linux)
--- DESCRIPTION:
--- Routes the files installed extensions ship into the catalogue: namespaced
--- packs, whole and section bindings, and the user's own copy of a category,
--- which an extension may complete and never replaces.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local OWNER = { id = "demo", name = "Demo" }

local function extension(files, packs)
	return { id = OWNER.id, name = OWNER.name, toml_files = packs or {}, bound_files = files or {} }
end

local function bound(stem, category, sections)
	return { path = "/ext/" .. stem .. ".toml", stem = stem,
		binding = { category = category, sections = sections } }
end

local function routed(paths, files, user_paths, body, prepare)
	World.run(function(w)
		if prepare then prepare(w) end
		body(w.config.route_bound_sources(paths, { extension(files) }, user_paths), w)
	end)
end

local function log_count(w, fragment) return World.logged(w, "info", fragment) end

helpers.describe("extension packs", function()
	helpers.it("take their own namespaced category and say how many", function()
		World.run(function(w)
			local packs = { { path = "/ext/a.toml", stem = "a" }, { path = "/ext/b.toml", stem = "b" } }
			helpers.assert_eq(w.config.extension_packs({ extension(nil, packs) }), {
				{ path = "/ext/a.toml", category = "ext:demo:a", extension = OWNER },
				{ path = "/ext/b.toml", category = "ext:demo:b", extension = OWNER },
			})
			helpers.assert_eq(log_count(w, "Extensions: 2 pack(s) from 1 extension(s)."), 1)
		end)
	end)

	helpers.it("are counted when there is only one", function()
		World.run(function(w)
			w.config.extension_packs({ extension(nil, { { path = "/ext/a.toml", stem = "a" } }) })
			helpers.assert_eq(log_count(w, "Extensions: 1 pack(s) from 1 extension(s)."), 1)
		end)
	end)
end)

helpers.describe("extension packs in a load", function()
	helpers.it("are loaded after every other source", function()
		World.run(function(w)
			w.roots = { "/ext" }
			w.subdirs["/ext"] = { "/ext/demo" }
			w.found["/ext/demo/hotstrings"] = { "/ext/demo/hotstrings/a.toml" }
			World.boot(w)
			helpers.assert_eq(w.paths[#w.paths], { path = "/ext/demo/hotstrings/a.toml", category = "ext:demo:a",
				extension = { id = "demo", name = "demo" } })
		end)
	end)

	helpers.it("are the whole catalogue when nothing else is shipped", function()
		World.run(function(w)
			w.shared["hotstrings/data/catalogue/_index.toml"] = World.put(w, "index.toml", "[languages]\norder = []\n")
			w.roots = { "/ext" }
			w.subdirs["/ext"] = { "/ext/demo" }
			w.found["/ext/demo/hotstrings"] = { "/ext/demo/hotstrings/a.toml" }
			World.boot(w)
			helpers.assert_eq(w.paths, { { path = "/ext/demo/hotstrings/a.toml", category = "ext:demo:a",
				extension = { id = "demo", name = "demo" } } })
		end)
	end)

	helpers.it("never replace the user's language file they bind", function()
		World.run(function(w)
			local own = World.put(w, "hotstrings/french/magickey.toml", "")
			World.put(w, "ext/demo/manifest.toml", "[extension.hotstring_bindings.fr]\n"
				.. "category = \"french_magickey\"\nfeature_section = \"hotstrings.magickey\"\nsource = \"common\"\n")
			w.roots = { { pack = w.dir .. "/ext/demo" } }
			w.found[w.dir .. "/ext/demo/hotstrings"] = { w.dir .. "/ext/demo/hotstrings/fr.toml" }
			World.boot(w)
			local chosen
			for _, source in ipairs(w.paths) do
				if source.category == "french_magickey" then chosen = source.path end
			end
			helpers.assert_eq(chosen, own)
		end)
	end)

	helpers.it("are none, silently, when nothing is installed", function()
		World.run(function(w)
			helpers.assert_eq(w.config.extension_packs({}), {})
			helpers.assert_eq(w.config.extension_packs(), {})
			helpers.assert_eq(log_count(w, "pack(s) from"), 0)
		end)
	end)

	helpers.it("are discovered on disk when the caller gives none", function()
		World.run(function(w)
			w.roots = { "/ext" }
			w.subdirs["/ext"] = { "/ext/demo" }
			w.found["/ext/demo/hotstrings"] = { "/ext/demo/hotstrings/a.toml" }
			helpers.assert_eq(w.config.extension_packs()[1].category, "ext:demo:a")
		end)
	end)

	helpers.it("leave a broken extension out and name where it is", function()
		World.run(function(w)
			w.roots = { "/ext", { pack = "" } }
			w.subdirs["/ext"] = { "/ext/a.b", "/ext/demo" }
			w.found["/ext/demo/hotstrings"] = { "/ext/demo/hotstrings/old.bak.toml" }
			local found = w.config.discover_extensions()
			helpers.assert_eq(#found, 1)
			helpers.assert_eq(World.logged(w, "error", "Extension 'a.b' is left out: "), 1)
			helpers.assert_eq(World.logged(w, "error", "Extension /ext/demo/hotstrings/old.bak.toml is left out: "), 1)
			helpers.assert_eq(World.logged(w, "error", "is left out: "), 3)
		end)
	end)

	helpers.it("do not exist on a build without extension folders", function()
		World.run(function(w)
			helpers.assert_eq(w.config.discover_extensions(), {})
		end, function(w) w.roots = false end)
	end)
end)

helpers.describe("bound extension files", function()
	helpers.it("replace a whole category, but never the user's copy of it", function()
		local paths = { "/shipped/rolls.toml", "/user/sfb.toml", "/shipped/other.toml" }
		routed(paths, { bound("rolls", "rolls"), bound("sfb", "sfb"), bound("gone", "gone") },
			{ ["/user/sfb.toml"] = true }, function(out, w)
				helpers.assert_eq(out, {
					{ path = "/ext/rolls.toml", category = "rolls", extension = OWNER },
					{ path = "/user/sfb.toml", category = "sfb", extension = OWNER },
					"/shipped/other.toml",
					{ path = "/ext/gone.toml", category = "gone", extension = OWNER },
				})
				helpers.assert_eq(log_count(w, "overrides the file extension 'demo' binds."), 1)
				helpers.assert_eq(log_count(w, "section file(s)"), 1)
			end)
	end)

	helpers.it("supply the sections they bind after the bundled file", function()
		local own = { id = "own", name = "Own" }
		routed({ { path = "/shipped/magickey.toml", category = "magickey", extension = own } },
			{ bound("repeat", "magickey", { "a", "b" }) }, nil, function(out, w)
				helpers.assert_eq(out, {
					{ path = "/shipped/magickey.toml", category = "magickey", extension = own, skip_sections = { "a", "b" } },
					{ path = "/ext/repeat.toml", category = "magickey", only_sections = { "a", "b" }, extension = OWNER },
				})
				helpers.assert_eq(log_count(w, "routed 1 section file(s)"), 1)
			end)
	end)

	helpers.it("follow a source's category, whatever its file is called", function()
		routed({ { path = "/shipped/french/magickey.toml", category = "french_magickey" } },
			{ bound("repeat", "magickey", { "a" }) }, nil, function(out)
				helpers.assert_eq(out[1], { path = "/shipped/french/magickey.toml", category = "french_magickey" })
			end)
	end)

	helpers.it("do not let a shipped file keep a section it also declares", function()
		World.run(function(w)
			local path = World.put(w, "magickey.toml", "[[a]]\n\"x\" = { output = \"y\" }\n")
			local out = w.config.route_bound_sources({ path }, { extension({ bound("repeat", "magickey", { "a" }) }) })
			helpers.assert_eq(out[1].skip_sections, { "a" })
			helpers.assert_eq(out[2].only_sections, { "a" })
		end)
	end)

	helpers.it("say nothing when nothing is bound", function()
		routed({ "/shipped/rolls.toml" }, {}, nil, function(out, w)
			helpers.assert_eq(out, { "/shipped/rolls.toml" })
			helpers.assert_eq(log_count(w, "section file(s)"), 0)
		end)
	end)
end)

helpers.describe("the user's copy of a category with bound sections", function()
	--- Routes a user copy holding `content` against two bound sections.
	local function with_copy(content, check)
		World.run(function(w)
			local path = World.put(w, "magickey.toml", content)
			local out = w.config.route_bound_sources({ path },
				{ extension({ bound("repeat", "magickey", { "a", "b" }) }) }, { [path] = true })
			check(out, w, path)
		end)
	end

	local function kept(out, path, skipped, only)
		local expected = { { path = path, category = "magickey", skip_sections = skipped } }
		if only then
			expected[2] = { path = "/ext/repeat.toml", category = "magickey", only_sections = only, extension = OWNER }
		end
		helpers.assert_eq(out, expected)
	end

	local function section(name) return "[[" .. name .. "]]\n\"x\" = { output = \"y\" }\n" end

	helpers.it("keeps the section it declares and takes the other", function()
		with_copy(section("a"), function(out, w, path)
			kept(out, path, { "b" }, { "b" })
			helpers.assert_eq(log_count(w, "keeps its own bound section(s)."), 1)
		end)
	end)

	helpers.it("takes neither when it declares both", function()
		with_copy(section("a") .. section("b"), function(out, w, path)
			kept(out, path, {}, nil)
			helpers.assert_eq(log_count(w, "keeps its own bound section(s)."), 1)
		end)
	end)

	helpers.it("takes both when it declares neither, or cannot be read", function()
		for _, content in ipairs({ section("c"), "[[a\n= =\n" }) do
			with_copy(content, function(out, w, path)
				kept(out, path, { "a", "b" }, { "a", "b" })
				helpers.assert_eq(log_count(w, "keeps its own bound section(s)."), 0)
			end)
		end
	end)

	helpers.it("takes both when the copy is gone before it is read", function()
		World.run(function(w)
			local path = w.dir .. "/magickey.toml"
			local out = w.config.route_bound_sources({ path },
				{ extension({ bound("repeat", "magickey", { "a", "b" }) }) }, { [path] = true })
			kept(out, path, { "a", "b" }, { "a", "b" })
			helpers.assert_eq(log_count(w, "keeps its own bound section(s)."), 0)
		end)
	end)

	helpers.it("judges a healthy copy on the version the reader accepted", function()
		World.run(function(w)
			local path = World.put(w, "magickey.toml", section("a"))
			-- An editor saves another version between the two readings.
			require("core.text.engine.toml_codec.writer").read_classified = function() return section("b"), "ok" end
			local out = w.config.route_bound_sources({ path },
				{ extension({ bound("repeat", "magickey", { "a", "b" }) }) }, { [path] = true })
			kept(out, path, { "b" }, { "b" })
		end)
	end)
end)

return helpers
