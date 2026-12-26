--- tests/unit/hotstrings/ui/menu/entries/test_counter.lua

--- ==============================================================================
--- MODULE: Hotstring Counts
--- DESCRIPTION:
--- The numbers the hotstring menu shows: which entries are counted as common,
--- layout-specific, personal or extension ones, and that only what is switched on counts.
--- ==============================================================================

local helpers = require("tests.helpers")

local function count(ctx, layout_groups)
	helpers.load_with_stubs("core.logger.engine.logger")
	return require("hotstrings.ui.menu.counter").count_all(ctx, layout_groups or {})
end

local function section(name, entries) return { name = name, count = entries } end

-- A registry where `off` lists the switched-off groups and "group/section" pairs.
local function registry(groups, off)
	off = off or {}
	return {
		get_sections = function(name) return groups[name] end,
		is_group_enabled = function(name) return not off[name] end,
		is_section_enabled = function(group, name) return not off[group .. "/" .. name] end,
	}
end

local function context(groups, off, files)
	return { keymap = registry(groups, off), hotfiles = files, get_group_name = function(file) return file end }
end

-- A separator, a module placeholder and a countless section carry no entry.
local NOISE = { "not a section", { name = "-", count = 500 }, { name = "info", is_module_placeholder = true, count = 500 },
	{ name = "unknown" } }

local function with_noise(...)
	local sections = { ... }
	for _, row in ipairs(NOISE) do sections[#sections + 1] = row end
	return sections
end

helpers.describe("common and layout-specific counts", function()
	local groups = { autocorrection = with_noise(section("a", 3), section("b", "4")),
		magic_key = { section("c", 10) }, rolls = { section("d", 100) } }
	local files = { "autocorrection", "magic_key", "rolls" }

	helpers.it("splits the entries by the layout set, whatever its spelling", function()
		local result = count(context(groups, nil, files), { magickey = true, rolls = true })
		helpers.assert_eq({ result.common, result.ergopti, result.grand }, { 7, 110, 117 })
		helpers.assert_eq({ result.has_common, result.has_ergopti, result.has_grand }, { true, true, true })
		helpers.assert_eq(result.group_counts.autocorrection, 7)
		helpers.assert_eq(result.group_counts.magic_key, 10)
		helpers.assert_eq({ result.personal, result.ext }, { 0, 0 })
		helpers.assert_eq({ result.has_personal, result.has_ext }, { false, false })
		helpers.assert_eq(result.ext_details, {})
	end)

	helpers.it("counts nothing for what is switched off", function()
		local result = count(context(groups, { ["autocorrection/a"] = true, magic_key = true }, files),
			{ magic_key = true })
		helpers.assert_eq({ result.common, result.ergopti }, { 104, 0 })
		helpers.assert_eq(result.has_ergopti, false)
		helpers.assert_eq(result.group_counts.magic_key, 0)
		helpers.assert_eq(result.group_counts.autocorrection, 4)
	end)

	helpers.it("counts everything for an engine that reports no switch", function()
		local ctx = context(groups, nil, files)
		ctx.keymap.is_group_enabled, ctx.keymap.is_section_enabled = nil, nil
		helpers.assert_eq(count(ctx).grand, 117)
	end)

	helpers.it("names a group by its file when the menu gives no resolver", function()
		local ctx = context(groups, nil, files)
		ctx.get_group_name = nil
		helpers.assert_eq(count(ctx).common, 117)
	end)

	helpers.it("counts nothing before the engine or the catalogue is there", function()
		for _, ctx in ipairs({ {}, { hotfiles = files }, { keymap = {}, hotfiles = files },
			{ keymap = registry(groups), hotfiles = "autocorrection" } }) do
			local result = count(ctx)
			helpers.assert_eq({ result.grand, result.has_grand, result.has_common }, { 0, false, false })
		end
		helpers.assert_eq(count(nil).grand, 0)
	end)

	helpers.it("leaves a group the registry does not know at zero", function()
		local result = count(context({}, nil, { "ghost" }))
		helpers.assert_eq(result.group_counts.ghost, 0)
		helpers.assert_eq(result.has_common, false)
	end)
end)

helpers.describe("personal counts", function()
	local groups = { personal = with_noise(section("a", 1)), custom = { section("b", "20") },
		personal_ext_work = { section("c", 300) }, autocorrection = { section("d", 4000) } }
	local files = { "personal", "personal_ext_work", "autocorrection" }

	helpers.it("adds the personal file, the custom group and the personal extensions", function()
		local result = count(context(groups, nil, files))
		helpers.assert_eq({ result.personal, result.common, result.grand }, { 321, 4000, 4321 })
		helpers.assert_eq(result.has_personal, true)
		helpers.assert_eq(result.group_counts.personal, 1)
		helpers.assert_eq(result.group_counts.custom, 20)
		helpers.assert_eq(result.group_counts.personal_ext_work, 300)
	end)

	helpers.it("drops what is switched off", function()
		local result = count(context(groups, { custom = true, ["personal_ext_work/c"] = true }, files))
		helpers.assert_eq({ result.personal, result.grand }, { 1, 4001 })
		helpers.assert_eq(result.group_counts.custom, 0)
	end)

	helpers.it("still counts personal entries without any catalogue file", function()
		local ctx = context(groups, nil, nil)
		ctx.keymap.is_group_enabled, ctx.keymap.is_section_enabled = nil, nil
		local result = count(ctx)
		helpers.assert_eq({ result.personal, result.grand, result.has_grand }, { 21, 21, true })
	end)

	helpers.it("reads a personal extension by its file without a resolver", function()
		local ctx = context(groups, nil, files)
		ctx.get_group_name = nil
		helpers.assert_eq(count(ctx).personal, 321)
	end)
end)

helpers.describe("extension counts", function()
	local Extensions = require("hotstrings.engine.extensions")
	local first, second = Extensions.category_key("pack", "one"), Extensions.category_key("pack", "two")
	local packs = { { id = "pack", name = "Pack", toml_files = { { stem = "one" }, { stem = "two" } } },
		{ id = "bound", name = "Bound only", toml_files = {} } }
	local groups = { [first] = with_noise(section("a", 2)), [second] = { section("b", "5") } }

	local function extension_context(off)
		local ctx = context(groups, off, { first, second })
		ctx.extension_packs = packs
		return ctx
	end

	helpers.it("sums each pack apart from the common entries", function()
		local result = count(extension_context())
		helpers.assert_eq({ result.ext, result.common, result.grand }, { 7, 0, 7 })
		helpers.assert_eq({ result.has_ext, result.has_grand, result.has_common }, { true, true, false })
		helpers.assert_eq(#result.ext_details, 1, "a pack of bound files only has no line of its own")
		local detail = result.ext_details[1]
		helpers.assert_eq({ detail.id, detail.name, detail.total }, { "pack", "Pack", 7 })
		helpers.assert_eq(detail.groups, { first, second })
		helpers.assert_eq(result.group_counts[first], 2)
	end)

	helpers.it("counts nothing for a switched-off group or section", function()
		local result = count(extension_context({ [first] = true, [second .. "/b"] = true }))
		helpers.assert_eq({ result.ext, result.has_ext, result.has_grand }, { 0, false, false })
		helpers.assert_eq(result.group_counts[first], 0)
	end)

	helpers.it("counts a pack whose engine reports no switch, and none without an engine", function()
		local ctx = extension_context()
		ctx.keymap.is_group_enabled, ctx.keymap.is_section_enabled = nil, nil
		helpers.assert_eq(count(ctx).ext, 7)
		ctx.keymap = nil
		local result = count(ctx)
		helpers.assert_eq({ result.ext, #result.ext_details, result.has_ext }, { 0, 1, false })
	end)

	helpers.it("refuses a catalogue that is not a list", function()
		local ok, err = pcall(count, { extension_packs = "pack" })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("malformed extension catalogue", 1, true) ~= nil, tostring(err))
	end)
end)

helpers.describe("the grand total caption", function()
	helpers.it("separates the thousands", function()
		helpers.load_with_stubs("core.logger.engine.logger")
		local Counter = require("hotstrings.ui.menu.counter")
		helpers.assert_eq(Counter.fmt_grand(1234567), require("menu.engine.labels").fmt_count(1234567))
		helpers.assert_true(Counter.fmt_grand(1234567):len() > 7)
	end)
end)
