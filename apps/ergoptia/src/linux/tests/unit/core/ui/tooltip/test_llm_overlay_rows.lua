--- tests/unit/core/ui/tooltip/test_llm_overlay_rows.lua

--- ==============================================================================
--- MODULE: Which Rows The AI Overlay Builds, And What It Refuses To Start With
--- DESCRIPTION:
--- The candidates the overlay keeps or skips, the loading placeholder, the info
--- row under the predictions, and the renderer and style an initialisation
--- needs. How one prediction line reads is test_llm_overlay_lines.lua's.
--- ==============================================================================

local helpers = require("tests.helpers")

local OVERLAY = "core.ui.ui.tooltip.llm"
local RENDERER = "core.ui.adapters.graphics_renderer"
local REPLACED = { OVERLAY, RENDERER, "ai.engine.settings.display_settings", "core.logger.engine.shim" }

--- Runs a body over a fresh overlay with chosen display settings and a
--- recording logger.
--- @param settings table { pred_indent?, show_info_bar? }
--- @param body function Receives (overlay, logged); logged holds { level, tag, text }.
local function with_overlay(settings, body)
	local restore = helpers.keep_loaded(REPLACED)
	local preload = package.preload[RENDERER]
	local logged = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(tag, text, ...)
			logged[#logged + 1] = { level = level, tag = tag, text = string.format(text, ...) }
		end
	end
	local ok, err = pcall(function()
		package.loaded["ai.engine.settings.display_settings"] = { get = function(name) return settings[name] end }
		package.loaded["core.logger.engine.shim"] = logger
		package.loaded[OVERLAY] = nil
		body(require(OVERLAY), logged)
	end)
	package.preload[RENDERER] = preload
	restore()
	if not ok then error(err, 0) end
end

--- The text of every piece of a row, joined.
--- @param row table
--- @return string
local function row_text(row)
	local pieces = {}
	for _, segment in ipairs(row.segments) do pieces[#pieces + 1] = segment.text end
	return table.concat(pieces)
end





-- ==========================================
-- ==========================================
-- ======= 1/ Candidate rows ================
-- ==========================================
-- ==========================================

helpers.describe("AI overlay rows: the candidates", function()
	helpers.it("skips what cannot be typed and keeps each candidate's own position", function()
		with_overlay({}, function(overlay)
			local rows = overlay.build_rows({ "text", { to_type = "" }, { to_type = 12 }, { to_type = "kept" } }, 4, {})
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(row_text(rows[1]), "kept")
			helpers.assert_eq(rows[1].label, "4", "the chord still names the candidate's own position")
			helpers.assert_eq(rows[1].selected, true)
		end)
	end)

	helpers.it("reads a text without pieces plainly, trimmed on its left only", function()
		with_overlay({}, function(overlay)
			local row = overlay.build_rows({ { to_type = " \t an  answer " } }, 1, {})[1]
			helpers.assert_eq(#row.segments, 1)
			helpers.assert_eq(row.segments[1].text, "an  answer ")
			helpers.assert_eq(row.segments[1].role, "next")
			helpers.assert_eq(row.segments[1].bold, false)
		end)
	end)

	helpers.it("reads a prediction of a single piece from that piece, not from what is typed", function()
		with_overlay({}, function(overlay)
			local row = overlay.build_rows({ { to_type = "r typed", chunks = { { type = "insert", text = "r" } } } }, 1, {})[1]
			helpers.assert_eq(#row.segments, 1)
			helpers.assert_eq({ row.segments[1].text, row.segments[1].role }, { "r", "corrected" })
		end)
	end)

	helpers.it("draws a candidate of spaces only as a line without pieces", function()
		with_overlay({}, function(overlay)
			local rows = overlay.build_rows({ { to_type = "   " } }, 1, {})
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(rows[1].segments, {})
		end)
	end)

	helpers.it("takes neither candidates nor details as required", function()
		with_overlay({ show_info_bar = true }, function(overlay)
			helpers.assert_eq(overlay.build_rows(nil, 1, nil), {})
			helpers.assert_eq(#overlay.build_rows({ { to_type = "a" } }, 1, nil), 1)
		end)
	end)

	helpers.it("indents nothing while the user has set no indentation", function()
		with_overlay({}, function(overlay)
			local mark = require("core.ui.ui.tooltip.config").llm_line().mark
			local rows = overlay.build_rows({ { to_type = "a" }, { to_type = "b" } }, 1, {})
			helpers.assert_eq(rows[1].prefix, mark)
		end)
	end)

	helpers.it("names a suggestion's own key instead of its chord", function()
		with_overlay({}, function(overlay)
			local rows = overlay.build_rows({ { to_type = "a", shortcut_label = "Tab" },
				{ to_type = "b", shortcut_label = true }, { to_type = "c" } }, 1, {})
			helpers.assert_eq({ rows[1].label, rows[2].label, rows[3].label }, { "Tab", "2", "3" })
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Loading and info ==============
-- ==========================================
-- ==========================================

local PLACEHOLDER = { text = "…", label = "", dimmed = true }

helpers.describe("AI overlay rows: loading and the info row", function()
	helpers.it("shows one dimmed placeholder only while loading with nothing to offer", function()
		with_overlay({}, function(overlay)
			helpers.assert_eq(overlay.build_rows({}, 1, { loading = true }), { PLACEHOLDER })
			helpers.assert_eq(overlay.build_rows({ { to_type = "" } }, 1, { loading = true }), { PLACEHOLDER })
			helpers.assert_eq(overlay.build_rows({}, 1, { loading = false }), {})
			local rows = overlay.build_rows({ { to_type = "a" } }, 1, { loading = true })
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(row_text(rows[1]), "a", "an answer already there is not replaced")
		end)
	end)

	helpers.it("needs no prediction chrome to say it is loading", function()
		with_overlay({}, function(overlay)
			local Config = require("core.ui.ui.tooltip.config")
			local original = Config.llm_line
			Config.llm_line = function() error("the prediction colours are not readable") end
			local ok, rows = pcall(overlay.build_rows, {}, 1, { loading = true })
			Config.llm_line = original
			helpers.assert_true(ok, rows)
			helpers.assert_eq(rows, { PLACEHOLDER })
		end)
	end)

	helpers.it("adds the info row last, only when the user shows it and it says something", function()
		local two = { { to_type = "a" }, { to_type = "b" } }
		local cases = {
			{ name = "model, prompt and position", shown = true, candidates = two, active = 2,
				meta = { model = "qwen", profile = "Basic" }, rows = 3, text = "qwen · Basic · 2/2" },
			{ name = "under the placeholder", shown = true, candidates = {}, active = 1,
				meta = { model = "qwen", loading = true }, rows = 2, text = "qwen" },
			{ name = "hidden by the user", shown = false, candidates = two, active = 1, meta = { model = "qwen" }, rows = 2 },
			{ name = "a lone candidate without details", shown = true, candidates = { { to_type = "a" } }, active = 1,
				meta = {}, rows = 1 },
			{ name = "nothing above it", shown = true, candidates = {}, active = 1, meta = { model = "qwen" }, rows = 0 },
		}
		for _, case in ipairs(cases) do
			with_overlay({ show_info_bar = case.shown }, function(overlay)
				local rows = overlay.build_rows(case.candidates, case.active, case.meta)
				helpers.assert_eq(#rows, case.rows, case.name)
				if case.text then
					helpers.assert_eq(rows[#rows], { text = case.text, dimmed = true }, case.name)
				end
			end)
		end
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ Initialisation ================
-- ==========================================
-- ==========================================

--- A renderer that accepts everything and counts its draws.
--- @return table renderer, table count
local function counting_renderer()
	local count = { draws = 0 }
	return {
		show = function() count.draws = count.draws + 1; return true end,
		hide = function() return true end,
	}, count
end

helpers.describe("AI overlay initialisation: a style and a renderer", function()
	helpers.it("draws with the shared renderer when it is given none", function()
		with_overlay({}, function(overlay)
			local renderer, count = counting_renderer()
			package.loaded[RENDERER] = renderer
			helpers.assert_eq(overlay.init({ style = {} }), true)
			helpers.assert_eq(overlay.show({ { to_type = "a" } }), true)
			helpers.assert_eq(count.draws, 1)
		end)
	end)

	helpers.it("prefers the renderer it is given", function()
		with_overlay({}, function(overlay)
			local shared, shared_count = counting_renderer()
			local given, given_count = counting_renderer()
			package.loaded[RENDERER] = shared
			helpers.assert_eq(overlay.init({ style = {}, renderer = given }), true)
			overlay.show({ { to_type = "a" } })
			helpers.assert_eq({ shared_count.draws, given_count.draws }, { 0, 1 })
		end)
	end)

	helpers.it("refuses and reports an error without a style or a renderer", function()
		local cases = {
			{ name = "no style", opts = { renderer = {} } },
			{ name = "a style that is no table", opts = { style = "dark", renderer = {} } },
			{ name = "a renderer that is no table", opts = { style = {}, renderer = "gtk" } },
			{ name = "no options" },
			{ name = "options that are no table", opts = 4 },
		}
		for _, case in ipairs(cases) do
			with_overlay({}, function(overlay, logged)
				package.loaded[RENDERER] = {}
				helpers.assert_eq(overlay.init(case.opts), false, case.name)
				helpers.assert_eq(#logged, 1, case.name)
				helpers.assert_eq(logged[1].level, "error", case.name)
				helpers.assert_eq(logged[1].tag, OVERLAY, "the log names its owner")
				helpers.assert_true(logged[1].text ~= "", "the refusal says something")
			end)
		end
	end)

	helpers.it("refuses when the shared renderer cannot load, whatever its load raised", function()
		for _, raised in ipairs({ "no GTK", { show = function() return true end } }) do
			with_overlay({}, function(overlay, logged)
				package.loaded[RENDERER] = nil
				package.preload[RENDERER] = function() error(raised, 0) end
				helpers.assert_eq(overlay.init({ style = {} }), false)
				helpers.assert_eq(#logged, 1)
			end)
		end
	end)
end)
