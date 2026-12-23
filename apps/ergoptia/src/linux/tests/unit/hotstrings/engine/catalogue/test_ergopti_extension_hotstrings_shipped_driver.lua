--- tests/unit/hotstrings/engine/catalogue/test_ergopti_extension_hotstrings_shipped_driver.lua

--- ==============================================================================
--- MODULE: Ergopti Extension Hotstrings (Linux)
--- DESCRIPTION:
--- SFB reduction, rolls and the magic key's repeat corrections moved from the
--- shared hotstrings folder into the Ergopti layout extension. These tests drive
--- the SHIPPED files through the real discovery, routing and loader: with the
--- Ergopti extension the driver ships, the three groups load under their
--- historical categories, sections and common tier, so every saved preference
--- still addresses them and the typed outputs are the ones the shared files
--- produced; without it, they are absent.
--- ==============================================================================

package.loaded["tests.support.hotstrings.engine.ergopti_extension_hotstrings_fixture"] = nil
local Fixture = require("tests.support.hotstrings.engine.ergopti_extension_hotstrings_fixture")
local helpers, Paths, Extensions, exists, load, mapping, distance_reference, user_folder, write, one_entry_pack, load_with_user_folder, with_offline_shipped_probe, with_exact_loader_ports =
	Fixture.helpers, Fixture.Paths, Fixture.Extensions, Fixture.exists, Fixture.load, Fixture.mapping, Fixture.distance_reference, Fixture.user_folder, Fixture.write, Fixture.one_entry_pack, Fixture.load_with_user_folder, Fixture.with_offline_shipped_probe, Fixture.with_exact_loader_ports




helpers.describe("Ergopti extension hotstrings: shipped with the driver", function()
	helpers.it("(ergopti-hotstrings-ext) loads the three groups from the shipped Ergopti extension", function()
		local catalogue, found = load(true)
		local ergopti
		for _, pack in ipairs(found) do if pack.id == "ergopti" then ergopti = pack end end
		helpers.assert_true(ergopti ~= nil, "the shipped Ergopti extension is discovered")
		helpers.assert_eq(#ergopti.bound_files, Fixture.manifest_bindings())
		helpers.assert_eq(#ergopti.toml_files, 0, "none of its files becomes an ext: category")

		local sfbs, rolls = catalogue.categories.sfbsreduction, catalogue.categories.rolls
		helpers.assert_true(sfbs ~= nil and rolls ~= nil, "SFB reduction and rolls keep their category ids")
		helpers.assert_true(sfbs.path:find("layout/layouts/catalog/common/ergopti/hotstrings/sfbsreduction.toml", 1, true) ~= nil,
			sfbs.path)
		helpers.assert_eq(sfbs.extension, { id = "ergopti", name = "Ergopti+" }, "the menu files it under Ergopti+")
		helpers.assert_eq(rolls.extension, { id = "ergopti", name = "Ergopti+" })
		helpers.assert_eq(sfbs.count, Fixture.file_entries("sfbsreduction"))
		helpers.assert_eq(rolls.count, Fixture.file_entries("rolls"))
		helpers.assert_eq(catalogue.categories.magickey.sections.repeat_corrections.count, Fixture.file_entries("repeatcorrections"),
			"the repeat corrections stay a section of the magic key category")
		helpers.assert_nil(catalogue.categories.magickey.extension, "the magic key category stays bundled")
		helpers.assert_eq(catalogue.categories.magickey.sections.repeat_corrections.extension,
			{ id = "ergopti", name = "Ergopti+" }, "its bound section names the extension the menu lists it under")
		helpers.assert_nil(catalogue.categories.magickey.sections.text_expansion_symbols.extension)
	end)

	helpers.it("(ergopti-hotstrings-ext) replays one historical expansion per moved group", function()
		local catalogue = load(true)
		local cases = {
			{ group = "sfbsreduction", section = "comma", trigger = ",t", output = "pt", strict = false },
			{ group = "rolls", section = "hc", trigger = "hc", output = "wh", strict = false },
			{ group = "magickey", section = "repeat_corrections", trigger = "ccê", output = "ccu", strict = false },
		}
		for _, case in ipairs(cases) do
			local m = mapping(catalogue, case.group, case.trigger)
			helpers.assert_true(m ~= nil, case.group .. " has " .. case.trigger)
			helpers.assert_eq(m.replacement, case.output)
			helpers.assert_eq(m.section, case.section, "the preference key is the historical section")
			helpers.assert_eq(m.priority, 10, "and the common tier, as when the file was shared")
			helpers.assert_eq(m.auto_expand, true)
			helpers.assert_eq(m.is_word, false)
			helpers.assert_eq(m.is_case_sensitive_strict, case.strict)
		end
	end)

	helpers.it("(ergopti-hotstrings-ext) leaves the three groups out when Ergopti is not installed", function()
		local catalogue = load(false)
		helpers.assert_nil(catalogue.categories.sfbsreduction)
		helpers.assert_nil(catalogue.categories.rolls)
		helpers.assert_nil(catalogue.categories.magickey.sections.repeat_corrections)
		helpers.assert_true(catalogue.categories.magickey.count > 0, "the bundled magic key category still loads")
	end)
end)




helpers.describe("Ergopti extension distance reduction", function()
	helpers.it("(ergopti-distance-ext) loads all 102 reference rules under the historical category and common priority", function()
		local catalogue = load(true)
		local reference = distance_reference()
		helpers.assert_eq(#reference.entries, 102)
		local category = catalogue.categories.distancesreduction
		helpers.assert_true(category ~= nil)
		helpers.assert_eq(category.extension, { id = "ergopti", name = "Ergopti+" })
		helpers.assert_true(category.path:find("layout/layouts/catalog/common/ergopti/hotstrings/distancesreduction.toml", 1, true) ~= nil)
		helpers.assert_eq(category.count, #reference.entries)
		helpers.assert_eq(category.delay, reference.meta.delay)
		helpers.assert_eq(category.description, reference.meta.description)
		helpers.assert_eq(category.sections.comma_j.delay, reference.meta.section_delays.comma_j)
		local order = {}
		for _, section in ipairs(reference.meta.sections_order) do
			if section ~= "-" then order[#order + 1] = section end
		end
		helpers.assert_eq(category.sections_order, order)
		local total = 0
		for _, mapping in ipairs(catalogue.mappings) do
			if mapping.group == reference.category then total = total + 1 end
		end
		helpers.assert_eq(total, #reference.entries, "each rule is loaded once")
		for _, row in ipairs(reference.entries) do
			local m = mapping(catalogue, reference.category, row.trigger)
			helpers.assert_true(m ~= nil, row.section .. "/" .. row.trigger)
			helpers.assert_eq(m.section, row.section)
			helpers.assert_eq(m.replacement, row.output)
			helpers.assert_eq(m.priority, 10)
			for _, flag in ipairs({ "is_word", "auto_expand", "is_case_sensitive", "final_result" }) do
				helpers.assert_eq(m[flag], row[flag], row.trigger .. "/" .. flag)
			end
			helpers.assert_eq(m.is_case_sensitive_strict, row.is_case_sensitive_strict == true,
				row.trigger .. "/is_case_sensitive_strict")
		end
		helpers.assert_eq(exists(Paths.shared("hotstrings/data/catalogue") .. "/distancesreduction.toml"), false)
		local without = load(false)
		helpers.assert_nil(without.categories.distancesreduction)
		helpers.assert_nil(without.categories.french_distancesreduction,
			"the suffixes have no source when the Ergopti extension is absent")
		for _, m in ipairs(without.mappings) do
			helpers.assert_true(m.group ~= reference.category, "no extension means no distance rules")
		end
	end)
end)




helpers.describe("Ergopti extension hotstrings: the user's own copies", function()
	helpers.it("(ergopti-distance-ext) keeps a user's distance reduction copy without appending shipped rules", function()
		local dir = user_folder()
		write(dir .. "/distancesreduction.toml", one_entry_pack("qu", "qa", "my distance"))
		local ok, categories = pcall(load_with_user_folder, dir)
		os.remove(dir .. "/distancesreduction.toml")
		os.remove(dir)
		helpers.assert_true(ok, tostring(categories))
		helpers.assert_eq(categories.distancesreduction.path, dir .. "/distancesreduction.toml")
		helpers.assert_eq(categories.distancesreduction.count, 1)
		helpers.assert_eq(categories.distancesreduction.extension, { id = "ergopti", name = "Ergopti+" })
	end)

	helpers.it("(ergopti-distance-ext) preserves canonical disabled group and section choices across reloads", function()
		local dir = user_folder()
		local config_path = dir .. "/config.toml"
		local original = '[hotstrings.groups]\ndistancesreduction = true\n'
			.. '[hotstrings.modules.distancesreduction]\nqu = true\ncomma_j = false\n'
		write(config_path, original)
		local Config = helpers.load_module("hotstrings.engine.catalogue.config")
		Config._set_config_file_for_test(config_path)
		local observed = {}
		local ok, failure = pcall(function()
			local engine = { load_mappings = function(_, mappings) observed = mappings; return true end }
			helpers.assert_true(Config.init(engine, dir))
			for _ = 1, 2 do
				local _, committed = Config.load_all()
				helpers.assert_eq(committed, true)
				helpers.assert_eq(Config.is_group_enabled("distancesreduction"), true)
				helpers.assert_eq(Config.is_section_enabled("distancesreduction", "qu"), true)
				helpers.assert_eq(Config.is_section_enabled("distancesreduction", "comma_j"), false)
				local count = 0
				for _, m in ipairs(observed) do
					if m.group == "distancesreduction" then
						count = count + 1
						helpers.assert_eq(m.section, "qu", "only the historically enabled section runs")
					end
				end
				helpers.assert_eq(count, 10)
				helpers.assert_eq(require("hotstrings.engine.loader").read_file(config_path), original)
			end
			write(config_path, original:gsub("distancesreduction = true", "distancesreduction = false"))
			helpers.assert_true(Config.init(engine, dir))
			local _, committed = Config.load_all()
			helpers.assert_eq(committed, true)
			helpers.assert_eq(Config.is_group_enabled("distancesreduction"), false)
			helpers.assert_eq(Config.is_section_checked("distancesreduction", "qu"), true)
			for _, m in ipairs(observed) do helpers.assert_true(m.group ~= "distancesreduction") end
		end)
		Config._set_config_file_for_test(nil)
		os.remove(config_path)
		os.remove(dir)
		helpers.assert_true(ok, tostring(failure))
	end)
	helpers.it("(ergopti-hotstrings-ext) keeps a user's rolls.toml over the extension's file", function()
		local dir = user_folder()
		write(dir .. "/rolls.toml", one_entry_pack("mine", "zqx", "my roll"))
		local ok, categories = pcall(load_with_user_folder, dir)
		os.remove(dir .. "/rolls.toml")
		os.remove(dir)
		helpers.assert_true(ok, tostring(categories))
		helpers.assert_eq(categories.rolls.path, dir .. "/rolls.toml",
			"the user's copy of a category is an explicit override, extension or not")
		helpers.assert_eq(categories.rolls.count, 1, "and it is the only source of the category")
		helpers.assert_eq(categories.rolls.sections.mine.count, 1)
		helpers.assert_eq(categories.rolls.extension, { id = "ergopti", name = "Ergopti+" },
			"the category is still listed under the extension that binds it")
		helpers.assert_eq(categories.sfbsreduction.count, 31, "the other bound category still comes from the extension")
	end)

	helpers.it("(ergopti-hotstrings-ext) keeps the repeat corrections a user's magickey.toml declares", function()
		local dir = user_folder()
		write(dir .. "/magickey.toml", one_entry_pack("repeat_corrections", "zqê", "my fix"))
		local ok, categories = pcall(load_with_user_folder, dir)
		os.remove(dir .. "/magickey.toml")
		os.remove(dir)
		helpers.assert_true(ok, tostring(categories))
		local section = categories.magickey.sections.repeat_corrections
		helpers.assert_eq(categories.magickey.path, dir .. "/magickey.toml")
		helpers.assert_eq(section.count, 1, "the user's own section, not the extension's 14 on top of it")
		helpers.assert_nil(section.extension)
	end)

	helpers.it("(ergopti-hotstrings-ext) adds the extension's repeat corrections to a user's magickey.toml without them",
		function()
			local dir = user_folder()
			write(dir .. "/magickey.toml", one_entry_pack("replace", "zqk", "my key"))
			local ok, categories = pcall(load_with_user_folder, dir)
			os.remove(dir .. "/magickey.toml")
			os.remove(dir)
			helpers.assert_true(ok, tostring(categories))
			helpers.assert_eq(categories.magickey.sections.replace.count, 1)
			helpers.assert_eq(categories.magickey.sections.repeat_corrections.count, 14)
			helpers.assert_eq(categories.magickey.sections.repeat_corrections.extension,
				{ id = "ergopti", name = "Ergopti+" })
		end)
end)




helpers.describe("Ergopti extension hotstrings: explicit user source publication", function()
	helpers.it("(ergopti-user-bound-source) publishes both user replacements through the actual compiled engine", function()
		local dir = user_folder()
		write(dir .. "/distancesreduction.toml", one_entry_pack("qu", "qa", "my distance"))
		write(dir .. "/rolls.toml", one_entry_pack("mine", "zqx", "my roll"))
		local Config = helpers.load_module("hotstrings.engine.catalogue.config")
		Config._set_override_config_dir_for_test(dir)
		local engine = require("hotstrings.engine.matcher").new()
		local Choices = require("tests.support.hotstrings.choices")
		local ok, err = pcall(function()
			Choices.with_file(Config, '[hotstrings]\ngroups = { distancesreduction = true, rolls = true }\n'
				.. '[hotstrings.modules]\ndistancesreduction = { qu = true }\nrolls = { mine = true }\n', function(choice_path)
				local before = Choices.read(choice_path)
				helpers.assert_true(Config.init(engine, dir))
				local _, accepted = Config.load_all(); helpers.assert_true(accepted)
				local categories = Config.get_categories()
				for _, row in ipairs({ { "distancesreduction", "qa", "my distance" }, { "rolls", "zqx", "my roll" } }) do
					helpers.assert_eq(categories[row[1]].path, dir .. "/" .. row[1] .. ".toml")
					helpers.assert_eq(categories[row[1]].count, 1)
					engine:reset(); local result
					for char in row[2]:gmatch(".") do result = engine:on_char(char) end
					helpers.assert_not_nil(result, "the actual selected source reaches the matcher")
					helpers.assert_eq(result.group, row[1]); helpers.assert_eq(result.replacement, row[3])
				end
				helpers.assert_eq(Choices.read(choice_path), before, "source routing does not rewrite stored category choices")
			end)
		end)
		for _, name in ipairs({ "distancesreduction.toml", "rolls.toml", "hotstrings_overrides.toml", "hotstrings_overrides.toml.tmp" }) do
			os.remove(dir .. "/" .. name)
		end
		os.remove(dir)
		if not ok then error(err, 0) end
	end)
end)




helpers.describe("Ergopti extension hotstrings: no-follow user source discovery", function()
	helpers.it("(ergopti-user-bound-source) keeps a linked user copy from replacing the exact shipped category", function()
		local dir = user_folder()
		local target = os.tmpname()
		write(target, one_entry_pack("mine", "zqx", "Foreign roll"))
		local link = dir .. "/rolls.toml"
		assert(require("lfs").link(target, link, true))
		local Config = helpers.load_module("hotstrings.engine.catalogue.config")
		Config._set_override_config_dir_for_test(dir)
		local engine = require("hotstrings.engine.matcher").new()
		local Choices = require("tests.support.hotstrings.choices")
		local ok, err = pcall(function()
			Choices.with_file(Config, '[hotstrings]\ngroups = { rolls = true }\n[hotstrings.modules]\nrolls = { hc = true }\n', function(choice_path)
				local before = Choices.read(choice_path)
				helpers.assert_true(Config.init(engine, dir))
				local _, accepted = Config.load_all(); helpers.assert_true(accepted)
				local category = Config.get_categories().rolls
				helpers.assert_true(category.path:find("/layout/layouts/catalog/common/ergopti/hotstrings/rolls.toml", 1, true) ~= nil)
				-- The generated masks follow the word lists, so only the written rules are counted.
				local handle = assert(io.open(category.path, "r"))
				local _, masks = (handle:read("*a"):match("%[%[english_words%]%](\n.-)\n\n")):gsub("\n", "")
				handle:close()
				helpers.assert_eq(category.count - masks, 34)
				helpers.assert_eq(Config.personal_file_sources(), {}, "native no-follow discovery grants no descriptor for the link")
				engine:reset(); engine:on_char("h")
				local shipped = engine:on_char("c")
				helpers.assert_not_nil(shipped); helpers.assert_eq(shipped.group, "rolls"); helpers.assert_eq(shipped.replacement, "wh")
				engine:reset(); engine:on_char("z"); engine:on_char("q")
				helpers.assert_nil(engine:on_char("x"), "an excluded link never activates its payload")
				helpers.assert_eq(Choices.read(choice_path), before)
			end)
		end)
		os.remove(link); os.remove(target); os.remove(dir)
		if not ok then error(err, 0) end
	end)
end)




helpers.describe("Ergopti extension hotstrings: the Hotstrings scope", function()
	-- The scope planner writes a manifest recommendation only for a bundled
	-- category. Listing the bundled folder alone left the moved categories out,
	-- so « restore recommended » skipped their sections' delays.
	helpers.it("(ergopti-hotstrings-ext) keeps the moved categories bundled for restore and clear", function()
		local Config = helpers.load_module("hotstrings.engine.catalogue.config")
		local bundled = Config.bundled_categories()
		for _, id in ipairs({ "distancesreduction", "sfbsreduction", "rolls", "magickey" }) do
			helpers.assert_true(bundled[id] == true, id .. " is restored to its manifest recommendation")
		end
	end)
end)




helpers.describe("Ergopti suffix and native-feature relocation", function()
	helpers.it("(ergopti-suffixes-ext) loads all historical suffixes and the metadata-only replacement from the shipped binding", function()
		local expected = {
	{ "à'", "ance" }, { "àa", "aire" }, { "àc", "ction" }, { "àd", "would" },
	{ "àê", "able" }, { "àf", "iste" }, { "àg", "ought" }, { "àh", "ight" },
	{ "ài", "ying" }, { "àk", "ique" }, { "àl", "elle" }, { "àm", "isme" },
	{ "àn", "ation" }, { "àp", "ence" }, { "àq", "ique" }, { "àr", "erre" },
	{ "às", "ement" }, { "àt", "ettre" }, { "àv", "ment" }, { "àx", "ieux" },
	{ "àz", "ez-vous" }, { "à’", "ance" }, { "càd", "could" }, { "shàd", "should" },
		}
		local catalogue, discovered = load(true)
		local category = catalogue.categories.french_distancesreduction
		helpers.assert_true(category ~= nil)
		helpers.assert_eq(category.extension, { id = "ergopti", name = "Ergopti+" })
		helpers.assert_true(category.path:find("/ergopti/hotstrings/suffixes_a.toml", 1, true) ~= nil)
		helpers.assert_eq(category.count, 24)
		helpers.assert_eq(category.delay, 0.5)
		helpers.assert_eq(category.show_tooltip, false)
		helpers.assert_eq(category.sections_order, { "suffixes_a" })
		local actual = {}
		for _, row in ipairs(catalogue.mappings) do
			if row.group == "french_distancesreduction" then
				actual[#actual + 1] = { row.trigger, row.replacement }
				helpers.assert_eq(row.section, "suffixes_a")
				helpers.assert_eq(row.priority, 10)
				helpers.assert_eq(row.is_word, false)
				helpers.assert_eq(row.auto_expand, true)
				helpers.assert_eq(row.is_case_sensitive, false)
				helpers.assert_eq(row.final_result, false)
			end
		end
		helpers.assert_eq(actual, expected, "all independent historical rules retain source order")
		-- Nothing is remapped to ★ (maintainer's decision of 2026-11-22): the
		-- extension binds no replace section, only the repeat corrections.
		helpers.assert_nil(catalogue.categories.magickey.sections.replace, "no replace section ships")
		local repeats = catalogue.categories.magickey.sections.repeat_corrections
		helpers.assert_eq(repeats.extension, { id = "ergopti", name = "Ergopti+" })
		local Reader = require("core.text.engine.toml_codec.reader")
		local parsed, committed = Reader.parse(Extensions.bound_source(discovered, "magickey", "repeat_corrections"))
		helpers.assert_true(committed)
		helpers.assert_type(parsed.sections.repeat_corrections, "table")
		helpers.assert_nil(Extensions.bound_source(discovered, "magickey", "replace"), "no replace source is bound")
		local french_source = Paths.shared("hotstrings/data/catalogue/french/autocorrection.toml")
		helpers.assert_true(exists(french_source), "the common French resolver still reaches its actual source")
		local french_directory = assert(french_source:match("^(.*)/[^/]+$"))
		helpers.assert_eq(exists(french_directory .. "/distancesreduction.toml"), false,
			"the retired common suffix source cannot provide a fallback")
		local shipped = require("layouts.engine.registry.registry").shipped_extension_root()
		helpers.assert_type(shipped, "table", "the actual native resolver supplies the shipped extension")
		local shipped_suffixes = shipped.pack .. "/hotstrings/suffixes_a.toml"
		helpers.assert_true(exists(shipped_suffixes), "the production extension resolver reaches the moved physical file")
		local resolved_suffixes, resolved_committed = Reader.parse(shipped_suffixes)
		helpers.assert_true(resolved_committed)
		helpers.assert_eq(#resolved_suffixes.sections.suffixes_a.entries, Fixture.file_entries("suffixes_a"),
			"the physical resolver and bound catalogue consume the same complete suffix pack")
		local without = load(false)
		helpers.assert_nil(without.categories.french_distancesreduction)
		helpers.assert_nil(without.categories.magickey.sections.replace)
		helpers.assert_nil(without.categories.magickey.sections.repeat_corrections)
	end)
end)




helpers.describe("Single shipped source binding admission", function()
	for _, route in ipairs({ "absolute", "relative" }) do
		helpers.it("(ergopti-single-source) loads only the canonical category through its " .. route .. " route", function()
			local Config = helpers.load_module("hotstrings.engine.catalogue.config")
			local Loader = require("hotstrings.engine.loader")
			local canonical = Paths.shared("hotstrings/data/catalogue/magickey.toml")
			local selected = route == "absolute" and canonical or "../_shared/hotstrings/data/catalogue/magickey.toml"
			helpers.assert_true(Loader.same_file(selected, canonical), "the native filesystem proves the actual shipped route")
			local choices = os.tmpname()
			write(choices, '[hotstrings]\ngroups = { magickey = true }\n[hotstrings.modules.magickey]\nrepeat_corrections = false\n')
			helpers.assert_true(Config._set_config_file_for_test(choices))
			local ok, err = pcall(function()
				helpers.assert_true(Config.init(require("hotstrings.engine.matcher").new(), selected))
				local _, committed = Config.load_all()
				helpers.assert_true(committed)
				local categories, count = Config.get_categories(), 0
				for name in pairs(categories) do
					count = count + 1
					helpers.assert_eq(name, "magickey", "single logical selection admits no foreign extension category")
				end
				helpers.assert_eq(count, 1)
				helpers.assert_nil(categories.magickey.sections.replace, "no replace section ships")
				helpers.assert_eq(categories.magickey.sections.repeat_corrections.extension.id, "ergopti")
				helpers.assert_eq(categories.magickey.sections.repeat_corrections.count, 14)
				helpers.assert_eq(Config.is_section_enabled("magickey", "repeat_corrections"), false)
				-- The category's « check all » never reaches a section an extension
				-- binds and draws in its own submenu (2026-10-17); the section's own
				-- toggle still opens it.
				helpers.assert_true(Config.set_all_sections("magickey", true))
				helpers.assert_eq(Config.is_section_enabled("magickey", "repeat_corrections"), false,
					"a category selection leaves the extension-bound section to its extension")
				helpers.assert_true(Config.toggle_section("magickey", "repeat_corrections"))
				helpers.assert_eq(Config.is_section_enabled("magickey", "repeat_corrections"), true,
					"the extension-bound section opens after exact selection ACK")
				helpers.assert_eq(#Config.personal_file_sources(), 0, "a shipped source grants no personal adoption authority")
			end)
			Config._set_config_file_for_test(nil)
			os.remove(choices); os.remove(choices .. ".tmp")
			if not ok then error(err, 0) end
		end)
	end
	helpers.it("(ergopti-single-source) leaves a physically distinct user copy exact even with identical shipped bytes", function()
		local dir = user_folder()
		local copy = dir .. "/magickey.toml"
		local Loader = require("hotstrings.engine.loader")
		local canonical = Paths.shared("hotstrings/data/catalogue/magickey.toml")
		write(copy, assert(Loader.read_file(canonical)))
		local choices = os.tmpname()
		write(choices, '[hotstrings]\ngroups = { magickey = true }\n')
		local Config = helpers.load_module("hotstrings.engine.catalogue.config")
		helpers.assert_true(Config._set_config_file_for_test(choices))
		local ok, err = pcall(function()
			helpers.assert_eq(Loader.same_file(copy, canonical), false, "filenames and bytes cannot grant shipped identity")
			helpers.assert_true(Config.init({ load_mappings = function() return true end }, copy))
			local _, committed = Config.load_all(); helpers.assert_true(committed)
			local categories, count = Config.get_categories(), 0
			for name in pairs(categories) do count = count + 1; helpers.assert_eq(name, "magickey") end
			helpers.assert_eq(count, 1)
			helpers.assert_eq(categories.magickey.path, copy)
			helpers.assert_nil(categories.magickey.sections.replace, "an explicit custom fragment gains no undeclared native section")
			helpers.assert_nil(categories.magickey.sections.repeat_corrections, "foreign bound payloads cannot join an explicit custom file")
			helpers.assert_type(categories.magickey.sections.text_expansion_symbols, "table")
		end)
		Config._set_config_file_for_test(nil)
		os.remove(copy); os.remove(choices); os.remove(choices .. ".tmp"); os.remove(dir)
		if not ok then error(err, 0) end
	end)
	helpers.it("(ergopti-single-source) refuses unavailable, nonregular, placeholder and changing native identities", function()
		local Loader = require("hotstrings.engine.loader")
		local old_lfs, old_uv = package.loaded.lfs, package.loaded.luv
		local ok, err = pcall(function()
			package.loaded.lfs = {}; package.loaded.luv = {}
			helpers.assert_eq(Loader.same_file("one", "one"), false, "a matching path is not native identity evidence")
			for _, attrs in ipairs({ { mode = "directory", dev = 4, ino = 5 },
				{ mode = "file", dev = 0, ino = 0 }, { mode = "file", dev = 4 },
				{ mode = "file", dev = 4, ino = math.huge }, { mode = "file", dev = 4, ino = 1.5 },
				{ mode = "file", dev = "device", ino = "inode" } }) do
				package.loaded.lfs = { attributes = function() return attrs end }
				helpers.assert_eq(Loader.same_file("one", "two"), false)
			end
			local reads = 0
			package.loaded.lfs = { attributes = function()
				reads = reads + 1; return { mode = "file", dev = 4, ino = reads <= 2 and 5 or 6 }
			end }
			helpers.assert_eq(Loader.same_file("one", "two"), false, "a changed route loses native binding admission")
			package.loaded.lfs = {}
			package.loaded.luv = { fs_stat = function() return { type = "file", dev = 4, ino = 5 } end }
			helpers.assert_true(Loader.same_file("one", "two"), "the alternate native metadata backend follows the same strict policy")
		end)
		package.loaded.lfs, package.loaded.luv = old_lfs, old_uv
		if not ok then error(err, 0) end
	end)
end)




helpers.describe("Offline shipped hotstring binding root", function()
	helpers.it("(ergopti-offline-root) resolves the real shipped pack without updater, network or installed records", function()
		with_offline_shipped_probe(function(Registry, observed)
			local root = Registry.shipped_extension_root()
			helpers.assert_type(root, "table")
			helpers.assert_true(exists(root.pack .. "/manifest.toml"))
			helpers.assert_true(exists(root.pack .. "/hotstrings/repeatcorrections.toml"))
			helpers.assert_eq(exists(root.pack .. "/hotstrings/magickeyreplace.toml"), false, "no replace source ships")
			helpers.assert_eq(observed.updater, 0); helpers.assert_eq(observed.network, 0)
			helpers.assert_eq(#observed.reads, 2, "offline resolution reads only its two actual defaults")
			helpers.assert_eq(observed.reads[1], Paths.shared("layouts/data/defaults.json"))
			helpers.assert_eq(observed.reads[2], Paths.shared("updater/data/defaults.json"))
		end)
	end)
	for _, source in ipairs({ "layouts/data/defaults.json", "updater/data/defaults.json" }) do
		helpers.it("(ergopti-offline-root) refuses unavailable " .. source .. " without guessing a shipped location", function()
			with_offline_shipped_probe(function(Registry, observed)
				observed.refuse = source
				local ok, err = pcall(Registry.shipped_extension_root)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("is unreadable", 1, true) ~= nil)
				helpers.assert_eq(observed.updater, 0); helpers.assert_eq(observed.network, 0)
			end)
		end)
	end
end)




helpers.describe("Closed exact identity joins for shipped hotstring selection", function()
	for ordinal = 1, 4 do
		for _, shape in ipairs({ "false", "nil", "throw" }) do
			for _, close_ordinal in ipairs({ 1, 2 }) do
				local fixed_ordinal, fixed_shape, fixed_close = ordinal, shape, close_ordinal
				helpers.it("(exact-loader) refuses stat reentry debt at read " .. ordinal .. " close " .. close_ordinal .. " " .. shape, function()
					local reads, nested = 0, nil
					with_exact_loader_ports(function(Loader, native)
						local close = native.fs_close
						local closes = 0
						native.fs_close = function(fd)
							closes = closes + 1
							local result = close(fd)
							if closes == fixed_close then
								if fixed_shape == "throw" then error("independent ambiguous close") end
								if fixed_shape == "false" then return false end
								return nil
							end
							return result
						end
						package.loaded.lfs.attributes = function(path)
							if path == "/inner-left" or path == "/inner-right" then
								return { mode = "file", dev = 11, ino = -1 }
							end
							reads = reads + 1
							if reads == fixed_ordinal then nested = Loader.same_file("/inner-left", "/inner-right") end
							return { mode = "file", dev = 11, ino = 100 }
						end
					end, function(Loader, _, state, owners)
						helpers.assert_eq(Loader.same_file("outer-left", "outer-right"), false,
							"an outer legacy ACK cannot bypass a nested uncertain native close")
						helpers.assert_eq(nested, false)
						helpers.assert_eq(reads, fixed_ordinal, "no later external stat follows retained debt")
						helpers.assert_eq(#owners, 1)
						helpers.assert_eq(owners[1]:is_settled(), false)
						helpers.assert_eq(#state.opens, 2)
						helpers.assert_eq(#state.closes, 2)
						helpers.assert_true(state.closes[1] ~= state.closes[2], "the ambiguous descriptor is never closed twice")
						helpers.assert_eq(Loader.same_file("outer-left", "outer-right"), false)
						helpers.assert_eq(#state.opens, 2)
						helpers.assert_eq(#state.closes, 2)
						helpers.assert_eq(reads, fixed_ordinal)
					end)
				end)
			end
		end
	end
	for ordinal = 1, 4 do
		local fixed_ordinal = ordinal
		helpers.it("(exact-loader) permits a fully closed nested observation at original stat ordinal " .. ordinal .. " without losing the four reads", function()
			local reads, nested = 0, nil
			with_exact_loader_ports(function(Loader)
				package.loaded.lfs.attributes = function(path)
					if path == "/inner-left" or path == "/inner-right" then return { mode = "file", dev = 11, ino = -1 } end
					reads = reads + 1
					if reads == fixed_ordinal then nested = Loader.same_file("/inner-left", "/inner-right") end
					return { mode = "file", dev = 11, ino = 100 }
				end
			end, function(Loader, _, state, owners)
				helpers.assert_true(Loader.same_file("outer-left", "outer-right"))
				helpers.assert_true(nested)
				helpers.assert_eq(reads, 4)
				helpers.assert_eq(#owners, 4)
				helpers.assert_eq(#state.opens, 8)
				helpers.assert_eq(#state.closes, 8)
				for _, owner in ipairs(owners) do helpers.assert_true(owner:is_settled()) end
			end)
		end)
	end
	helpers.it("(exact-loader) rejoins debt after an original metadata scalar getter", function()
		local reads, nested = 0, nil
		with_exact_loader_ports(function(Loader, native)
			local close = native.fs_close
			native.fs_close = function(fd) close(fd); return false end
			package.loaded.lfs.attributes = function(path)
				if path == "/inner-left" or path == "/inner-right" then return { mode = "file", dev = 11, ino = -1 } end
				reads = reads + 1
				return setmetatable({ mode = "file", ino = 100 }, { __index = function(_, key)
					if key == "dev" then nested = Loader.same_file("/inner-left", "/inner-right"); return 11 end
				end })
			end
		end, function(Loader, _, state, owners)
			helpers.assert_eq(Loader.same_file("outer-left", "outer-right"), false)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(reads, 1)
			helpers.assert_eq(owners[1]:is_settled(), false)
			helpers.assert_eq(#state.opens, 2)
		end)
	end)
	helpers.it("(exact-loader) keeps adjacent unsigned inode witnesses distinct despite one unsafe numeric stat", function()
		with_exact_loader_ports(function(_, native, state)
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = -1 } end
			local read = native.fs_read
			native.fs_read = function(fd, bound, offset)
				local bytes = read(fd, bound, offset)
				local descriptor = state.descriptors[fd]
				local subject = tonumber(descriptor.path:match("/fdinfo/(%d+)$"))
				if offset == 0 and state.descriptors[subject].path == "/different" then
					return "pos:\t0\nflags:\t0104000\nmnt_id:\t91\nino:\t9223372036855917342\n"
				end
				return bytes
			end
		end, function(Loader, _, state, owners)
			helpers.assert_eq(Loader.same_file("/first", "/different"), false)
			helpers.assert_eq(#owners, 2)
			helpers.assert_eq(#state.opens, 4)
			helpers.assert_eq(#state.closes, 4)
			for _, owner in ipairs(owners) do helpers.assert_true(owner:is_settled()) end
		end)
	end)
	helpers.it("(exact-loader) refuses replacement between independently repeated exact observations", function()
		with_exact_loader_ports(function(_, native)
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = -1 } end
			local fstat, calls = native.fs_fstat, 0
			native.fs_fstat = function(fd)
				local result = fstat(fd); calls = calls + 1
				if calls >= 3 then result.size = 72 end
				return result
			end
		end, function(Loader, _, state, owners)
			helpers.assert_eq(Loader.same_file("/same-left", "/same-right"), false)
			helpers.assert_eq(#owners, 3)
			helpers.assert_eq(#state.opens, #state.closes)
		end)
	end)
	helpers.it("(exact-loader) seals an empty old constructor without inventing debt", function()
		with_exact_loader_ports(function(_, _, _, _, Exact)
			local current_new = Exact.new
			Exact.new = function(...)
				local owner = current_new(...); owner.observe_regular = nil; return owner
			end
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = -1 } end
		end, function(Loader, _, state, owners)
			helpers.assert_eq(Loader.same_file("/first", "/second"), false)
			helpers.assert_true(owners[1]:is_settled())
			helpers.assert_eq(#state.opens, 0)
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = 100 } end
			helpers.assert_true(Loader.same_file("safe-left", "safe-right"))
		end)
	end)
	helpers.it("(exact-loader) refuses a constructor throw without assuming an acquired descriptor", function()
		with_exact_loader_ports(function(_, _, _, _, Exact)
			Exact.new = function() error("independent pure constructor refusal") end
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = -1 } end
		end, function(Loader, _, state, owners)
			helpers.assert_eq(Loader.same_file("/first", "/second"), false)
			helpers.assert_eq(#owners, 0)
			helpers.assert_eq(#state.opens, 0)
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = 100 } end
			helpers.assert_true(Loader.same_file("safe-left", "safe-right"))
		end)
	end)
	for changed_at = 2, 4 do
		local fixed = changed_at
		helpers.it("(exact-loader) preserves original legacy short circuit at changed stat " .. changed_at, function()
			local reads = 0
			with_exact_loader_ports(function()
				package.loaded.lfs.attributes = function()
					reads = reads + 1
					return { mode = "file", dev = 11, ino = reads >= fixed and 101 or 100 }
				end
			end, function(Loader, _, state, owners)
				helpers.assert_eq(Loader.same_file("left", "right"), false)
				helpers.assert_eq(reads, fixed)
				helpers.assert_eq(#state.opens, 0)
				helpers.assert_eq(#owners, 0)
			end)
		end)
	end
	helpers.it("(exact-loader) refuses an exact zero inode without retaining nonexistent close debt", function()
		with_exact_loader_ports(function(_, native)
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = -1 } end
			local read = native.fs_read
			native.fs_read = function(fd, bound, offset)
				local result = read(fd, bound, offset)
				if offset == 0 then return "pos:\t0\nino:\t0\n" end
				return result
			end
		end, function(Loader, _, state, owners)
			helpers.assert_eq(Loader.same_file("/left", "/right"), false)
			helpers.assert_true(owners[1]:is_settled())
			helpers.assert_eq(#state.opens, 2)
			helpers.assert_eq(#state.closes, 2)
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = 100 } end
			helpers.assert_true(Loader.same_file("safe-left", "safe-right"))
		end)
	end)
	helpers.it("(exact-loader) refuses unavailable native flags before descriptor acquisition", function()
		with_exact_loader_ports(function(_, native)
			native.constants = nil
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = -1 } end
		end, function(Loader, _, state, owners)
			helpers.assert_eq(Loader.same_file("/left", "/right"), false)
			helpers.assert_true(owners[1]:is_settled())
			helpers.assert_eq(#state.opens, 0)
			package.loaded.lfs.attributes = function() return { mode = "file", dev = 11, ino = 100 } end
			helpers.assert_true(Loader.same_file("safe-left", "safe-right"))
		end)
	end)
	for _, vector in ipairs({ { mode = "file", dev = 11, ino = 0 / 0 }, { mode = "file", dev = 0 / 0, ino = 100 },
		{ mode = "file", dev = math.huge, ino = 100 }, { mode = "file", dev = -1, ino = 100 },
		{ mode = "file", dev = 11, ino = 0 }, { mode = "file", dev = 11, ino = -math.huge },
		{ mode = "file", dev = 11, ino = 1.5 } }) do
		local fixed = vector
		helpers.it("(exact-loader) refuses a malformed legacy scalar without consulting an exact owner", function()
			with_exact_loader_ports(function() package.loaded.lfs.attributes = function() return fixed end end,
				function(Loader, _, state, owners)
					helpers.assert_eq(Loader.same_file("left", "right"), false)
					helpers.assert_eq(#owners, 0)
					helpers.assert_eq(#state.opens, 0)
				end)
		end)
	end
end)

