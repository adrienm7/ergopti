--- hotstrings/tests/macos/unit/ui/menu/test_management_rows.lua

--- ==============================================================================
--- MODULE: Hotstring Parameters — Drawn Rows
--- DESCRIPTION:
--- What the parameter menu refuses to draw, and what its parents and delimiter
--- lists hold when it does.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.management")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."

local function root() return require("menu.engine.manifest_menu").get_root() end

local function captions_refused(change)
	local built
	World.run(function(w)
		local manifest = root()
		local copy = {}
		for key, value in pairs(manifest.hotstrings_delay_captions) do copy[key] = value end
		manifest.hotstrings_delay_captions = change(copy)
		built = w.build()
	end)
	return built
end

local function titles(rows) return Rows.titles(rows) end
local function catalogue(w)
	local keys = {}
	for _, def in ipairs(w.km.get_terminator_defs()) do
		keys[#keys + 1] = def.type == "separator" and "-" or ("terminators.label_" .. def.key)
	end
	return keys
end

helpers.describe("hotstring parameters: declarations", function()
	helpers.it("draws nothing unless the five delay captions are plain texts", function()
		for label, change in pairs({
			text = function() return "captions" end,
			guarded = function(c) return setmetatable(c, {}) end,
			extra = function(c) c.other = "x" return c end,
			number = function(c) c.default = 4 return c end,
			empty = function(c) c.default = "" return c end,
			missing = function(c) c.default = nil return c end,
		}) do
			helpers.assert_nil(captions_refused(change), label)
		end
		helpers.assert_type(captions_refused(function(c) c.default = "mutated" return c end), "table")
	end)

	helpers.it("draws nothing when a parameter frame is refused", function()
		for _, frame in ipairs({ "hotstrings_preview_frame", "hotstrings_preview_parent",
			"hotstrings_word_expander_frame", "hotstrings_word_expander_parent",
			"hotstrings_delays_frame", "hotstrings_delays_parent", "hotstrings_parameter_boundary" }) do
			World.run(function(w)
				World.refuse_template(frame)
				helpers.assert_nil(w.build(), frame)
				-- The refusal stops the build: no later frame is asked to carry it.
				helpers.assert_eq(w.text("error"), "", frame)
			end)
		end
	end)

	helpers.it("draws nothing when the delimiter rows cannot be carried into their parent", function()
		World.run(function(w)
			require("menu.engine.manifest_menu").native_child_rows = function() return nil end
			helpers.assert_nil(w.build())
			helpers.assert_eq(w.text("error"), "")
		end)
	end)

	helpers.it("draws the rest of the menu, silently, without the magic key frame", function()
		World.run(function(w)
			local manifest = root()
			local saved = manifest.hotstrings_magic_trigger_frame
			manifest.hotstrings_magic_trigger_frame = nil
			local built = w.build()
			manifest.hotstrings_magic_trigger_frame = saved
			helpers.assert_type(built, "table")
			helpers.assert_nil(Rows.find(built, KEYS .. "magic_key_prefix"))
			helpers.assert_eq({ w.text("error"), w.text("warn") }, { "", "" })
		end)
	end)

	helpers.it("drops the magic key row a declaration changed under it", function()
		World.run(function(w)
			helpers.assert_true(Rows.find(w.build(), KEYS .. "magic_key_prefix") ~= nil)
			local Manifest = require("menu.engine.manifest_menu")
			local original = Manifest.template_rows
			Manifest.template_rows = function(key, ...)
				local rows = original(key, ...)
				if key == "hotstrings_magic_trigger_frame" then
					root()[key] = { root()[key][1], root()[key][2] }
				end
				return rows
			end
			helpers.assert_nil(Rows.find(w.build(), KEYS .. "magic_key_prefix"))
			Manifest.template_rows = function(key, ...)
				if key == "hotstrings_magic_trigger_frame" then return nil end
				return original(key, ...)
			end
			helpers.assert_nil(Rows.find(w.build(), KEYS .. "magic_key_prefix"))
		end)
	end)
end)

helpers.describe("hotstring parameters: parents and logs", function()
	helpers.it("leaves every parent and bulk command usable", function()
		World.run(function(w)
			local menu = w.build()
			for _, name in ipairs({ "preview_bubbles", "word_expanders", "delays_colors" }) do
				helpers.assert_eq(Rows.get(menu, KEYS .. name).disabled, nil, name)
			end
			local expanders = w.submenu("word_expanders")
			for _, caption in ipairs({ KEYS .. "check_all", KEYS .. "uncheck_all", "common.restore_recommended" }) do
				local row = Rows.get(expanders, caption)
				helpers.assert_eq(row.disabled, nil, caption)
				helpers.assert_true(Rows.action(row) ~= nil, caption)
			end
		end)
	end)

	helpers.it("lets the driver label the section header it declares", function()
		World.run(function(w)
			w.ctx.section_label = function(key) return "labelled " .. key end
			helpers.assert_true(Rows.find(w.build(), "labelled " .. KEYS .. "header_new_word") ~= nil)
		end)
	end)

	helpers.it("logs nothing while drawing a complete engine", function()
		World.run(function(w)
			w.build()
			helpers.assert_eq(w.logged, {})
		end)
	end)

	helpers.it("warns once for each default the engine does not ship", function()
		World.run(function(w)
			w.km.DEFAULT_STATE, w.km.DELAYS_DEFAULT = nil, nil
			w.build()
			local warnings = w.text("warn")
			helpers.assert_true(warnings:find("expansion_delay missing", 1, true) ~= nil, warnings)
			helpers.assert_true(warnings:find("DELAYS_DEFAULT missing", 1, true) ~= nil, warnings)
			helpers.assert_eq(w.logged[1].module, "menu_hotstrings")
		end)
	end)

	helpers.it("reports a delay row the engine or the store cannot fill", function()
		World.run(function(w)
			w.km.DELAYS_DEFAULT = {}
			w.desk.store.resolve = function() return {} end
			w.build()
			local errors = w.text("error")
			helpers.assert_true(errors:find("make_delay_item(): default_val nil", 1, true) ~= nil, errors)
			helpers.assert_true(errors:find("no resolvable delay", 1, true) ~= nil, errors)
		end)
	end)
end)

helpers.describe("hotstring parameters: delimiter lists", function()
	helpers.it("keeps the catalogue order and dividers above the custom rows", function()
		World.run(function(w)
			local rows = titles(w.submenu("word_expanders"))
			local expected = catalogue(w)
			local start
			for index, title in ipairs(rows) do
				if not start and title:find("terminators.label_", 1, true) == 1 then start = index end
			end
			for offset, caption in ipairs(expected) do
				local shown = rows[start + offset - 1]:gsub(" " .. KEYS .. "consumed_suffix$", "")
				helpers.assert_eq(shown, caption, "row " .. offset)
			end
		end)
	end)

	helpers.it("lists only built-in delimiters in the consumption list", function()
		World.run(function(w)
			helpers.assert_eq(w.km.add_custom_terminator("custom_1", "§", "Section", false), true)
			w.ctx.state.custom_terminators = { { key = "custom_1", char = "§" } }
			local expected = {}
			for _, caption in ipairs(catalogue(w)) do
				if caption ~= "-" and caption ~= "terminators.label_custom_1" then expected[#expected + 1] = caption end
			end
			local consumed = Rows.get(w.submenu("word_expanders"), KEYS .. "consumed_delimiters")
			helpers.assert_eq(titles(Rows.children(consumed)), expected)
			helpers.assert_eq(w.logged, {}, "no row is built for the custom delimiter and then refused")
		end)
	end)

	helpers.it("draws no row for a catalogue entry without a key", function()
		World.run(function(w)
			local get = w.km.get_terminator_defs
			local before = #w.submenu("word_expanders")
			w.km.get_terminator_defs = function()
				local defs = {}
				for _, def in ipairs(get()) do defs[#defs + 1] = def end
				defs[#defs + 1] = { label_key = "keyless" }
				return defs
			end
			helpers.assert_eq(#w.submenu("word_expanders"), before)
		end)
	end)

	helpers.it("marks what the engine swallows over the catalogue choice", function()
		World.run(function(w)
			w.km.is_terminator_consume = function(key) return key == "space" end
			local rows = w.submenu("word_expanders")
			helpers.assert_eq(Rows.get(rows, "terminators.label_space").title,
				"terminators.label_space " .. KEYS .. "consumed_suffix")
		end)
	end)
end)
