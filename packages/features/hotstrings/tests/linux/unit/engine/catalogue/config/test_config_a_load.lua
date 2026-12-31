--- tests/unit/hotstrings/engine/catalogue/config/test_config_a_load.lua

--- ==============================================================================
--- MODULE: Hotstring Catalogue Publication Tests (Linux)
--- DESCRIPTION:
--- Loads a catalogue over chosen categories and sections and checks what reaches
--- the engine, what each refusal keeps, and what is logged and answered to the
--- menu about it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local CHOICES = "[hotstrings.groups]\nrolls = true\nsfb = true\n"
	.. "[hotstrings.modules.rolls]\nhc = true\nsx = false\n"

local function mapping(trigger, group, section)
	return { trigger = trigger, replacement = trigger, group = group, section = section, source_trigger = trigger }
end

local function fill(w)
	w.categories = { rolls = { sections = { hc = {}, sx = {} } }, sfb = {} }
	w.mappings = { mapping("a", "rolls", "hc"), mapping("b", "rolls", "sx"), mapping("c", "sfb"),
		mapping("d", "off"), mapping("e", "rolls", "hc"), { trigger = "f" } }
end

local function world(body, source)
	World.run(function(w)
		World.write(w.config_path, source or CHOICES)
		fill(w)
		body(w, w.config)
	end)
end

local function booted(body, source)
	world(function(w, config)
		World.boot(w)
		body(w, config)
	end, source)
end

local function live(w)
	local out = {}
	for _, item in ipairs(w.engine.live or {}) do out[#out + 1] = item.trigger end
	return table.concat(out)
end

--- Asserts a load is refused, leaving the published catalogue live.
local function kept(w, reason, fragment)
	local count, published, why = w.config.load_all()
	helpers.assert_eq(published, false)
	helpers.assert_eq(why, reason)
	helpers.assert_eq(count, 6)
	if fragment then helpers.assert_eq(World.logged(w, "error", fragment), 1) end
	helpers.assert_eq(live(w), "ace")
end

helpers.describe("what a load publishes", function()
	helpers.it("keeps the chosen categories and sections, and counts them", function()
		booted(function(w, config)
			helpers.assert_eq(live(w), "ace")
			helpers.assert_eq(config.mapping_count(), 6)
			helpers.assert_eq(config.get_groups(), { "rolls", "sfb", "off" })
			helpers.assert_eq(World.logged(w, "success", "Loaded 3 mapping(s) (2 categories, 0 parse errors)."), 1)
			helpers.assert_eq(World.logged(w, "warn", "Some hotstring sources"), 0)
			helpers.assert_eq(World.logged(w, "warn", "no TOML files"), 0)
		end)
	end)

	helpers.it("counts no parse error when the loader reports none", function()
		booted(function(w, config)
			w.errors = nil
			config.load_all()
			helpers.assert_eq(config.parse_error_count(), 0)
			w.errors = 3
			config.load_all()
			helpers.assert_eq(config.parse_error_count(), 3)
		end)
	end)

	helpers.it("counts nothing before the first load", function()
		World.run(function(w)
			helpers.assert_eq(w.config.mapping_count(), 0)
			helpers.assert_eq(w.config.parse_error_count(), 0)
		end)
	end)

	helpers.it("leaves out a word the user turned off, but never a provider's", function()
		local Language = require("hotstrings.engine.catalogue.language_settings")
		local real = Language.is_disabled
		Language.is_disabled = function(_, _, trigger) return trigger ~= "a" end
		local ok, err = pcall(booted, function(w, config)
			config.set_extra_mappings_provider(function() return { mapping("p", "rolls", "hc") } end)
			config.load_all()
			helpers.assert_eq(live(w), "acp")
			w.mappings[#w.mappings + 1] = mapping("g", "rolls", "hc")
			config.load_all()
			helpers.assert_eq(live(w), "acp", "the last catalogue word is turned off like the others")
		end)
		Language.is_disabled = real
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("what a load adds and stages", function()
	helpers.it("appends what the provider supplies and says how much", function()
		booted(function(w, config)
			helpers.assert_eq(config.set_extra_mappings_provider(function() return { mapping("p", "x") } end), true)
			helpers.assert_eq(World.logged(w, "debug", "Extra mappings provider: set."), 1)
			local count = config.load_all()
			helpers.assert_eq(count, 4)
			helpers.assert_eq(live(w), "acep")
			helpers.assert_eq(World.logged(w, "debug", "Appended 1 mapping(s) from the provider."), 1)
			helpers.assert_eq(config.set_extra_mappings_provider(nil), true)
			helpers.assert_eq(World.logged(w, "debug", "Extra mappings provider: cleared."), 1)
		end)
	end)

	helpers.it("stages the magic key the user chose", function()
		booted(function(w, config)
			helpers.assert_eq(config.set_magic_key("§", "★"), true)
			config.load_all()
			helpers.assert_eq(w.options.magic_key, "§")
			helpers.assert_eq(w.options.canonical_magic_key, "★")
			for _, pair in ipairs({ { "ab", "★" }, { "★", "ab" } }) do
				helpers.assert_eq(config.set_magic_key(pair[1], pair[2]), false)
			end
			helpers.assert_eq(World.logged(w, "error", "substitution refused invalid state"), 2)
			helpers.assert_true(config.init(w.engine, w.hot))
			config.load_all()
			helpers.assert_nil(w.options.magic_key)
			helpers.assert_nil(w.options.canonical_magic_key)
		end)
	end)

	helpers.it("keeps a category without a canonical name off and says so", function()
		booted(function(w, config)
			w.mappings[#w.mappings + 1] = mapping("z", "a.b")
			config.load_all()
			helpers.assert_eq(live(w), "ace")
			helpers.assert_eq(World.logged(w, "error", "Category 'a.b' has no canonical configuration key"), 1)
			helpers.assert_eq(World.logged(w, "error", "has no canonical configuration key"), 1)
		end)
	end)

	helpers.it("names the triggers two loaded sources share, and nothing otherwise", function()
		booted(function(w, config)
			helpers.assert_eq(World.logged(w, "info", "Hotstring collisions: "), 0)
			helpers.assert_eq(World.logged(w, "info", "nil"), 0)
			local other = mapping("a", "sfb")
			other.replacement = "else"
			w.mappings[#w.mappings + 1] = other
			config.load_all()
			helpers.assert_eq(World.logged(w, "info", "Hotstring collisions: "), 1)
		end)
	end)

	helpers.it("commits the source snapshots only of the catalogue it published", function()
		world(function(w, config)
			w.receipt = { "receipt" }
			World.boot(w)
			helpers.assert_eq(#w.committed_receipts, 1)
			w.engine.load = function() return false end
			kept(w, "engine-publication-refused", "Catalogue publication refused: engine-publication-refused.")
			helpers.assert_eq(#w.committed_receipts, 1)
			w.engine.load = nil
			w.refuse.receipt = true
			local ok, err = pcall(config.load_all)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "source publication receipt refused")
		end)
	end)
end)

helpers.describe("what a refused load keeps", function()
	helpers.it("needs an engine", function()
		World.run(function(w)
			helpers.assert_true(w.config.init(nil, w.hot))
			local count, published, reason = w.config.load_all()
			helpers.assert_eq({ count, published, reason }, { 0, false, "engine-not-initialized" })
			helpers.assert_eq(World.logged(w, "error", "load_all(): engine not initialized."), 1)
		end)
	end)

	helpers.it("needs readable choices", function()
		booted(function(w, config)
			World.write(w.config_path, "[hotstrings\n= =\n")
			helpers.assert_eq(config.init(w.engine, w.hot), false)
			kept(w, "choices-unavailable", "load_all(): hotstring choices are unavailable")
		end)
	end)

	for _, case in ipairs({
		{ "a catalogue the loader refuses", "catalogue-not-committed",
			"Catalogue reload refused: 2 source(s) failed without a healthy snapshot; keeping 6 mapping(s).",
			function(w) w.catalogue_answer = { committed = false, errors = 2 } end },
		{ "a provider that raises", "boom", "The extra mappings provider refused the catalogue: boom.",
			function(w) w.config.set_extra_mappings_provider(function() error("boom", 0) end) end },
		{ "a provider that returns no table", "invalid-extra-mappings", "provider must return a table",
			function(w) w.config.set_extra_mappings_provider(function() return 3 end) end },
		{ "an engine that raises", "raised", "Catalogue publication refused: raised.",
			function(w) w.engine.load = function() error("raised", 0) end end },
	}) do
		helpers.it("keeps the live catalogue over " .. case[1], function()
			booted(function(w)
				case[4](w)
				kept(w, case[2], case[3])
			end)
		end)
	end
end)

helpers.describe("what a load says and who may ask", function()
	helpers.it("warns when there is nothing to load", function()
		World.run(function(w)
			w.shared["hotstrings/data/catalogue/_index.toml"] = World.put(w, "index.toml",
				"[languages]\norder = []\n")
			local _, published = World.boot(w)
			helpers.assert_true(published)
			helpers.assert_eq(World.logged(w, "warn", "load_all(): no TOML files found."), 1)
		end)
	end)

	helpers.it("says nothing of missing files when there is one", function()
		World.run(function(w)
			w.hot = World.put(w, "words.toml", "")
			World.boot(w)
			helpers.assert_eq(#w.paths, 1)
			helpers.assert_eq(World.logged(w, "warn", "no TOML files"), 0)
		end)
	end)

	helpers.it("keeps apart two sections whose names run together", function()
		booted(function(w, config)
			w.categories = { ab = { sections = { c = {} } }, a = { sections = { bc = {} } } }
			w.mappings = { mapping("y", "ab", "c"), mapping("n", "a", "bc") }
			config.load_all()
			helpers.assert_eq(live(w), "y")
		end, "[hotstrings.groups]\nab = true\na = true\n[hotstrings.modules.ab]\nc = true\n"
			.. "[hotstrings.modules.a]\nbc = false\n")
	end)

	helpers.it("forgets the previous live hotstrings when initialized again", function()
		booted(function(w, config)
			helpers.assert_eq(#config.palette_mappings(), 3)
			helpers.assert_true(config.init(w.engine, w.hot))
			helpers.assert_eq(config.palette_mappings(), {})
		end)
	end)

	helpers.it("refuses a provider that is not a function", function()
		booted(function(w, config)
			helpers.assert_eq(config.set_extra_mappings_provider(3), false)
			helpers.assert_eq(World.logged(w, "error", "expected a function, got number."), 1)
			local _, published = config.load_all()
			helpers.assert_true(published)
		end)
	end)

	helpers.it("answers only its transaction owner while one holds publication", function()
		booted(function(w, config)
			local release = config.release
			config.release = function() return false end
			helpers.assert_eq(config.enable_group("off"), false)
			config.release = release
			local _, published, reason = config.load_all()
			helpers.assert_eq({ published, reason }, { false, "personal-source-pending" })
		end)
	end)
end)

helpers.describe("common autocorrection without an acknowledged override file", function()
	helpers.it("loads everything else at start and reports it missing", function()
		local Manifest = require("menu.engine.manifest_reader")
		local Keys = require("settings._generated.keys")
		local id = Manifest.declared_section_entries(Keys.KEY.HOTSTRINGS_AUTOCORRECTION)[1].id
		World.run(function(w)
			World.write(w.config_path, "[hotstrings.groups]\nautocorrection = true\nsfb = true\n"
				.. "[hotstrings.modules.autocorrection]\n" .. id .. " = true\n")
			World.write(w.override_path, "[rolls\n= =\n")
			local root = require("core.fs.engine.paths").shared("hotstrings/data/catalogue")
			w.found[root] = { root .. "/autocorrection.toml", root .. "/sfb.toml" }
			-- The user's own copy is held back like the shipped one.
			w.found[w.hot] = { World.put(w, "hotstrings/autocorrection.toml", "") }
			w.mappings = { mapping("a", "autocorrection", id), mapping("c", "sfb") }
			helpers.assert_true(w.config.init(w.engine, w.hot))
			local _, published, _, receipt = w.config.load_all(nil, true)
			helpers.assert_true(published)
			helpers.assert_eq(live(w), "c")
			helpers.assert_eq(receipt.unavailable, { "autocorrection" })
			helpers.assert_eq(receipt.complete, false)
			local expected = { root .. "/sfb.toml" }
			for _, language in ipairs({ "french", "english" }) do
				for _, stem in ipairs({ "autocorrection", "magickey" }) do
					expected[#expected + 1] = { category = language .. "_" .. stem,
						path = root .. "/" .. language .. "/" .. stem .. ".toml" }
				end
			end
			helpers.assert_eq(w.paths, expected)
		end)
	end)
end)

helpers.describe("reload", function()
	helpers.it("hands back the load's answers and asks for one redraw", function()
		booted(function(w, config)
			local results = { n = 0 }
			local function take(...) results = { n = select("#", ...), ... } end
			take(config.reload())
			helpers.assert_eq(results.n, 4)
			helpers.assert_eq(results[1], 3)
			helpers.assert_eq(results[2], true)
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(World.logged(w, "info", "Reload requested"), 1)
		end)
	end)
end)

helpers.describe("init", function()
	helpers.it("is refused while a configuration scope is held", function()
		booted(function(w, config)
			helpers.assert_true(config.acquire({}))
			helpers.assert_eq(config.init(w.engine, w.hot), false)
		end)
	end)

	helpers.it("takes the standard folder when it exists and says which", function()
		World.run(function(w)
			World.put(w, ".config/hotstrings/words.toml", "")
			helpers.assert_true(w.config.init(w.engine))
			helpers.assert_eq(w.config.get_config_dir(), w.dir .. "/.config/hotstrings")
			helpers.assert_eq(World.logged(w, "info", "initialised (dir=" .. w.dir .. "/.config/hotstrings)."), 1)
			helpers.assert_true(w.config.init(w.engine, ""))
			helpers.assert_eq(w.config.get_config_dir(), w.dir .. "/.config/hotstrings")
		end)
	end)

	helpers.it("runs on the bundled packs when the standard folder is absent", function()
		World.run(function(w)
			helpers.assert_true(w.config.init(w.engine, w.hot))
			helpers.assert_true(w.config.init(w.engine))
			helpers.assert_nil(w.config.get_config_dir())
			helpers.assert_eq(World.logged(w, "info", "initialised (dir=(bundled))."), 1)
		end)
	end)

	helpers.it("refuses a standard folder that is a file", function()
		World.run(function(w)
			World.put(w, ".config/hotstrings", "")
			helpers.assert_eq(w.config.init(w.engine), false)
			helpers.assert_eq(World.logged(w, "error", "Hotstring directory is unavailable: file."), 1)
		end)
	end)

end)

return helpers
