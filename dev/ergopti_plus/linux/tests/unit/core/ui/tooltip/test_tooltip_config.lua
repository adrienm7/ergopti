--- tests/unit/core/ui/tooltip/test_tooltip_config.lua

--- ==============================================================================
--- MODULE: The Tooltip Style Read From The Shared Constants
--- DESCRIPTION:
--- Which shared constant each style field takes, which ones have a value of this
--- driver's own, and that a missing or malformed constant raises by name instead
--- of drawing an almost right tooltip. The cases drive a constants table whose
--- values are all different, so a field read from the wrong key shows.
--- ==============================================================================

local helpers = require("tests.helpers")

local CONFIG = "core.ui.ui.tooltip.config"

--- A complete constants table, every value distinct.
--- @return table Section name → key → value.
local function constants()
	return {
		typography = {
			font_main = "Shared", font_main_hs = "Mac", font_main_linux = "Sans",
			font_bold_linux = "Sans Bold", font_size_main_linux = 13, font_size_hint_linux = 11,
			font_size_info = 10, font_size_info_hs = 99,
		},
		layout = {
			pad_x = 21, pad_y = 22, line_spacing = 23, hint_spacing = 24, label_gap = 25, glyph_badge_pad_x = 26,
			glyph_badge_pad_y = 27, glyph_badge_gap = 28, glyph_outline = 29, llm_max_content_width = 30,
			corner_radius = 31, separator_height = 32, screen_margin = 33,
		},
		positioning = {
			caret_offset_x = 41, caret_offset_y = 42, window_offset_y = 43, window_bottom_inset = 98,
			window_bottom_inset_linux = 44, window_bottom_inset_hs = 97, max_caret_height = 45, screen_margin = 96,
		},
		colors = {
			bg_hex = "#336699", bg_alpha = 0.51, canvas_alpha_linux = 0.52, canvas_alpha = 0.95, border_white = 0.53,
			border_alpha_linux = 0.54, sep_alpha = 0.55, glyph_badge_white = 0.56,
		},
		tint = { lightness = 0.61, saturation = 0.62 },
		timing = { safety_timeout_sec = 3, timeout_decrement_sec = 0.25, timeout_floor_sec = 0.5, llm_timeout_sec = 20 },
		llm_ui = {
			active_prefix = "> ", inactive_align_char = "_", shortcut_modifier_order = "ctrl,alt,shift,cmd",
			shortcut_joiner_linux = "+", shortcut_joiner_hs = "-", delay_category = "llm_prediction",
		},
		llm_colors = {
			unsel_gray_hex = "#330000", corr_sel_hex = "#003300", nw_sel_hex = "#000033", cursor_hex = "#FF0000",
			cmd_dim_hex = "#00fF00",
		},
	}
end

--- Runs a body over a fresh config reading the given parser answer.
--- @param answer any What the TOML reader answers for the constants file.
--- @param body function Receives (Config, seen): seen.paths lists every file parsed,
---   seen.done the lifecycle lines logged as { tag, text }.
local function with_answer(answer, body)
	local restore = helpers.keep_loaded({ CONFIG, "core.logger.engine.shim" })
	local TomlReader = require("core.text.engine.toml.reader")
	local parse = TomlReader.parse
	local seen = { paths = {}, done = {} }
	local logger = helpers.make_logger_stub()
	logger.done = function(tag, text, ...) seen.done[#seen.done + 1] = { tag = tag, text = string.format(text, ...) } end
	local ok, err = pcall(function()
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded[CONFIG] = nil
		local Config = require(CONFIG)
		TomlReader.parse = function(path) seen.paths[#seen.paths + 1] = path; return answer end
		body(Config, seen)
	end)
	TomlReader.parse = parse
	restore()
	if not ok then error(err, 0) end
end

--- Runs a body over a config whose constants a case may have altered.
--- @param alter function|nil Receives the complete constants to change them.
--- @param body function As for with_answer.
local function with_constants(alter, body)
	local sections = constants()
	if alter then alter(sections) end
	with_answer({ sections = sections }, body)
end

--- The error a call raises; fails the case when it returns.
--- @param call function
--- @param name string|nil
--- @return string
local function refusal(call, name)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, name)
	return tostring(err)
end





-- ==========================================
-- ==========================================
-- ======= 1/ The constants file ============
-- ==========================================
-- ==========================================

helpers.describe("tooltip config: the shared constants file", function()
	helpers.it("is read once, and again after a reset", function()
		with_constants(nil, function(Config, seen)
			Config.load()
			Config.load()
			Config.llm_line()
			Config.safety_timeout_seconds()
			helpers.assert_eq(#seen.paths, 1)
			helpers.assert_eq(seen.paths[1], require("core.fs.engine.paths").shared("core/ui/data/tooltip/constants.toml"))
			Config._reset()
			Config.load()
			helpers.assert_eq(#seen.paths, 2)
		end)
	end)

	helpers.it("raises with the file's path when it cannot be read", function()
		for name, answer in pairs({ nothing = false, text = "broken", ["no sections"] = {}, ["odd sections"] = { sections = 3 } }) do
			with_answer(answer or nil, function(Config)
				local err = refusal(Config.load, name)
				helpers.assert_contains(err, "[tooltip.config]")
				helpers.assert_contains(err, "core/ui/data/tooltip/constants.toml")
			end)
		end
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ The panel style ===============
-- ==========================================
-- ==========================================

helpers.describe("tooltip config: the panel style", function()
	helpers.it("takes each field from its own constant, this driver's value first", function()
		with_constants(nil, function(Config, seen)
			helpers.assert_eq(Config.load(), {
				fonts = { main = "Sans", bold = "Sans Bold" },
				sizes = { main = 13, hint = 11, info = 10 },
				layout = {
					pad_x = 21, pad_y = 22, line_spacing = 23, hint_spacing = 24, label_gap = 25, glyph_badge_pad_x = 26,
					glyph_badge_pad_y = 27, glyph_badge_gap = 28, glyph_outline = 29, llm_max_content_width = 30,
					corner_radius = 31, separator_height = 32, screen_margin = 33,
				},
				positioning = { caret_offset_x = 41, caret_offset_y = 42, window_offset_y = 43, window_bottom_inset = 44,
					max_caret_height = 45 },
				colors = {
					bg = { red = 51 / 255, green = 102 / 255, blue = 153 / 255 }, bg_alpha = 0.51, canvas_alpha = 0.52,
					border_white = 0.53, border_alpha = 0.54, sep_alpha = 0.55, glyph_badge_white = 0.56,
				},
				tint = { lightness = 0.61, saturation = 0.62 },
			})
			helpers.assert_eq(#seen.done, 1, "one line tells the style was loaded")
			helpers.assert_eq(seen.done[1].tag, CONFIG)
			helpers.assert_contains(seen.done[1].text, "Sans")
		end)
	end)

	helpers.it("raises naming the section and the key that are missing", function()
		for _, missing in ipairs({ { "typography", "font_main" }, { "typography", "font_size_hint" }, { "layout", "pad_x" },
			{ "layout", "screen_margin" }, { "positioning", "max_caret_height" }, { "positioning", "window_bottom_inset_linux" },
			{ "colors", "bg_hex" }, { "colors", "sep_alpha" }, { "tint", "saturation" } }) do
			local section, key = missing[1], missing[2]
			with_constants(function(sections)
				sections[section][key], sections[section][key .. "_linux"] = nil, nil
			end, function(Config)
				local err = refusal(Config.load, key)
				helpers.assert_contains(err, "[tooltip.config] missing key [" .. section .. "]." .. key)
			end)
		end
		with_constants(function(sections) sections.typography = nil end, function(Config)
			helpers.assert_contains(refusal(Config.load), "missing section [typography]")
		end)
	end)

	helpers.it("refuses a colour that is not #RRGGBB, quoting it", function()
		for _, colour in ipairs({ "336699", "#33669", "#3366999", "#33669G", "red", 336699 }) do
			with_constants(function(sections) sections.colors.bg_hex = colour end, function(Config)
				local err = refusal(Config.load, tostring(colour))
				helpers.assert_contains(err, "[tooltip.config]")
				helpers.assert_contains(err, tostring(colour))
			end)
		end
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ Lifetimes =====================
-- ==========================================
-- ==========================================

local NAN = 0 / 0

helpers.describe("tooltip config: how long a bubble stays", function()
	helpers.it("answers the shared durations and the delay category", function()
		with_constants(nil, function(Config)
			helpers.assert_eq(Config.safety_timeout_seconds(), 3)
			helpers.assert_eq(Config.llm_timeout_default(), 20)
			helpers.assert_eq(Config.llm_delay_category(), "llm_prediction")
		end)
	end)

	helpers.it("a preview closes just before its trigger window, never under the floor", function()
		with_constants(nil, function(Config)
			-- The decrement is 0.25 and the floor 0.5, exact in binary.
			for _, case in ipairs({ { 2, 1.75 }, { 0.875, 0.625 }, { 0.75, 0.5 }, { 0.5, 0.5 }, { 0.125, 0.5 }, { 0, 0 },
				{ -1, 0 }, { NAN, 0 }, { "2", 0 }, { nil, 0 } }) do
				helpers.assert_eq(Config.effective_delay(case[1]), case[2], "delay " .. tostring(case[1]))
			end
		end)
	end)

	helpers.it("an AI suggestion takes the user's delay, else the shared one", function()
		with_constants(nil, function(Config)
			for _, case in ipairs({ { nil, 19.75 }, { 45, 44.75 }, { 0.75, 0.5 }, { 0.125, 0.5 }, { 0, 0 } }) do
				helpers.assert_eq(Config.llm_timeout_seconds(case[1]), case[2], "override " .. tostring(case[1]))
			end
		end)
		with_constants(function(sections) sections.timing.llm_timeout_sec = 0 end, function(Config)
			helpers.assert_eq(Config.llm_timeout_seconds(), 0, "a shared lifetime of 0 never expires")
		end)
	end)

	helpers.it("refuses a delay that is no duration, blaming the caller", function()
		with_constants(nil, function(Config)
			for _, override in ipairs({ -0.5, NAN, "4", false }) do
				local err = refusal(function()
					local seconds = Config.llm_timeout_seconds(override)
					return seconds
				end, tostring(override))
				helpers.assert_contains(err, "test_tooltip_config.lua:")
				helpers.assert_contains(err, "got " .. tostring(override))
			end
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 4/ The prediction line ===========
-- ==========================================
-- ==========================================

helpers.describe("tooltip config: the chrome of a prediction line", function()
	helpers.it("takes the mark, the spacing and the colours from their own constants", function()
		with_constants(nil, function(Config)
			local chrome = Config.llm_line()
			helpers.assert_eq({ chrome.mark, chrome.align }, { "> ", "_" })
			helpers.assert_eq(chrome.colors, {
				typed = { red = 0.2, green = 0, blue = 0 },
				corrected = { red = 0, green = 0.2, blue = 0 },
				next = { red = 0, green = 0, blue = 0.2 },
				cursor = { red = 1, green = 0, blue = 0 },
				label = { red = 0, green = 1, blue = 0 },
			})
		end)
	end)

	helpers.it("names the shortcut modifiers for Linux in the active language", function()
		with_constants(nil, function(Config)
			local spec = Config.llm_line().shortcut_spec
			local translate = require("core.i18n.engine.i18n").get
			local KeyNames = require("platform.input.keycodes.key_names")
			helpers.assert_eq(spec.joiner, "+")
			helpers.assert_eq(spec.order, { "ctrl", "alt", "shift", "cmd" })
			helpers.assert_eq(spec.label("shift"), translate("key_name.shift"))
			helpers.assert_eq(spec.label("cmd"), KeyNames.label("cmd", "linux", translate))
			helpers.assert_true(spec.label("cmd") ~= KeyNames.label("cmd", "macos", translate), "not the Mac's name")
		end)
	end)

	helpers.it("is built once, and again after a reset", function()
		with_constants(nil, function(Config)
			local first = Config.llm_line()
			helpers.assert_true(rawequal(Config.llm_line(), first), "the same chrome on each line")
			Config._reset()
			helpers.assert_true(not rawequal(Config.llm_line(), first), "a reset forgets it")
		end)
	end)

	helpers.it("raises when the shortcut column is not declared", function()
		with_constants(function(sections) sections.llm_ui.shortcut_modifier_order = "" end, function(Config)
			helpers.assert_contains(refusal(Config.llm_line), "shortcut_modifier_order")
		end)
		with_constants(function(sections) sections.llm_ui.shortcut_joiner_linux = 3 end, function(Config)
			helpers.assert_contains(refusal(Config.llm_line), "shortcut_joiner_linux")
		end)
	end)
end)
