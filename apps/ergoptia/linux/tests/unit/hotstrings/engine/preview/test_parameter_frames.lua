--- tests/unit/hotstrings/engine/preview/test_parameter_frames.lua

--- Exercises the actual complete parameter providers, canonical declaration
--- refusal and live translations without delivering native mutation callbacks.
local helpers = require("tests.helpers")

local function with_frames(body, paused, mutate)
	local saved = {}; for name, value in pairs(package.loaded) do saved[name] = value end
	local ok, err = pcall(function()
		local i18n = require("core.i18n.engine.i18n")
		local renderer = assert(require("menu.engine.renderer").new({ platform = "linux",
			manifest_path = function() return require("core.fs.engine.paths").shared("menu/data/menu_manifest.json") end,
			json_decode = require("core.text.engine.json").decode, i18n = i18n, logger = require("core.logger.engine.shim"),
		}))
		local root = renderer.get_root()
		if mutate then mutate(root) end
		package.loaded["menu.engine.manifest_menu"] = renderer
		local context = { paused = paused == true, config = {
			-- Hotstrings on: an off category greys its submenu (category-off rule).
			any_enabled = function() return true end,
			get_groups = function() return {} end, get_categories = function() return {} end,
			language_packs = function() return {} end,
			resolve = function() return { delay = 0.75, color = "#1e88e5", has_override = false } end,
			get_base_delay = function() return 0.75 end,
			has_base_delay_override = function() return false end,
		}, on_toggle_pause = function() end, on_quit = function() end }
		context.is_paused = function() return context.paused end
		local rows = helpers.load_module("menu.ui.builder.builder").build(context)
		body(rows, i18n, context)
	end)
	for name in pairs(package.loaded) do if saved[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(saved) do package.loaded[name] = value end
	if not ok then error(err, 0) end
end

--- Reads _shared/tests/corpus/menus/hotstrings_parameter_frames.json.
--- @return table corpus
local function read_corpus()
	local file = assert(io.open(require("core.fs.engine.paths").shared(
		"tests/corpus/menus/hotstrings_parameter_frames.json"), "rb"))
	local text = assert(file:read("*a"))
	assert(file:close())
	return assert(require("core.text.engine.json").decode(text))
end

local function find(rows, title)
	for _, row in ipairs(rows or {}) do
		if row.title == title then return row end
		local nested = find(row.menu, title); if nested then return nested end
	end
end

helpers.describe("complete shared Hotstrings parameter frames", function()
	helpers.it("preserves Linux delay and preview orders without Mac-only quick actions", function()
		with_frames(function(rows, i18n)
			-- The Linux rows of _shared/tests/corpus/menus/hotstrings_parameter_frames.json.
			local corpus = read_corpus()
			local delays = assert(find(rows, i18n.get(corpus.parents.delays))).menu
			helpers.assert_eq(#delays, #corpus.delays.linux)
			local delay_index = 0
			for index, id in ipairs(corpus.delays.linux) do
				local name = id:match("^parameter_delay_(.+)$")
				if id == "separator" then
					helpers.assert_eq(delays[index].title, "-", id)
				elseif name == "config" then
					helpers.assert_eq(delays[index].title, i18n.get("menu.hotstrings.config_item"), id)
				elseif name == "ai_acceptance" then
					-- The AI suggestion's lifetime, after a separator as on Windows
					-- (tooltips-wpm-llm-delay-row): its own default, never the expansion delay.
					local caption = i18n.get(corpus.captions[name])
					helpers.assert_eq(delays[index].title:sub(1, #caption), caption, id)
					local default_ms = math.floor(require("core.ui.ui.tooltip.config").llm_timeout_default() * 1000 + 0.5)
					helpers.assert_true(delays[index].title:find(default_ms .. " ms", 1, true) ~= nil, delays[index].title)
					helpers.assert_true(delays[index].title:find(i18n.get("menu.settings.default_indicator"), 1, true) ~= nil)
				else
					local caption = i18n.get(assert(corpus.captions[name], id))
					helpers.assert_eq(delays[index].title:sub(1, #caption), caption, id)
					delay_index = delay_index + 1
					helpers.assert_true(delays[index].title:find(
						tostring(corpus.linux_delays_ms[delay_index]) .. " ms", 1, true) ~= nil, id)
				end
			end
			helpers.assert_eq(delay_index, #corpus.linux_delays_ms, "every expansion delay row carries its value")
			local preview = assert(find(rows, i18n.get(corpus.parents.preview))).menu
			-- The presence provider draws two rows; the placement one draws none here.
			helpers.assert_eq(#preview, #corpus.preview.linux, "the presence provider draws its two native rows")
			for index, key in ipairs({ "tooltip_magic", "tooltip_autocorrect", "tooltip_ai" }) do
				helpers.assert_eq(preview[index].title, i18n.get("menu.hotstrings." .. key))
			end
			helpers.assert_eq(preview[#preview - 4].title, "-")
			helpers.assert_eq(preview[#preview - 3].title, i18n.get("menu.hotstrings.tooltip_colored"))
			helpers.assert_eq(preview[#preview - 2].title, i18n.get("menu.hotstrings.tooltip_glyphs"))
			-- The screen-reader switch has its own section (2026-11-21).
			helpers.assert_eq(preview[#preview - 1].title, "-")
			helpers.assert_eq(preview[#preview].title, i18n.get("menu.hotstrings.tooltip_announcements"))
			local word = assert(find(rows, i18n.get(corpus.parents.word_expander))).menu
			helpers.assert_eq(word[4].title, "-")
			helpers.assert_eq(word[#word - 1].title, "-")
			helpers.assert_eq(word[#word].title, i18n.get("menu.hotstrings.add_delimiter"))
		end)
	end)
	helpers.it("says why the bubbles are not at the caret, under Wayland only (caret-tooltip)", function()
		local DisplayServer = require("core.ui.engine.display_server")
		for _, session in ipairs({ "wayland", "x11" }) do
			DisplayServer._set_for_test(session)
			local ok, err = pcall(with_frames, function(rows, i18n)
				local reason = i18n.get("platform_reason.tooltip_caret_needs_x11")
				local row = find(rows, i18n.get("menu.hotstrings.tooltip_caret_placement") .. " — " .. reason:match("^(.-)%s*:"))
				if session == "x11" then
					helpers.assert_nil(row, "an X11 session places the bubbles at the caret")
					return
				end
				helpers.assert_eq(row.disabled, true, "the row is a statement, not a switch")
				helpers.assert_nil(row.fn)
				helpers.assert_eq(row.tooltip, reason)
			end)
			DisplayServer._set_for_test(nil)
			if not ok then error(err, 0) end
		end
	end)
	helpers.it("keeps retained Linux parameter parents while bulk commands refuse a held pause", function()
		with_frames(function(rows, i18n, context)
			context.paused = true
			for _, key in ipairs({ "delays_colors", "preview_bubbles", "word_expanders" }) do
				local parent = assert(find(rows, i18n.get("menu.hotstrings." .. key)))
				helpers.assert_eq(parent.disabled == true, false)
			end
			local word = assert(find(rows, i18n.get("menu.hotstrings.word_expanders"))).menu
			helpers.assert_eq(word[1].disabled == true, false)
			helpers.assert_eq(word[1].fn(), false)
		end)
	end)
	helpers.it("reads the declared quick caption map in the actual native provider", function()
		with_frames(function(rows, i18n)
			local delays = assert(find(rows, i18n.get("menu.hotstrings.delays_colors"))).menu
			for _, index in ipairs({ 3, 4, 5, 7 }) do
				local caption = i18n.get("button.ok")
				helpers.assert_eq(delays[index].title:sub(1, #caption), caption)
			end
		end, false, function(root)
			for key in pairs(root.hotstrings_delay_captions) do root.hotstrings_delay_captions[key] = "button.ok" end
		end)
	end)
	for _, mode in ipairs({ "missing", "unknown", "wrong_type", "wrong_case" }) do
		helpers.it("withdraws the quick-delay parent for " .. mode .. " caption data", function()
			with_frames(function(rows, i18n)
				helpers.assert_eq(find(rows, i18n.get("menu.hotstrings.delays_colors")), nil)
			end, false, function(root)
				if mode == "missing" then root.hotstrings_delay_captions.default = nil
				elseif mode == "unknown" then root.hotstrings_delay_captions.foreign = "button.ok"
				elseif mode == "wrong_case" then
					root.hotstrings_delay_captions.Default = root.hotstrings_delay_captions.default
					root.hotstrings_delay_captions.default = nil
				else root.hotstrings_delay_captions.default = false end
			end)
		end)
	end
	helpers.it("refuses an unbound delay child instead of accepting foreign provider data", function()
		with_frames(function(rows, i18n)
			helpers.assert_eq(find(rows, i18n.get("menu.hotstrings.delays_colors")), nil)
		end, false, function(root) root.hotstrings_delays_frame[1].id = "unrelated_provider" end)
	end)
	for _, key in ipairs({ "word_expander", "preview", "delays" }) do
		helpers.it("withdraws only the absent " .. key .. " frame parent", function()
			with_frames(function(rows, i18n)
				local label = key == "word_expander" and "word_expanders"
					or (key == "preview" and "preview_bubbles" or "delays_colors")
				helpers.assert_eq(find(rows, i18n.get("menu.hotstrings." .. label)), nil)
			end, false, function(root) root["hotstrings_" .. key .. "_frame"] = nil end)
		end)
	end
end)

return true
