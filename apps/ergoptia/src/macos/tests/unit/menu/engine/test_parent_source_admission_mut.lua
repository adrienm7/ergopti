--- tests/unit/menu/engine/test_parent_source_admission_mut.lua

--- ==============================================================================
--- MODULE: Menu Parent Source Admission Behaviour
--- DESCRIPTION:
--- Every admission condition of the four parents and the unchanged check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Source = require("menu.engine.frames.parent_source")

local SECTIONS = { debug = "debug_menu", configuration = "configuration_menu",
	metrics = "metrics_menu", about = "about_menu" }

local function world(section)
	local parent = { id = section, type = "group", i18n = "k", rows = { { x = 1 } } }
	local root = { top_level = { { id = "other" }, parent }, [SECTIONS[section]] = { { a = 1 } } }
	local renderer = { build = function() end, group_row = function() end }
	renderer.get_root = function() return root end
	return renderer, root, parent
end

local function admitted(renderer, platform, section)
	local results = { Source.read(renderer, platform or "hs", section) }
	return results[1] ~= nil, results
end

helpers.describe("parent source: admission", function()
	helpers.it("answers root, top, children, parent and a copy of its fields", function()
		for section, key in pairs(SECTIONS) do
			local renderer, root, parent = world(section)
			local ok, result = admitted(renderer, "hs", section)
			helpers.assert_eq(ok, true, section)
			helpers.assert_true(result[1] == root and result[2] == root.top_level
				and result[3] == root[key] and result[4] == parent, section)
			helpers.assert_true(result[5] ~= parent)
			helpers.assert_eq(result[5].id, section)
			helpers.assert_true(result[5].rows == parent.rows)
		end
	end)

	helpers.it("keeps its working values out of the global table", function()
		for _, section in ipairs({ "debug", "metrics" }) do
			local renderer = world(section)
			helpers.assert_eq(admitted(renderer, "hs", section), true)
		end
		helpers.assert_nil(rawget(_G, "root"))
		helpers.assert_nil(rawget(_G, "ok"))
	end)

	helpers.it("raises on an unknown section", function()
		local renderer = world("debug")
		local ok, err = pcall(Source.read, renderer, "hs", "nope")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, ": menu parent source: unknown section nope")
		helpers.assert_contains(err, "test_parent_source_admission_mut.lua")
	end)

	helpers.it("refuses an incomplete renderer", function()
		for _, name in ipairs({ "get_root", "build", "group_row" }) do
			local renderer = world("debug")
			renderer[name] = nil
			helpers.assert_eq(admitted(renderer, "hs", "debug"), false, name)
		end
		helpers.assert_eq(admitted(nil, "hs", "debug"), false)
		helpers.assert_eq(admitted("r", "hs", "debug"), false)
	end)

	helpers.it("protects only the metrics root read", function()
		local renderer = world("metrics")
		renderer.get_root = function() error("x") end
		helpers.assert_eq(admitted(renderer, "hs", "metrics"), false)
		renderer = world("debug")
		renderer.get_root = function() error("boom") end
		local ok = pcall(Source.read, renderer, "hs", "debug")
		helpers.assert_eq(ok, false)
	end)
end)

helpers.describe("parent source: admission", function()
	helpers.it("refuses every malformed structure", function()
		local bad = {
			root_text = function(r) r.get_root = function() return "x" end end,
			root_meta = function(_, root) setmetatable(root, {}) end,
			top_missing = function(_, root) root.top_level = nil end,
			top_meta = function(_, root) setmetatable(root.top_level, {}) end,
			top_sparse = function(_, root) root.top_level[4] = { id = "z" } end,
			top_text_row = function(_, root) root.top_level[3] = "z" end,
			top_meta_row = function(_, root) root.top_level[1] = setmetatable({}, {}) end,
			top_key = function(_, root) root.top_level.x = {} end,
			top_zero = function(_, root) root.top_level[0] = {} end,
			top_fraction = function(_, root) root.top_level[1.5] = {} end,
			children_missing = function(_, root) root.about_menu = nil end,
			children_row = function(_, root) root.about_menu[1] = 3 end,
			children_empty = function(_, root) root.about_menu = {} end,
			duplicate = function(_, root, parent)
				root.top_level[3] = { id = "about", type = "group", i18n = "k", rows = {} }
			end,
			no_parent = function(_, root, parent) parent.id = "zzz" end,
			type = function(_, _, parent) parent.type = "command" end,
			i18n_missing = function(_, _, parent) parent.i18n = nil end,
			i18n_number = function(_, _, parent) parent.i18n = 3 end,
			i18n_empty = function(_, _, parent) parent.i18n = "" end,
			rows_missing = function(_, _, parent) parent.rows = nil end,
			rows_record = function(_, _, parent) parent.rows = { 1 } end,
			label_prefix = function(_, _, parent) parent.label_prefix = "p" end,
			platforms_text = function(_, _, parent) parent.platforms = "hs" end,
			platforms_sparse = function(_, _, parent) parent.platforms = { [2] = "hs" } end,
			platforms_number = function(_, _, parent) parent.platforms = { "hs", 3 } end,
			platforms_other = function(_, _, parent) parent.platforms = { "ahk" } end,
			platforms_empty = function(_, _, parent) parent.platforms = {} end,
		}
		for name, mutate in pairs(bad) do
			local renderer, root, parent = world("about")
			mutate(renderer, root, parent)
			helpers.assert_eq(admitted(renderer, "hs", "about"), false, name)
		end
	end)

	helpers.it("admits empty children and a label prefix where the section allows", function()
		for _, section in ipairs({ "debug", "configuration", "metrics" }) do
			local renderer, root, parent = world(section)
			root[SECTIONS[section]] = {}
			parent.label_prefix = "p"
			helpers.assert_eq(admitted(renderer, "hs", section), true, section)
		end
	end)

	helpers.it("admits a platform list naming the platform anywhere", function()
		local renderer, _, parent = world("about")
		parent.platforms = { "ahk", "linux" }
		helpers.assert_eq(admitted(renderer, "linux", "about"), true)
		parent.platforms = { "linux", "ahk" }
		helpers.assert_eq(admitted(renderer, "linux", "about"), true)
		helpers.assert_eq(admitted(renderer, "hs", "about"), false)
	end)
end)

helpers.describe("parent source: raw arrays and unchanged", function()

	helpers.it("checks dense plain arrays", function()
		helpers.assert_eq(Source.dense({}, true), true)
		helpers.assert_eq(Source.dense({ 1, 2 }, false), true)
		helpers.assert_eq(Source.dense({ 1 }, true), false)
		helpers.assert_eq(Source.dense({ {}, {} }, true), true)
		helpers.assert_eq(Source.dense("x", false), false)
		helpers.assert_eq(Source.dense({ [2] = 1 }, false), false)
		helpers.assert_eq(Source.dense({ [1] = 1, [3] = 1 }, false), false)
		helpers.assert_eq(Source.dense({ a = 1 }, false), false)
		helpers.assert_eq(Source.dense({ [0] = 1 }, false), false)
		helpers.assert_eq(Source.dense({ [-1] = 1, [1] = 1 }, false), false)
		helpers.assert_eq(Source.dense({ 1, [1.5] = 1 }, false), false)
		helpers.assert_eq(Source.dense(setmetatable({}, {}), false), false)
		-- Stray keys whose count and maximum would still agree.
		helpers.assert_eq(Source.dense({ [1] = 1, [1.5] = 1, [3] = 1 }, false), false)
		helpers.assert_eq(Source.dense({ [0] = 1, [2] = 1 }, false), false)
	end)

	helpers.it("detects a changed, added or removed parent field", function()
		local rows = {}
		local parent = { id = "a", rows = rows }
		local function fields() return { id = "a", rows = rows } end
		helpers.assert_eq(Source.unchanged(parent, fields()), true)
		helpers.assert_eq(Source.unchanged({ id = "b", rows = rows }, fields()), false)
		helpers.assert_eq(Source.unchanged({ id = "a", rows = {} }, fields()), false)
		helpers.assert_eq(Source.unchanged({ id = "a", rows = rows, extra = 1 }, fields()), false)
		helpers.assert_eq(Source.unchanged({ id = "a" }, fields()), false)
		helpers.assert_eq(Source.unchanged(parent, { id = "a" }), false)
	end)
end)
