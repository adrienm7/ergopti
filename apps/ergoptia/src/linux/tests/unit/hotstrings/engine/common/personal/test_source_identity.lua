--- tests/unit/hotstrings/engine/common/personal/test_source_identity.lua

--- Which files are hotstring sources, how a personal file is identified and in
--- which application the user's own hotstrings keep running.
local helpers = require("tests.helpers")
local Files = require("hotstrings.engine.catalogue.personal_files")
local Catalogue = require("hotstrings.engine.catalogue.files")
local Scope = require("hotstrings.engine.catalogue.app_scope")

helpers.describe("common personal file identity", function()
	helpers.it("encodes the actual filename components", function()
		local descriptor = Files.describe({ "a", "b.TOML" })
		helpers.assert_eq(descriptor, { id = "personal-file:61:622e544f4d4c", components = { "a", "b.TOML" },
			label = "a / b" })
		helpers.assert_eq(Files.components(descriptor.id), { "a", "b.TOML" })
		descriptor.components[1] = "changed"
		helpers.assert_eq(Files.describe({ "a", "b.TOML" }).components[1], "a")
		helpers.assert_eq(Files.copy(Files.describe({ "é.toml" })).label, "é")
	end)

	helpers.it("refuses traversal, separators and non-TOML components", function()
		for _, components in ipairs({ {}, "a.toml", { "" }, { ".", "a.toml" }, { "..", "a.toml" }, { "a/b.toml" },
			{ "a\0.toml" }, { 1 }, { "a.txt" }, { "\255.toml" }, { "a.toml", x = "b" }, { [1.5] = "a.toml" },
			{ [2] = "a.toml" } }) do
			helpers.assert_throws(function() Files.describe(components) end)
		end
	end)

	helpers.it("decodes only the canonical identity", function()
		local hex = "612e746f6d6c"
		for _, id in ipairs({ 1, "other:" .. hex, "personal-file:", "personal-file::" .. hex,
			"personal-file:" .. hex .. ":", "personal-file:61::" .. hex, "personal-file:612", "personal-file:6X",
			"personal-file:612E746F6D6C", "personal-file:2e2e:" .. hex, "personal-file:61" }) do
			helpers.assert_nil(Files.components(id), tostring(id))
		end
	end)

	helpers.it("accepts only an untouched three-field descriptor", function()
		local good = Files.describe({ "a.toml" })
		helpers.assert_eq(Files.is_descriptor(good), true)
		for _, change in ipairs({ { "id", "personal-file:00" }, { "label", "b" }, { "extra", 1 },
			{ "components", { "b.toml" } }, { "label", nil } }) do
			local bad = Files.describe({ "a.toml" })
			bad[change[1]] = change[2]
			helpers.assert_eq(Files.is_descriptor(bad), false, change[1])
		end
		helpers.assert_eq(Files.is_descriptor("a"), false)
		helpers.assert_throws(function() Files.copy({}) end)
	end)

	helpers.it("enables only an exact canonical preference path by default", function()
		local id = Files.describe({ "a.toml" }).id
		helpers.assert_eq(Files.preference_default('hotstrings.groups."' .. id .. '"'), true)
		helpers.assert_eq(Files.preference_default('hotstrings.modules."' .. id .. '".s'), true)
		for _, path in ipairs({ 'other.groups."' .. id .. '"', 'hotstrings.other."' .. id .. '"',
			'hotstrings.groups."' .. id .. '".s', 'hotstrings.modules."' .. id .. '"', "hotstrings.groups.rolls",
			"hotstrings.modules.rolls.s", 'hotstrings.modules."' .. id .. '".""', "hotstrings..x" }) do
			helpers.assert_nil(Files.preference_default(path), path)
		end
		helpers.assert_eq({ Files.additional_default_enabled, Files.additional_priority_tier,
			Files.additional_default_delay_seconds, Files.additional_scan_max_depth }, { true, "package", 0, 16 })
	end)

	helpers.it("recognises a writer backup", function()
		for name, expected in pairs({ ["a.backup-2026-01.toml"] = true, ["d/A.BACKUP-1.TOML"] = true,
			["a.backup-x.backup-2.toml"] = true, [".backup-1.toml"] = false, ["a.backup-.toml"] = false,
			["a.backup-1a.toml"] = false, ["a.backup-1.txt"] = false, ["a.toml"] = false, [".toml"] = false,
			["a.backup-1/b.toml"] = false }) do
			helpers.assert_eq(Files.is_backup(name), expected, name)
		end
		helpers.assert_eq(Files.is_backup(1), false)
	end)
end)

helpers.describe("common catalogue files and application scope", function()
	helpers.it("loads category files, never the metadata beside them", function()
		for name, expected in pairs({ ["a.toml"] = true, ["_d/a.toml"] = true, ["_index.toml"] = false,
			["defaults.toml"] = false, ["layers.toml"] = false, ["wrap_symbols.toml"] = false,
			["a.backup-1.toml"] = false, ["a.txt"] = false, ["a.toml/"] = false }) do
			helpers.assert_eq(Catalogue.is_category_file(name), expected, name)
		end
		helpers.assert_eq({ Catalogue.is_category_file(""), Catalogue.is_category_file(nil) }, { false, false })
		helpers.assert_eq(Catalogue.PERSONAL_CATEGORY, "personal")
	end)

	helpers.it("silences everything, keeps the user's own, or runs all", function()
		helpers.assert_eq(Scope.scope({ "Term" }, { "term" }, "linux", "term"), "none")
		helpers.assert_eq(Scope.scope({ "x" }, { "term" }, "linux", "term"), "personal")
		helpers.assert_eq(Scope.scope(nil, nil, "linux", "term"), "all")
		for _, case in ipairs({ { "all", false, true }, { "personal", true, true }, { "personal", false, false },
			{ "personal", "yes", false }, { "none", true, false } }) do
			helpers.assert_eq(Scope.runs(case[1], case[2]), case[3], case[1])
		end
	end)

	helpers.it("knows the user's own groups, entries and rules", function()
		local file = Files.describe({ "a.toml" }).id
		for _, group in ipairs({ "personal", "custom", "personal_hotstrings", "personal_ext_work", file }) do
			helpers.assert_eq(Scope.is_personal_group(group), true, group)
		end
		for _, group in ipairs({ "rolls", "personal_extra", "xpersonal_ext_", false }) do
			helpers.assert_eq(Scope.is_personal_group(group or nil), false)
		end
		helpers.assert_eq(Scope.is_personal({ group = "rolls", personal_source = {} }), true)
		helpers.assert_eq(Scope.is_personal({ group = "rolls", is_private = true }), true)
		helpers.assert_eq(Scope.is_personal({ group = "rolls", is_private = "yes" }), false)
		helpers.assert_eq(Scope.is_personal({ group = "custom" }), true)
		local section = require("hotstrings.engine.personal_info.tags").SECTION
		helpers.assert_eq({ Scope.is_personal_rule(section), Scope.is_personal_rule("dates") }, { true, false })
	end)
end)
