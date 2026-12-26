--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_sources.lua

--- ==============================================================================
--- MODULE: Hotstring Source Discovery Tests (Linux)
--- DESCRIPTION:
--- Checks which files a load hands to the loader: the bundled packs, the user's
--- own copies over them, language folders and single selected files, and which
--- missing or unreadable source refuses the load or is only reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local ROOT = "hotstrings/data/catalogue"
local function bundled() return require("core.fs.engine.paths").shared(ROOT) end

local LANGUAGE_PACKS = {
	{ "french", "autocorrection" }, { "french", "magickey" }, { "english", "autocorrection" },
	{ "english", "magickey" },
}

--- The expected tail of every catalogue: one source per language pack.
local function with_languages(sources, replaced)
	for _, pack in ipairs(LANGUAGE_PACKS) do
		local id = pack[1] .. "_" .. pack[2]
		sources[#sources + 1] = { category = id,
			path = (replaced or {})[id] or (bundled() .. "/" .. pack[1] .. "/" .. pack[2] .. ".toml") }
	end
	return sources
end

local function ship(w)
	local root = bundled()
	w.found[root] = { root .. "/autocorrection.toml", root .. "/notes.txt", root .. "/magickey.toml",
		root .. "/french/autocorrection.toml" }
end

local function loaded(prepare, body, cold_boot)
	World.run(function(w)
		ship(w)
		prepare(w)
		helpers.assert_true(w.config.init(w.engine, w.hot))
		local _, published, reason, receipt = w.config.load_all(nil, cold_boot)
		body(w, published, reason, receipt)
	end)
end

--- Runs body while the native source opener answers through `open`.
local function with_handles(open, body)
	local reader = require("core.fs.engine.regular_file_reader")
	local real = reader.open_source
	reader.open_source = function(path) return open(path, real) end
	local ok, err = pcall(body)
	reader.open_source = real
	if not ok then error(err, 0) end
end

local function components(w)
	local out = {}
	for _, source in ipairs(w.config.personal_file_sources()) do
		out[#out + 1] = table.concat(source.descriptor.components, "/")
	end
	return out
end

helpers.describe("discovered sources", function()
	helpers.it("are the bundled packs and one group per language, each once", function()
		loaded(function() end, function(w, published, _, receipt)
			helpers.assert_true(published)
			local root = bundled()
			helpers.assert_eq(w.paths, with_languages({ root .. "/autocorrection.toml", root .. "/magickey.toml" }))
			helpers.assert_eq(receipt.complete, true)
		end)
	end)

	helpers.it("take the user's copy of a pack and keep every other file apart", function()
		loaded(function(w)
			World.put(w, "hotstrings/french/autocorrection.toml", "")
			w.found[w.hot] = { w.hot .. "/magickey.toml", w.hot .. "/mine/words.toml",
				w.hot .. "/french/autocorrection.toml", w.hot .. "/personal_hotstrings.toml" }
		end, function(w, published)
			helpers.assert_true(published)
			local Files = require("hotstrings.engine.catalogue.personal_files")
			local root, mine = bundled(), Files.describe({ "mine", "words.toml" })
			local shadow = Files.describe({ "magickey.toml" })
			local expected = with_languages({
				root .. "/autocorrection.toml",
				{ path = w.hot .. "/magickey.toml", personal_source = shadow },
				w.hot .. "/personal_hotstrings.toml",
				{ path = w.hot .. "/mine/words.toml", category = mine.id, personal_source = mine },
			}, { french_autocorrection = w.hot .. "/french/autocorrection.toml" })
			helpers.assert_eq(w.paths, expected)
			helpers.assert_eq(components(w), { "magickey.toml", "mine/words.toml" })
		end)
	end)

	helpers.it("describe a personal file the same way from a folder named with a slash", function()
		World.run(function(w)
			ship(w)
			local folder = w.hot .. "/"
			w.found[folder] = { w.hot .. "/mine/words.toml" }
			helpers.assert_true(w.config.init(w.engine, folder))
			w.config.load_all()
			helpers.assert_eq(components(w), { "mine/words.toml" })
		end)
	end)
end)

helpers.describe("selected and absent personal sources", function()
	helpers.it("accept a single selected file as itself", function()
		local Files = require("hotstrings.engine.catalogue.personal_files")
		World.run(function(w)
			for _, name in ipairs({ "words.toml", "personal_hotstrings.toml" }) do
				local path = World.put(w, name, "")
				helpers.assert_true(w.config.init(w.engine, path))
				w.config.load_all()
				local described = name ~= "personal_hotstrings.toml"
				helpers.assert_eq(w.paths, { described
					and { path = path, personal_source = Files.describe({ name }) } or path })
				helpers.assert_eq(components(w), described and { name } or {})
			end
			helpers.assert_true(w.config.init(w.engine, "words.toml"))
			w.config.load_all()
			helpers.assert_eq(components(w), { "words.toml" })
		end)
	end)

	helpers.it("give a selected shipped file its bound sections", function()
		World.run(function(w)
			local shipped = bundled() .. "/magickey.toml"
			local copy = World.put(w, "magickey.toml", "")
			w.same[copy] = shipped
			helpers.assert_true(w.config.init(w.engine, copy))
			w.config.load_all()
			helpers.assert_eq(w.paths, { copy })
			helpers.assert_eq(components(w), {})
		end)
	end)

	helpers.it("scan no personal folder when none exists", function()
		World.run(function(w)
			ship(w)
			helpers.assert_true(w.config.init(w.engine))
			local _, published = w.config.load_all()
			helpers.assert_true(published)
		end)
	end)
end)

helpers.describe("sources that cannot be read", function()
	local function refused(prepare, fragment)
		loaded(prepare, function(w, published, reason)
			helpers.assert_eq(published, false)
			helpers.assert_eq(reason, "source-unavailable")
			helpers.assert_eq(World.logged(w, "error", fragment), 1)
		end)
	end

	local function partial(prepare, check)
		loaded(prepare, function(w, published, _, receipt)
			helpers.assert_true(published)
			helpers.assert_eq(receipt.complete, false)
			helpers.assert_eq(receipt.unavailable, { "personal-sources" })
			helpers.assert_eq(World.logged(w, "warn", "Some hotstring sources are unavailable"), 1)
			if check then check(w) end
		end, true)
	end

	local function unreadable(w) World.put(w, "hotstrings/french/autocorrection.toml/inside", "") end

	helpers.it("refuse a build without its bundled folder", function()
		refused(function(w) w.shared[ROOT] = false end, "bundled hotstring root is unavailable")
		refused(function(w) w.unlistable[bundled()] = "absent" end, "hotstring source enumeration refused")
	end)

	helpers.it("refuse a personal folder that cannot be listed, except at start", function()
		refused(function(w) w.unlistable[w.hot] = "denied" end, "hotstring source enumeration refused")
		partial(function(w) w.unlistable[w.hot] = "denied" end)
	end)

	helpers.it("refuse an unreadable language override, except at start", function()
		refused(unreadable, "[hotstrings_config] language override unreadable: ")
		refused(unreadable, "/french/autocorrection.toml: ")
		partial(unreadable, function(w) helpers.assert_eq(w.paths, with_languages({
			bundled() .. "/autocorrection.toml", bundled() .. "/magickey.toml" })) end)
	end)

	helpers.it("refuse a language override whose handle does not close", function()
		with_handles(function(path, real)
			if path:find("/hotstrings/french/autocorrection.toml", 1, true) then
				return { close = function() return false end }
			end
			return real(path)
		end, function() refused(function() end, "[hotstrings_config] language override close failed: ") end)
	end)
end)

helpers.describe("the shared language index", function()
	local INDEX = "hotstrings/data/catalogue/_index.toml"

	helpers.it("is required, named when it cannot be opened or read", function()
		for _, case in ipairs({
			{ "/nonexistent/_index.toml", "[hotstrings_config] hotstring index is unreadable: /nonexistent" },
			{ "directory", "[hotstrings_config] hotstring index" },
		}) do
			World.run(function(w)
				w.shared[INDEX] = case[1] == "directory" and w.hot or case[1]
				local ok, err = pcall(w.config.language_packs)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), case[2])
			end)
		end
	end)

	helpers.it("is refused when its handle reports a failed close", function()
		World.run(function(w)
			with_handles(function()
				return { read = function() return "" end, close = function() return false end }
			end, function()
				local ok, err = pcall(w.config.language_packs)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "[hotstrings_config] hotstring index could not be read: ")
			end)
		end)
	end)

	helpers.it("is read once", function()
		World.run(function(w)
			local first = w.config.language_packs()
			w.shared[INDEX] = "/nonexistent/_index.toml"
			helpers.assert_true(w.config.language_packs() == first)
		end)
	end)
end)

return helpers
