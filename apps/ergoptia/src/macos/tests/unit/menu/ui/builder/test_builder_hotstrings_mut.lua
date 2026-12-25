--- tests/unit/menu/ui/builder/test_builder_hotstrings_mut.lua

--- ==============================================================================
--- MODULE: Menu Builder Hotstrings Submenu
--- DESCRIPTION:
--- States what the Hotstrings row is made of: which categories each filter
--- admits, the language and extension submenus with their counts, the commands,
--- the providers of the declared rows and the live status watch.
--- ==============================================================================

local helpers = require("tests.helpers")

local with_builder = require("tests.support.menu.builder_world_mut").with_builder

local Shared = require("tests.support.menu.builder_hotstrings_world_mut")
local LOG = Shared.LOG
local hotstrings = Shared.hotstrings
local build = Shared.build

--- A pack binding whole categories, or one of their sections.
local function pack(id, categories, sections)
	local files = {}
	for index, category in ipairs(categories) do
		files[index] = { binding = { category = category, sections = sections } }
	end
	return { id = id, name = id .. " name", bound_files = files }
end





-- ====================================
-- ====================================
-- ======= 1/ Extension Content =======
-- ====================================
-- ====================================

helpers.describe("menu builder: the categories an extension binds", function()
	helpers.it("answers the loaded whole categories in the manifest's order", function()
		with_builder(function(f)
			f.root.hotstring_groups = { standard = { "alpha", "beta" } }
			local by_extension, groups = f.builder.bound_groups({
				hotfiles = { "beta.toml", "alpha.toml", "gamma.toml" },
				get_group_name = function(file) return (file:gsub("%.toml$", "")) end,
				extension_packs = { pack("one", { "beta", "alpha", "absent" }), pack("two", { "gamma" }, { "part" }),
					{ id = "three", name = "three name" } },
			})
			helpers.assert_eq(by_extension, { one = { name = "one name", groups = { "alpha", "beta" } } })
			helpers.assert_eq(groups, { alpha = true, beta = true })
			f.root = nil
			by_extension = f.builder.bound_groups({ hotfiles = { "beta", "alpha" }, extension_packs = { pack("one", { "beta", "alpha" }) } })
			helpers.assert_eq(by_extension.one.groups, { "beta", "alpha" }, "without a manifest the given order stays")
			helpers.assert_eq({ f.builder.bound_groups({ hotfiles = "text", extension_packs = "text" }) }, { {}, {} })
		end)
	end)

	helpers.it("lists each extension that supplies a category, a pack or a section, with its total", function()
		with_builder(function(f)
			local counts = { group_counts = { alpha = 5, beta = 7, unbound = 100 },
				ext_details = { { id = "one", total = 20, groups = { "ext:one:x" } }, { id = "pack", total = 3, groups = { "ext:pack:y" } } } }
			local ctx = { extension_packs = { { id = "one", name = "One" }, { id = "pack", name = "Pack" },
				{ id = "part", name = "Part" }, { id = "empty", name = "Empty" }, { id = "bound", name = "Bound" } } }
			helpers.assert_eq(f.builder.extension_menus(ctx, counts, { one = { groups = { "alpha", "beta" } },
				bound = { groups = { "uncounted" } } }, { part = { "section" } }), {
				{ id = "one", name = "One", groups = { "alpha", "beta", "ext:one:x" }, sections = {}, total = 32 },
				{ id = "pack", name = "Pack", groups = { "ext:pack:y" }, sections = {}, total = 3 },
				{ id = "part", name = "Part", groups = {}, sections = { "section" }, total = 0 },
				{ id = "bound", name = "Bound", groups = { "uncounted" }, sections = {}, total = 0 },
			})
			helpers.assert_eq(f.builder.extension_menus({ extension_packs = { { id = "b", name = "B" } } }, { ext_details = {} },
				{ b = { groups = { "alpha" } } }), { { id = "b", name = "B", groups = { "alpha" }, sections = {}, total = 0 } })
			helpers.assert_eq(f.builder.extension_menus({ extension_packs = "text" }, { ext_details = {} }, {}), {})
		end)
	end)
end)

helpers.describe("menu builder: the categories an extension binds", function()
	helpers.it("draws each extension's submenu, one category at a time, with its count", function()
		with_builder(function(f)
			f.texts["menu.extensions.hotstrings_of"] = "Hotstrings %s"
			f.ctx.hotfiles = { "alpha", "beta" }
			f.ctx.extension_packs = { pack("one", { "beta", "alpha" }), { id = "part", name = "Part" } }
			f.counts.group_counts = { alpha = 5, beta = 7 }
			local bulk = {}
			hotstrings(f, {
				bound_sections = function(ctx)
					helpers.assert_true(rawequal(ctx, f.ctx))
					return { one = { "s1" }, part = { "s2" } }
				end,
				build_extension_bulk_actions = function(ctx, groups, sections)
					helpers.assert_true(rawequal(ctx, f.ctx))
					bulk[#bulk + 1] = { groups, sections }
					return { "bulk" }
				end,
				build_bound_section_rows = function(ctx, sections)
					helpers.assert_true(rawequal(ctx, f.ctx))
					return { "row of " .. sections[1] }, 2
				end,
			})
			local _, built = build(f)
			helpers.assert_eq(f.counted.bound, { alpha = true, beta = true })
			helpers.assert_true(rawequal(f.counted.ctx, f.ctx))
			helpers.assert_eq({ f.filters[2], f.filters[3] }, { { beta = true }, { alpha = true } })
			helpers.assert_eq(bulk, { { { "beta", "alpha" }, { "s1" } }, { {}, { "s2" } } })
			local boundary = { { template = "hotstrings_parameter_boundary", commands = {}, getters = {}, children = {} } }
			--- One extension's rendered content.
			local function content(rows, between, tail)
				return { { template = "hotstring_extension_content_frame", commands = {}, getters = {}, children = {
					extension_bulk_head = { "bulk" }, extension_pack_rows = rows, extension_bound_boundary = between,
					extension_bound_tail = tail } } }
			end
			helpers.assert_eq(built.providers.hotstring_extensions(), {
				{ label = "Hotstrings one name (#14)",
					items = content({ { label = "rows of beta" }, { label = "rows of alpha" } }, boundary, { "row of s1" }) },
				{ label = "Hotstrings Part (#2)", items = content({}, {}, { "row of s2" }) },
			})
			local lines = table.concat(f.take(), "\n")
			helpers.assert_contains(lines, "debug " .. LOG .. "Built manifest row 'hotstring_extensions' (2 extension(s)).")
		end)
	end)

	helpers.it("leaves out an extension it has no bulk row or frame for, and sections nothing builds", function()
		with_builder(function(f)
			f.texts["menu.extensions.hotstrings_of"] = "Hotstrings %s"
			f.ctx.hotfiles, f.ctx.extension_packs = { "alpha" }, { pack("one", { "alpha" }) }
			hotstrings(f)
			local _, built = build(f)
			helpers.assert_eq(built.providers.hotstring_extensions(), {}, "no bulk builder")
			f.mods.hotstrings.build_extension_bulk_actions = function() return "text" end
			_, built = build(f)
			helpers.assert_eq(built.providers.hotstring_extensions(), {})
			f.mods.hotstrings.build_extension_bulk_actions = function() return {} end
			f.mods.hotstrings.bound_sections = function() return { one = { "s1" } } end
			_, built = build(f)
			local rows = built.providers.hotstring_extensions()
			helpers.assert_eq(rows[1].label, "Hotstrings one name (#0)")
			helpers.assert_eq(rows[1].items[1].children.extension_bound_tail, {})
			helpers.assert_eq(rows[1].items[1].children.extension_bound_boundary, {})
			f.mods.hotstrings.build_bound_section_rows = function() return { "one section" }, 1 end
			_, built = build(f)
			helpers.assert_eq(built.providers.hotstring_extensions()[1].items[1].children.extension_bound_boundary[1].template,
				"hotstrings_parameter_boundary", "one category and one section are two parts")
			f.mods.hotstrings.bound_sections = nil
			f.mods.hotstrings.build_bound_section_rows = function() error("no section to build", 0) end
			_, built = build(f)
			helpers.assert_eq(#built.providers.hotstring_extensions(), 1)
			f.refused.hotstring_extension_content_frame = true
			_, built = build(f)
			helpers.assert_eq(built.providers.hotstring_extensions(), {})
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Categories =======
-- =============================
-- =============================

helpers.describe("menu builder: the common categories", function()
	helpers.it("admits the bundled neutral categories alone", function()
		with_builder(function(f)
			f.index = { languages = { order = { "french" }, french = { locale = "fr", categories_order = { "rolls" } } } }
			local personal = require("hotstrings.engine.catalogue.personal_files").describe({ "mine.toml" }).id
			f.ctx.get_group_name = function(file) return (file:gsub("%.toml$", "")) end
			f.ctx.extension_packs = { pack("one", { "bound" }) }
			f.ctx.hotfiles = { "magic.toml", "custom", "personal", "personal_ext_a", "personal_extra", personal, "french_rolls",
				"ext:one:x", "bound" }
			hotstrings(f)
			local _, built = build(f)
			helpers.assert_eq(f.filters[1], { magic = true, personal_extra = true })
			helpers.assert_eq(built.providers.hotstring_categories_standard(), { { label = "rows of magic+personal_extra" } })
			f.ctx.get_group_name, f.ctx.hotfiles = nil, { "plain" }
			f.filters = {}
			build(f)
			helpers.assert_eq(f.filters[1], { plain = true })
			for _, files in ipairs({ 5, false }) do
				f.ctx.hotfiles, f.filters = files or nil, {}
				build(f)
				helpers.assert_eq(f.filters[1], {})
			end
		end)
	end)

	helpers.it("takes a list, a single row or nothing from the category builder", function()
		for _, case in ipairs({
			{ answer = { "A", "B" }, rows = { "A", "B" } }, { answer = { label = "one" }, rows = { { label = "one" } } },
			{ answer = {}, rows = {} }, { answer = "text", rows = {} },
		}) do
			with_builder(function(f)
				hotstrings(f)
				f.groups = function() return case.answer end
				local _, built = build(f)
				helpers.assert_eq(built.providers.hotstring_categories_standard(), case.rows)
			end)
		end
		with_builder(function(f)
			hotstrings(f)
			f.groups = function() error("broken", 0) end
			local _, built = build(f)
			helpers.assert_eq(built.providers.hotstring_categories_standard(), {})
			helpers.assert_contains(table.concat(f.take(), "\n"),
				"error " .. LOG .. "Build error for \"hotstrings.build_groups\": broken")
			f.mods.hotstrings.build_groups = nil
			_, built = build(f)
			helpers.assert_eq(table.concat(f.take(), "\n"):find("Build error", 1, true), nil, "an absent builder is no failure")
			helpers.assert_eq(built.providers.hotstring_categories_standard(), {})
		end)
	end)
end)

helpers.describe("menu builder: the common categories", function()
	helpers.it("draws one submenu per language with its bulk rows, categories and total", function()
		with_builder(function(f)
			f.index = { languages = { order = { "french", "german" }, french = { locale = "fr", categories_order = { "a", "b" } },
				german = { locale = "de", categories_order = { "a" } } } }
			f.counts.group_counts = { french_a = 5, french_b = 6 }
			hotstrings(f, { build_language_bulk_actions = function(ctx, names)
				helpers.assert_true(rawequal(ctx, f.ctx))
				return { "bulk " .. table.concat(names, "+") }
			end })
			local _, built = build(f)
			--- One language's rendered parent.
			local function language(name, count, bulk, rows)
				return { template = "hotstring_language_parent_lua", commands = {},
					getters = { hotstring_language_name = name, hotstring_language_count = count },
					children = { hotstring_language_children = { { template = "hotstring_language_frame", commands = {}, getters = {},
						children = { hotstring_language_switch = bulk, hotstring_language_categories = rows } } } } }
			end
			helpers.assert_eq(built.providers.hotstring_languages(), {
				language("FR Français", "#11", { "bulk french_a+french_b" }, { { label = "rows of french_a+french_b" } }),
				language("DE Deutsch", "#0", { "bulk german_a" }, { { label = "rows of german_a" } }),
			})
			helpers.assert_eq(f.filters[2], { french_a = true, french_b = true })
			f.mods.hotstrings.build_language_bulk_actions, f.counts.group_counts = nil, nil
			_, built = build(f)
			helpers.assert_eq(built.providers.hotstring_languages()[1], language("FR Français", "#0", {},
				{ { label = "rows of french_a+french_b" } }))
			f.mods.hotstrings.build_language_bulk_actions = function() end
			_, built = build(f)
			helpers.assert_eq(built.providers.hotstring_languages()[2].children.hotstring_language_children[1].children
				.hotstring_language_switch, {})
			for _, key in ipairs({ "hotstring_language_frame", "hotstring_language_parent_lua" }) do
				f.refused = { [key] = true }
				_, built = build(f)
				helpers.assert_eq(built.providers.hotstring_languages(), {})
			end
		end)
	end)

	helpers.it("reads the shared index once and raises when it cannot", function()
		with_builder(function(f)
			hotstrings(f)
			build(f)
			local reads = {}
			for _, line in ipairs(f.take()) do if line:find("index") or line == "close" then reads[#reads + 1] = line end end
			helpers.assert_eq(reads, { "open /shared/hotstrings/data/catalogue/_index.toml r", "close", "decode index *a" })
			build(f)
			helpers.assert_eq(table.concat(f.take(), "\n"):find("_index", 1, true), nil)
		end)
		with_builder(function(f)
			hotstrings(f)
			f.no_index = true
			local ok, err = pcall(build, f)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err),
				"[builder] hotstring index is unreadable: /shared/hotstrings/data/catalogue/_index.toml")
		end)
	end)
end)
