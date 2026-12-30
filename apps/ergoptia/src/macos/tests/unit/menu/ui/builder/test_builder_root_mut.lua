--- tests/unit/menu/ui/builder/test_builder_root_mut.lua

--- ==============================================================================
--- MODULE: Menu Builder Root Assembly
--- DESCRIPTION:
--- Follows one generation from the declared top level to the finished root: which
--- rows are placed, what each later step receives, what a failing step leaves,
--- and where a withdrawn declaration stops the build.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_builder = require("tests.support.menu.builder_world_mut").with_builder

local LOG = "builder: "

-- What every finished root asks for after its rows are rendered.
local FINISH = { "composition macos_download_root", "font", "measure", "preview", "badge", "hints" }

--- Joins lists of transcript lines.
local function joined(...)
	local lines = {}
	for _, list in ipairs({ ... }) do for _, line in ipairs(list) do lines[#lines + 1] = line end end
	return lines
end

--- The debug line of a loaded top level.
local function loaded(count)
	return "debug " .. LOG .. "Top level loaded from manifest (" .. count .. " item(s))."
end





-- ================================
-- ================================
-- ======= 1/ Declared Rows =======
-- ================================
-- ================================

helpers.describe("menu builder: the declared top level", function()
	helpers.it("places every declared macOS row in order and answers the rendered root", function()
		with_builder(function(f)
			local boundary = { id = "---", platforms = { "ahk", "hs" } }
			f.root.top_level = {
				{ id = "reload" }, { id = "ahk_only", platforms = { "ahk" } }, boundary, "text", { id = 5 },
				{ id = "off", disabled = true, i18n = "off.title", reason_key = "off.why" }, { id = "quit", disabled = 1 },
			}
			f.texts["off.title"] = "Off"
			helpers.assert_true(rawequal(f.generate(), f.rendered))
			helpers.assert_eq(f.take(), joined({ "factory", loaded(4), "boundary", "render top_level" }, FINISH))
			helpers.assert_eq(f.items, {
				{ command = "reload", menu = "top_level", joins_reload = true },
				{ separator = true, of = boundary },
				{ label = "Off", disabled = true, disabled_reason_key = "off.why" },
				{ command = "quit", menu = "top_level", bypasses_reload = true },
			})
			helpers.assert_true(rawequal(f.items[2].of, boundary), "the exact declared record is handed back")
			helpers.assert_eq(f.builder.get_last_item_timings(),
				{ { id = "reload", ms = "menu_item.reload from 1" }, { id = "quit", ms = "menu_item.quit from 2" } })
			f.generate()
			helpers.assert_eq(f.take(), joined({ "boundary", "render top_level" }, FINISH), "the declaration is read once")
			helpers.assert_eq(f.builder.get_last_item_timings()[1].ms, "menu_item.reload from 3")
		end)
	end)

	helpers.it("answers no timing before a generation and keeps its caches on an invalidation", function()
		with_builder(function(f)
			helpers.assert_eq(f.builder.get_last_item_timings(), {})
			helpers.assert_eq(f.watch_made, { "Hotstrings", "hotstrings.title_status_watch_ms", { keep_without_dot = true } })
			f.generate()
			f.take()
			f.builder.invalidate_cache()
			f.generate()
			helpers.assert_eq(f.take()[1], "render top_level")
		end)
	end)

	helpers.it("names a declared row it cannot build", function()
		with_builder(function(f)
			helpers.assert_eq(f.rows_of("unheard_of"), {})
			helpers.assert_eq(f.take()[3], "error " .. LOG .. "No builder for top-level row 'unheard_of' — the entry is missing.")
		end)
	end)

	helpers.it("draws nothing when the declaration cannot be read, and reads it again", function()
		local refusal = { "factory", "error " .. LOG .. "Failed to load top_level from manifest — the tray has no row." }
		with_builder(function(f)
			f.no_receiver = true
			helpers.assert_eq(f.generate(), {})
			helpers.assert_eq(f.take(), refusal)
			f.no_receiver, f.declared = false, "text"
			helpers.assert_eq(f.generate(), {})
			helpers.assert_eq(f.take(), refusal)
			f.declared = nil
			helpers.assert_true(rawequal(f.generate(), f.rendered))
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Withdrawal =======
-- =============================
-- =============================

--- Withdraws the declaration, or one captured renderer function.
local function withdraw(f, kind)
	if kind == "declaration" then f.current = false else f.renderer[kind] = function() end end
end

helpers.describe("menu builder: a withdrawn declaration stops the build where it is", function()
	helpers.it("asks nothing once any captured function was replaced", function()
		for _, name in ipairs({ "top_level_separator_receiver", "render_rows", "get_array", "get_root" }) do
			with_builder(function(f)
				f.root.top_level = { { id = "reload" } }
				f.generate()
				f.take()
				withdraw(f, name)
				helpers.assert_eq(f.generate(), {})
				helpers.assert_eq(f.take(), {})
				helpers.assert_eq(#f.builder.get_last_item_timings(), 1, "the refused build timed nothing")
			end)
		end
	end)

	helpers.it("draws nothing from a kept declaration that is no longer current", function()
		with_builder(function(f)
			f.root.top_level = { { id = "reload" } }
			f.generate()
			f.take()
			f.current = false
			helpers.assert_eq(f.generate(), {})
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(f.builder.get_last_item_timings(), {})
		end)
	end)

	helpers.it("stops after the event that withdrew it", function()
		local cases = {
			{ at = "factory", lines = { "factory" } },
			{ at = "first", lines = { "factory", loaded(4), "first" } },
			{ at = "boundary", lines = { "factory", loaded(4), "first", "boundary" } },
			{ at = "render top_level", lines = { "factory", loaded(4), "first", "boundary", "second", "boundary", "render top_level" } },
			{ at = "hints", lines = joined({ "factory", loaded(4), "first", "boundary", "second", "boundary", "render top_level" }, FINISH) },
		}
		for _, kind in ipairs({ "declaration", "get_array" }) do
			for _, case in ipairs(cases) do
				with_builder(function(f)
					f.root.top_level = { { id = "apps" }, { id = "---" }, { id = "gestures" }, { id = "---" } }
					f.mods = { apps = { build = function() f.event("first"); return {} end },
						gestures = { build = function() f.event("second"); return {} end } }
					f.logger.debug = function(source, message, ...)
						if message:find("Top level", 1, true) then f.note("debug " .. source .. ": " .. message:format(...)) end
					end
					f.on[case.at] = function() withdraw(f, kind) end
					helpers.assert_eq(f.generate(), {}, kind .. " at " .. case.at)
					helpers.assert_eq(f.take(), case.lines, kind .. " at " .. case.at)
				end)
			end
			with_builder(function(f)
				f.root.top_level = { { id = "---" } }
				f.on.boundary = function() withdraw(f, kind) end
				helpers.assert_eq(f.generate(), {})
				helpers.assert_eq(f.take(), { "factory", loaded(1), "boundary" }, "nothing is rendered")
			end)
		end
	end)
end)

helpers.describe("menu builder: a declaration withdrawn before or after its rows", function()
	helpers.it("reads no declaration once an owner loaded for the rows replaced the renderer", function()
		local OWNER = "menu.ui.builder.accessibility_rows"
		helpers.with_stub_scope({ OWNER }, function()
			with_builder(function(f)
				f.root.top_level = { { id = "reload" } }
				package.loaded[OWNER] = setmetatable({}, { __index = function() withdraw(f, "get_array") end })
				helpers.assert_eq(f.generate(), {})
				helpers.assert_eq(f.take(), {})
			end)
		end)
	end)

	helpers.it("times nothing when the last row's build withdrew the declaration", function()
		for _, kind in ipairs({ "declaration", "get_array" }) do
			with_builder(function(f)
				f.root.top_level = { { id = "apps" } }
				f.mods.apps = { build = function() withdraw(f, kind); return {} end }
				helpers.assert_eq(f.generate(), {})
				helpers.assert_eq(f.builder.get_last_item_timings(), {}, kind)
			end)
		end
	end)

	helpers.it("blames no unreadable declaration on a renderer replaced meanwhile", function()
		with_builder(function(f)
			f.no_receiver = true
			f.on.factory = function() withdraw(f, "get_array") end
			helpers.assert_eq(f.generate(), {})
			helpers.assert_eq(f.take(), { "factory" })
		end)
	end)
end)

helpers.describe("menu builder: a withdrawn declaration stops the build where it is", function()
	helpers.it("does not keep a declaration withdrawn while it was read", function()
		with_builder(function(f)
			f.on.factory = function() f.current = false end
			f.generate()
			f.current, f.on.factory = true, nil
			f.take()
			helpers.assert_true(rawequal(f.generate(), f.rendered))
			helpers.assert_eq(f.take()[1], "factory")
		end)
	end)

	helpers.it("draws nothing when a declared boundary is refused", function()
		with_builder(function(f)
			f.root.top_level = { { id = "---" }, { id = "reload" } }
			f.no_boundary = true
			helpers.assert_eq(f.generate(), {})
			helpers.assert_eq(f.take(), { "factory", loaded(2), "boundary" })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Finished Root =======
-- ================================
-- ================================

helpers.describe("menu builder: finishing the rendered root", function()
	helpers.it("hands each step the finished rows, the font and the hinted titles", function()
		with_builder(function(f)
			local font = { name = "Luciole", size = 13 }
			f.answers.font = font
			f.ctx.script_control = { "control" }
			f.generate()
			helpers.assert_eq(f.take(), joined({ "factory", loaded(0), "render top_level" }, FINISH, { "restyle" }))
			local parts = f.compositions.macos_download_root
			helpers.assert_eq(parts.download, {})
			for step, rows in pairs({ preview = f.previewed.rows, badge = f.badge.rows, hints = f.hinted.rows, font = f.restyled[1] }) do
				helpers.assert_true(rawequal(rows, f.rendered), step)
			end
			helpers.assert_true(rawequal(parts.body, f.rendered), "the download composition takes the finished rows")
			helpers.assert_true(rawequal(f.measured_in, font) and rawequal(f.previewed.font, font))
			helpers.assert_true(rawequal(f.previewed.control, f.ctx.script_control))
			helpers.assert_true(rawequal(f.badge.ctx, f.ctx))
			helpers.assert_eq(f.badge.drawn, "drawn titles")
			helpers.assert_true(rawequal(f.hinted.control, f.ctx.script_control))
			helpers.assert_eq(f.hinted.layout, { font = font, column = 120 })
			helpers.assert_eq(f.restyled[2], { font_attributes = font })
		end)
	end)

	helpers.it("places the running download first", function()
		with_builder(function(f)
			f.ctx.llm_handler = { build_download_item = function() return "download" end }
			f.generate()
			helpers.assert_eq(f.compositions.macos_download_root.download, { "download" })
			f.ctx.llm_handler.build_download_item = function() end
			f.generate()
			helpers.assert_eq(f.compositions.macos_download_root.download, {})
			for _, handler in ipairs({ 5, {}, { build_download_item = "text" } }) do
				f.ctx.llm_handler = handler
				helpers.assert_true(rawequal(f.generate(), f.rendered))
				helpers.assert_eq(f.compositions.macos_download_root.download, {})
			end
		end)
	end)

	helpers.it("reports a refused download composition and goes on", function()
		local refusal = "error " .. LOG .. "Declared download root composition refused."
		with_builder(function(f)
			f.refused.macos_download_root = true
			f.generate()
			helpers.assert_eq(f.take()[5], refusal)
			f.refused.macos_download_root, f.answers.composed = nil, 1
			f.generate()
			helpers.assert_eq(f.take()[3], refusal)
		end)
	end)

	helpers.it("draws the menu without the step that raised", function()
		for _, case in ipairs({
			{ step = "font", line = "Error naming the menu's reading font: broken." },
			{ step = "measure", line = "Error handing the reading font to the canvas badge: broken." },
			{ step = "preview", line = "Error previewing the tray shortcut hints: broken." },
			{ step = "badge", line = "Error building canvas badge: broken." },
			{ step = "restyle", line = "Error drawing the menu in the reading font: broken.", font = { name = "F" } },
			{ step = "download", line = "Error building LLM download item: broken." },
		}) do
			with_builder(function(f)
				f.answers.font = case.font
				f.answers[case.step] = { raises = "broken" }
				if case.step == "download" then
					f.ctx.llm_handler = { build_download_item = function() error("broken", 0) end }
				end
				helpers.assert_true(rawequal(f.generate(), f.rendered), case.step)
				local errors = {}
				for _, line in ipairs(f.take()) do if line:sub(1, 6) == "error " then errors[#errors + 1] = line end end
				helpers.assert_eq(errors, { "error " .. LOG .. case.line })
				if case.step == "font" then helpers.assert_eq({ f.measured_in, f.previewed.font, f.restyled }, {}) end
				if case.step == "preview" then helpers.assert_eq(f.badge.drawn, nil) end
				if case.step == "badge" then helpers.assert_eq(f.hinted.layout, {}) end
			end)
		end
	end)
end)

helpers.describe("menu builder: finishing the rendered root", function()
	helpers.it("ends the hints on the pill's image only when it was published", function()
		with_builder(function(f)
			f.answers.badge = false
			f.generate()
			helpers.assert_eq(f.hinted.layout, {})
			f.answers.badge = { raises = 77 }
			f.generate()
			helpers.assert_eq(f.hinted.layout, {}, "a raised number is no width")
		end)
	end)

	helpers.it("toggles the pause from the pill, whatever part of the control answers", function()
		with_builder(function(f)
			f.ctx.script_control = {
				toggle_script_control = function() f.note("toggle script"); error("refused", 0) end,
				toggle = function() f.note("toggle"); error("refused", 0) end,
			}
			f.generate()
			f.take()
			f.badge.click()
			helpers.assert_eq(f.take(), { "toggle script", "toggle" })
			f.ctx.script_control = {}
			f.badge.click()
			f.ctx.script_control = nil
			f.badge.click()
			helpers.assert_eq(f.take(), {})
		end)
	end)
end)
