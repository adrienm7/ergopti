--- tests/unit/core/ui/tooltip_behaviour/surface/test_config_constants.lua

--- ==============================================================================
--- MODULE: Tooltip Configuration Mapping And Settings
--- DESCRIPTION:
--- Loads core.ui.ui.tooltip.config over a constants document in which every key
--- has its own value, so each field of the module shows which key it was read
--- from; then drives the timeout, colour and glyph settings on both sides of
--- their bounds.
---
--- WHY:
--- The style tests compare a few fields with the real constants.toml, where many
--- keys share one value: two swapped keys read the same there. A missing key
--- must also stop the load and name itself, whichever key it is.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.ui.ui.tooltip.config"
local READER = "core.text.engine.toml.reader"
local LOGGER = "core.logger.engine.logger"
local CATALOGUE = "hotstrings.engine.catalogue.config"
local TAG = "tooltip_config"

--- A document whose every value is unique, so a field names its key.
local function document()
	return {
		typography = { font_main_hs = "main font", font_bold_hs = "bold font", font_size_main_hs = 1,
			font_size_hint_hs = 2, font_size_info_hs = 3 },
		layout = { pad_x = 11, pad_y = 12, line_spacing = 13, hint_spacing = 14, screen_margin = 15,
			corner_radius = 16, label_gap = 17, glyph_badge_pad_x = 18, glyph_badge_pad_y = 19,
			glyph_badge_gap = 20, glyph_outline = 21, llm_max_content_width = 22 },
		positioning = { caret_offset_x = 31, caret_offset_y = 32, window_offset_y = 33,
			window_bottom_inset_hs = 34, max_caret_height = 35 },
		colors = { bg_white = 0.01, bg_alpha = 0.02, canvas_alpha_hs = 0.03, sep_white = 0.04,
			sep_alpha_hs = 0.05, border_white = 0.06, border_alpha_hs = 0.07, hint_white = 0.08,
			hint_alpha = 0.09, glyph_badge_white = 0.10, info_white = 0.11, info_alpha = 0.12,
			invis_white = 0.13, invis_alpha = 0.14, loading_text_white = 0.15, loading_text_alpha = 0.16 },
		llm_colors = {
			corr_sel = { red = 0.1, green = 0.2, blue = 0.3, alpha = 0.4 },
			nw_sel = { red = 0.5 }, unsel_gray = { white = 0.6 }, cursor = { green = "0.7" },
			cmd_dim = { white = "none", alpha = "0.9" }, loading = { blue = 0.25, red = "none", alpha = "none" },
		},
		accent_colors = {
			hotstring_star = { red = 0.11 }, hotstring_autocorrect = { red = 0.12 },
			hotstring_personal = { red = 0.13 }, ai_loading = { red = 0.14 }, ai_prediction = { red = 0.15 },
		},
		llm_ui = { prediction_line_gap_hs = 4, active_prefix = "prefix", slot_placeholder = "slot",
			inactive_align_char = "align", footer_space_divider = "divider", footer_combined_separator = "combined",
			shortcut_modifier_order = "ctrl,alt", shortcut_joiner_hs = "+", hint_accept_key = "accept",
			hint_nav_left_keys = "left keys", hint_nav_right_keys = "right keys", hint_arrow_left = "arrow left",
			hint_arrow_right = "arrow right", hint_arrow_sep_left = "sep left", hint_arrow_sep_right = "sep right" },
		tint = { lightness = 0.21, saturation = 0.22 },
		timing = { hotstring_timeout_sec = 5, llm_timeout_sec = 7, timeout_decrement_sec = 0.25,
			timeout_floor_sec = 0.5, safety_timeout_sec = 9 },
	}
end

--- Loads the module over a parsed result and runs a scenario on it.
--- @param parsed any What the TOML reader answers.
--- @param callback function|nil Receives the module and the world.
--- @return string|nil error What the load raised.
local function load_config(parsed, callback)
	local raised = nil
	helpers.with_fresh_modules({ MODULE, READER, LOGGER, CATALOGUE }, function()
		local world = { logs = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "done", "error", "warn" }) do
			logger[level] = function(tag, message, ...) world.logs[#world.logs + 1] = { level, tag, message, ... } end
		end
		package.loaded[LOGGER] = logger
		package.loaded[READER] = { parse = function(path) world.path = path; return parsed end }
		local ok, result = pcall(require, MODULE)
		if not ok then raised = tostring(result); return end
		if callback then callback(result, world) end
	end)
	return raised
end

--- Runs a scenario on the module loaded from the unique document.
local function with_config(callback)
	helpers.assert_nil(load_config({ sections = document() }, callback))
end

helpers.describe("tooltip config: the constants", function()
	helpers.it("reads the shared constants file and maps every key to its field", function()
		with_config(function(config, world)
			local source_root = helpers.driver_root():gsub("[/\\]macos[/\\]$", "")
			helpers.assert_eq(world.path, source_root .. "/_shared/core/ui/data/tooltip/constants.toml")
			helpers.assert_eq(config.fonts, { main = "main font", bold = "bold font" })
			helpers.assert_eq(config.sizes, { main = 1, hint = 2, info = 3, gap = 4 })
			helpers.assert_eq(config.layout, {
				pad_x = 11, pad_y = 12, line_spacing = 13, hint_spacing = 14, screen_margin = 15,
				corner_radius = 16, label_gap = 17, glyph_badge_pad_x = 18, glyph_badge_pad_y = 19,
				glyph_badge_gap = 20, glyph_outline = 21, llm_max_content_width = 22, caret_offset_x = 31,
				caret_offset_y = 32, window_offset_y = 33, window_bottom_inset = 34, max_caret_height = 35,
			})
			helpers.assert_eq(config.colors, {
				bg = { white = 0.01, alpha = 0.02 }, bg_alpha = 0.03, sep = { white = 0.04, alpha = 0.05 },
				border = { white = 0.06, alpha = 0.07 }, hint = { white = 0.08, alpha = 0.09 },
				glyph_badge = { white = 0.10, alpha = 1 }, info_bar = { white = 0.11, alpha = 0.12 },
				invis = { white = 0.13, alpha = 0.14 }, loading_text = { white = 0.15, alpha = 0.16 },
				corr_sel = { red = 0.1, green = 0.2, blue = 0.3, alpha = 0.4 },
				nw_sel = { red = 0.5, green = 0, blue = 0, alpha = 1 },
				unsel_gray = { white = 0.6, alpha = 1 },
				cursor = { red = 0, green = 0.7, blue = 0, alpha = 1 },
				cmd_dim = { white = 0, alpha = 0.9 },
				loading = { red = 0, green = 0, blue = 0.25, alpha = 1 },
			})
			helpers.assert_eq(config.accent_colors, {
				hotstring_star = { red = 0.11, green = 0, blue = 0, alpha = 1 },
				hotstring_autocorrect = { red = 0.12, green = 0, blue = 0, alpha = 1 },
				hotstring_personal = { red = 0.13, green = 0, blue = 0, alpha = 1 },
				ai_loading = { red = 0.14, green = 0, blue = 0, alpha = 1 },
				ai_prediction = { red = 0.15 },
			})
			helpers.assert_eq(config.llm_ui, {
				active_prefix = "prefix", slot_placeholder = "slot", inactive_align_char = "align",
				footer_space_divider = "divider", footer_combined_sep = "combined", hint_accept_key = "accept",
				hint_nav_left_keys = "left keys", hint_nav_right_keys = "right keys",
				hint_arrow_left = "arrow left", hint_arrow_right = "arrow right",
				hint_arrow_sep_left = "sep left", hint_arrow_sep_right = "sep right",
				shortcut_spec = { order = { "ctrl", "alt" }, joiner = "+",
					label = require("platform.input.keycodes.key_names").macos_symbol },
			})
			helpers.assert_eq(config.tint_config, { lightness = 0.21, saturation = 0.22 })
			helpers.assert_eq(config.timing,
				{ timeout_decrement_sec = 0.25, timeout_floor_sec = 0.5, safety_timeout_sec = 9 })
			helpers.assert_eq(config.settings, { timeout_sec = 5, llm_timeout_sec = 7, colorization_enabled = true,
				category_glyphs_enabled = true, announcements_enabled = true })
			helpers.assert_eq(#world.logs, 1)
			local entry = world.logs[1]
			helpers.assert_eq({ entry[1], entry[2], entry[4], entry[5], entry[6], entry[7] }, { "done", TAG, 11, 16, 5, 7 })
		end)
	end)

	helpers.it("stops at each missing key and names it", function()
		local checked = 0
		for section, keys in pairs(document()) do
			for key in pairs(keys) do
				if not (section == "accent_colors" and key == "ai_prediction") then
					local sections = document()
					sections[section][key] = nil
					helpers.assert_eq((load_config({ sections = sections }) or "loaded"):gsub("^.-:%d+: ", ""):match("^(.-) in "),
						string.format("[tooltip/config] missing key [%s].%s", section, key))
					checked = checked + 1
				end
			end
		end
		helpers.assert_eq(checked, 70)
	end)
end)

helpers.describe("tooltip config: the constants (2)", function()
	helpers.it("loads without a tint for the predictions", function()
		local sections = document()
		sections.accent_colors.ai_prediction = nil
		local loaded = false
		helpers.assert_nil(load_config({ sections = sections }, function(config)
			loaded = true
			helpers.assert_nil(config.accent_colors.ai_prediction)
			helpers.assert_nil(config.tint("ai_prediction"))
		end))
		helpers.assert_eq(loaded, true)
	end)

	helpers.it("names the file when nothing could be read from it", function()
		for _, parsed in ipairs({ false, {}, { sections = {} }, { sections = "typography" } }) do
			local raised = load_config(parsed) or "loaded"
			local complaint, path = raised:gsub("^.-:%d+: ", ""):match("^(.-: )(.*)$")
			helpers.assert_eq(complaint, "[tooltip/config] cannot read constants.toml (missing or empty): ")
			helpers.assert_eq(path:match("_shared/.*$"), "_shared/core/ui/data/tooltip/constants.toml")
		end
	end)

	helpers.it("names each colour that is no colour table", function()
		local colors = {
			llm_colors = { "corr_sel", "nw_sel", "unsel_gray", "cursor", "cmd_dim", "loading" },
			accent_colors = { "hotstring_star", "hotstring_autocorrect", "hotstring_personal", "ai_loading" },
		}
		for section, keys in pairs(colors) do
			for _, key in ipairs(keys) do
				for value, complaint in pairs({ ["#fff"] = "must be an RGBA table",
					[{ alpha = 1 }] = "must contain red/green/blue or white" }) do
					local sections = document()
					sections[section][key] = value
					helpers.assert_eq((load_config({ sections = sections }) or "loaded"):gsub("^.-:%d+: ", ""),
						string.format("[tooltip/config] [%s].%s %s", section, key, complaint))
				end
			end
		end
	end)

	helpers.it("refuses a shortcut column with no modifier order or joiner", function()
		for key, value in pairs({ shortcut_modifier_order = "", shortcut_joiner_hs = 3 }) do
			local sections = document()
			sections.llm_ui[key] = value
			helpers.assert_eq((load_config({ sections = sections }) or "loaded"):gsub("^.-:%d+: ", ""),
				"[tooltip/config] [llm_ui].shortcut_modifier_order and shortcut_joiner_hs must declare the shortcut column")
		end
	end)
end)

helpers.describe("tooltip config: the timeouts", function()
	helpers.it("shortens a preview's duration, floors it, and gives an endless one the safety lifetime", function()
		with_config(function(config)
			for _, case in ipairs({
				{ 3, 2.75 }, { "3", 2.75 }, { 0.75, 0.5 }, { 0.76, 0.51 }, { 0.1, 0.5 }, { 0, 9 }, { -1, 9 },
				{ "soon", 4.75 },
			}) do
				config.set_timeout(case[1])
				helpers.assert_eq(string.format("%.6f", config.settings.timeout_sec), string.format("%.6f", case[2]))
			end
			config.set_timeout(3)
			config.set_timeout(nil)
			helpers.assert_eq(config.settings.timeout_sec, 4.75)
			helpers.assert_eq(config.settings.llm_timeout_sec, 7)
		end)
	end)

	helpers.it("shortens a prediction's duration, floors it, and keeps an endless one endless", function()
		with_config(function(config, world)
			world.logs = {}
			for _, case in ipairs({ { 3, 2.75 }, { "3", 2.75 }, { 0.5, 0.5 }, { 1, 0.75 }, { "soon", 6.75 } }) do
				config.set_llm_timeout(case[1])
				helpers.assert_eq(config.settings.llm_timeout_sec, case[2])
			end
			helpers.assert_eq(world.logs, {})
			for _, endless in ipairs({ 0, -1 }) do
				config.set_llm_timeout(endless)
				helpers.assert_eq(config.settings.llm_timeout_sec, 0)
			end
			helpers.assert_eq(#world.logs, 2)
			helpers.assert_eq({ world.logs[2][1], world.logs[2][2] }, { "info", TAG })
			config.set_llm_timeout(nil)
			helpers.assert_eq(config.settings.llm_timeout_sec, 6.75)
			helpers.assert_eq(config.settings.timeout_sec, 5)
		end)
	end)
end)

helpers.describe("tooltip config: the switches", function()
	for setter, field in pairs({ set_colorization_enabled = "colorization_enabled",
		set_category_glyphs_enabled = "category_glyphs_enabled", set_announcements_enabled = "announcements_enabled" }) do
		helpers.it(setter .. " turns on for an exact true only and reports it", function()
			with_config(function(config, world)
				world.logs = {}
				for index, case in ipairs({ { false, false }, { true, true }, { 1, false }, { true, true }, { nil, false } }) do
					config[setter](case[1])
					helpers.assert_eq(config.settings[field], case[2])
					helpers.assert_eq({ world.logs[index][1], world.logs[index][2] }, { "info", TAG })
					helpers.assert_contains(world.logs[index][3], tostring(case[2]))
				end
				for _, other in ipairs({ "colorization_enabled", "category_glyphs_enabled", "announcements_enabled" }) do
					helpers.assert_eq(config.settings[other], other ~= field)
				end
			end)
		end)
	end

	helpers.it("setup applies only what it is given", function()
		for _, case in ipairs({
			{ params = nil, timeout = 5, llm = 7, color = true },
			{ params = {}, timeout = 5, llm = 7, color = true },
			{ params = { hotstring_timeout = 2 }, timeout = 1.75, llm = 7, color = true },
			{ params = { llm_timeout = 2 }, timeout = 5, llm = 1.75, color = true },
			{ params = { colorization_enabled = false }, timeout = 5, llm = 7, color = false },
			{ params = { hotstring_timeout = 0, llm_timeout = 0, colorization_enabled = true },
				timeout = 9, llm = 0, color = true },
		}) do
			with_config(function(config)
				config.setup(case.params)
				helpers.assert_eq({ config.settings.timeout_sec, config.settings.llm_timeout_sec,
					config.settings.colorization_enabled }, { case.timeout, case.llm, case.color })
			end)
		end
	end)
end)

helpers.describe("tooltip config: a context's tint and glyph", function()
	local CATEGORY = { hotstring_star = "magickey", hotstring_autocorrect = "autocorrection",
		hotstring_personal = "personal" }

	helpers.it("asks the catalogue for the context's category", function()
		with_config(function(config)
			local asked = {}
			package.loaded[CATALOGUE] = { resolve = function(...)
				asked[#asked + 1] = table.pack(...)
				return { color = "#ff0033", glyph = "G", glyph_name_key = "name.key" }
			end }
			for key, category in pairs(CATEGORY) do
				asked = {}
				helpers.assert_eq(config.tint(key), { red = 1, green = 0, blue = 0.2, alpha = 1 })
				helpers.assert_eq(table.pack(config.glyph(key)), table.pack("G", "name.key"))
				helpers.assert_eq(asked, { table.pack(category, nil), table.pack(category, nil) })
			end
			asked = {}
			helpers.assert_eq(config.tint("ai_loading"), { red = 0.14, green = 0, blue = 0, alpha = 1 })
			helpers.assert_eq(table.pack(config.glyph("ai_loading")), table.pack(nil, nil))
			helpers.assert_nil(config.tint("unknown"))
			helpers.assert_eq(asked, {}, "a context with no category asks nothing")
		end)
	end)

	helpers.it("answers nothing while its own switch is off", function()
		with_config(function(config)
			package.loaded[CATALOGUE] = { resolve = function() return { color = "#ffffff", glyph = "G", glyph_name_key = "k" } end }
			config.set_colorization_enabled(false)
			helpers.assert_eq(table.pack(config.tint("hotstring_star")), table.pack(nil))
			helpers.assert_nil(config.tint("ai_loading"))
			helpers.assert_eq(table.pack(config.glyph("hotstring_star")), table.pack("G", "k"))
			config.set_colorization_enabled(true)
			config.set_category_glyphs_enabled(false)
			helpers.assert_eq(config.tint("hotstring_star"), { red = 1, green = 1, blue = 1, alpha = 1 })
			helpers.assert_eq(table.pack(config.glyph("hotstring_star")), table.pack(nil, nil))
		end)
	end)

	helpers.it("falls back to the static colour and to no glyph when the catalogue has no answer", function()
		local STATIC = { red = 0.11, green = 0, blue = 0, alpha = 1 }
		for _, catalogue in ipairs({
			{}, { resolve = "magickey" }, { resolve = function() return nil end },
			{ resolve = function() return {} end }, { resolve = function() return { color = "red" } end },
		}) do
			with_config(function(config)
				package.loaded[CATALOGUE] = catalogue
				helpers.assert_eq(config.tint("hotstring_star"), STATIC)
				helpers.assert_eq(table.pack(config.glyph("hotstring_star")), table.pack(nil, nil))
			end)
		end
		with_config(function(config)
			local saved = package.preload[CATALOGUE]
			package.preload[CATALOGUE] = function() error("no catalogue", 0) end
			local ok, tint = pcall(config.tint, "hotstring_star")
			local glyphs = table.pack(pcall(config.glyph, "hotstring_star"))
			package.preload[CATALOGUE] = saved
			helpers.assert_eq({ ok, tint }, { true, STATIC })
			helpers.assert_eq(glyphs, table.pack(true, nil, nil))
			-- A module that returns nothing is cached as true.
			package.loaded[CATALOGUE] = true
			helpers.assert_eq(table.pack(config.glyph("hotstring_star")), table.pack(nil, nil))
		end)
	end)

	helpers.it("set_accent_color replaces and removes one context's static colour", function()
		with_config(function(config)
			local color = { white = 1 }
			config.set_accent_color("ai_loading", color)
			helpers.assert_true(rawequal(config.tint("ai_loading"), color))
			helpers.assert_eq(config.tint("ai_prediction"), { red = 0.15 })
			config.set_accent_color("ai_loading", nil)
			helpers.assert_nil(config.tint("ai_loading"))
		end)
	end)
end)

return true
