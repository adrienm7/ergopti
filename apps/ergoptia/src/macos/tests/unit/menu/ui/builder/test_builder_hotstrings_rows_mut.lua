--- tests/unit/menu/ui/builder/test_builder_hotstrings_rows_mut.lua

--- ==============================================================================
--- MODULE: Menu Builder Hotstrings Rows
--- DESCRIPTION:
--- The second half of the Hotstrings builder suite: what the menu is rendered
--- from, its commands and its live status.
--- ==============================================================================

local helpers = require("tests.helpers")

local with_builder = require("tests.support.menu.builder_world_mut").with_builder

local Shared = require("tests.support.menu.builder_hotstrings_world_mut")
local LOG = Shared.LOG
local hotstrings = Shared.hotstrings
local build = Shared.build





-- ================================
-- ================================
-- ======= 3/ Declared Rows =======
-- ================================
-- ================================

helpers.describe("menu builder: what the Hotstrings menu is rendered from", function()
	helpers.it("draws no row without its module, its declaration or any content", function()
		with_builder(function(f)
			helpers.assert_eq(f.rows_of("hotstrings"), {})
			helpers.assert_contains(table.concat(f.take(), "\n"),
				"warn " .. LOG .. "Hotstrings module missing — submenu ignored.")
			hotstrings(f)
			f.refused["receiver top_level hotstrings"] = true
			helpers.assert_eq(f.rows_of("hotstrings"), {})
			helpers.assert_eq(f.counted, nil, "an undeclared row counts nothing")
			f.refused = {}
			f.take()
			for _, answer in ipairs({ {}, false }) do
				f.answers["build hotstrings_menu"] = answer
				helpers.assert_eq(f.rows_of("hotstrings"), {})
				helpers.assert_contains(table.concat(f.take(), "\n"),
					"warn " .. LOG .. "Hotstrings submenu is empty — ignored.")
			end
			helpers.assert_eq(f.watches, {})
			f.answers = {}
			f.refused["parent hotstrings"] = true
			helpers.assert_eq(f.rows_of("hotstrings"), {})
		end)
	end)

	helpers.it("draws no row without a renderer to build it", function()
		for _, renderer in ipairs({ "none", "broken" }) do
			with_builder(function(f)
				hotstrings(f)
				if renderer == "none" then f.renderer.build = nil
				else
					local kept = f.renderer
					f.mods.hotstrings.build_custom = function() package.loaded["menu.engine.manifest_menu"] = nil end
					package.preload["menu.engine.manifest_menu"] = function()
						package.loaded["menu.engine.manifest_menu"] = kept
						error("broken", 0)
					end
				end
				f.rows_of("hotstrings")
				package.preload["menu.engine.manifest_menu"] = nil
				helpers.assert_eq(f.built.hotstrings_menu, nil)
				local text = table.concat(f.take(), "\n")
				helpers.assert_contains(text, "error " .. LOG .. "Manifest renderer unavailable — the hotstrings submenu has no row.")
				helpers.assert_contains(text, "debug " .. LOG .. "Building hotstrings submenu…")
			end)
		end
	end)

	helpers.it("hangs the rendered rows under the declared parent with its tick and total", function()
		with_builder(function(f)
			hotstrings(f)
			f.ctx.state.keymap, f.status, f.answers["build hotstrings_menu"] = true, "unreachable", { "first", "second" }
			local row, built, count = build(f)
			helpers.assert_eq(count, 1)
			helpers.assert_eq(row, { group = "hotstrings", menu = "top_level", child = { "first", "second" }, status = "unreachable",
				getters = { hotstrings_enabled = true, hotstrings_parent_total = 10, hotstrings_parent_count_present = true } })
			helpers.assert_eq({ built.category, built.actions }, { "Hotstrings", nil })
			helpers.assert_eq(built.ctx.state_getters.hotstrings_enabled(), true)
			f.ctx.state.keymap = 1
			row, built = build(f)
			helpers.assert_eq(row.getters.hotstrings_enabled, nil)
			helpers.assert_eq(built.ctx.state_getters.hotstrings_enabled(), false)
		end)
	end)
end)

helpers.describe("menu builder: what the Hotstrings menu is rendered from", function()
	helpers.it("counts the section headers and keeps the caller's context", function()
		with_builder(function(f)
			hotstrings(f)
			f.ctx.marker, f.ctx.state_getters = "context", { own = "own getter" }
			f.texts["menu.hotstrings.header_common_count"] = "Common %s"
			f.texts["menu.hotstrings.header_personal_count"] = "Personal %s"
			f.texts["menu.extensions.header"] = "Extensions"
			local _, built = build(f)
			helpers.assert_eq({ built.ctx.marker, built.ctx.state_getters.own }, { "context", "own getter" })
			helpers.assert_eq({ built.ctx.section_label("menu.hotstrings.header_common"),
				built.ctx.section_label("menu.hotstrings.personal_header"), built.ctx.section_label("menu.extensions.header"),
				built.ctx.section_label("other") }, { "[Common #1]", "[Personal #2]", "[Extensions]" })
			for _, field in ipairs({ "has_ext", "has_ergopti" }) do
				f.counts.has_ext, f.counts.has_ergopti = false, false
				f.counts[field] = true
				_, built = build(f)
				helpers.assert_eq(built.ctx.section_label("menu.extensions.header"), "[Extensions (#7)]")
			end
		end)
	end)

	helpers.it("answers each declared list from its owner", function()
		with_builder(function(f)
			local custom
			hotstrings(f, { build_custom = function(ctx, counts)
				helpers.assert_true(rawequal(ctx, f.ctx) and rawequal(counts, f.counts))
				return custom
			end })
			--- An owner method that checks its context and answers its name.
			local function from(name)
				return function(ctx)
					helpers.assert_true(rawequal(ctx, f.ctx))
					return name
				end
			end
			f.provide({
				["hotstrings.ui.menu.language_rows"] = { typed_languages = from("typed"), disabled_entries = from("entries"),
					disabled_apps = from("apps"), personal_only_apps = from("personal apps") },
				["dictionary.menu_rows"] = { languages = from("dictionary"), next_word = from("models"), group = function(ctx, renderer)
					helpers.assert_true(rawequal(ctx, f.ctx) and rawequal(renderer, f.renderer))
					return "dictionary group"
				end },
				["hotstrings.ui.menu.typography_rows"] = { group = function(ctx, renderer)
					helpers.assert_true(rawequal(ctx, f.ctx) and rawequal(renderer, f.renderer))
					return "typography group"
				end },
			})
			local _, built = build(f)
			for name, answer in pairs({ hotstring_typed_languages = "typed", hotstring_disabled_entries = "entries",
				hotstring_disabled_apps = "apps", hotstring_personal_only_apps = "personal apps",
				hotstring_dictionary_languages = "dictionary", hotstring_dictionary_next_word = "models",
				hotstring_personal = {}, hotstring_categories_dynamic = {} }) do
				helpers.assert_eq(built.providers[name](), answer, name)
			end
			helpers.assert_eq(built.groups.hotstrings_dictionary(), "dictionary group")
			helpers.assert_eq(built.groups.hotstrings_typography(), "typography group")
			custom = { label = "custom" }
			_, built = build(f)
			helpers.assert_eq(built.providers.hotstring_personal(), { { label = "custom" } })
			f.take()
			f.mods.hotstrings.build_custom = function() error("broken", 0) end
			_, built = build(f)
			helpers.assert_eq(built.providers.hotstring_personal(), {})
			helpers.assert_contains(table.concat(f.take(), "\n"),
				"error " .. LOG .. "Build error for \"hotstrings.build_custom\": broken")
		end)
	end)
end)

helpers.describe("menu builder: what the Hotstrings menu is rendered from", function()
	helpers.it("builds the parameters group from the management rows", function()
		with_builder(function(f)
			hotstrings(f)
			local _, built = build(f)
			helpers.assert_eq(built.groups.hotstrings_params("context"), nil)
			local answer = { menu = { "row" }, disabled = true, label = "unused" }
			f.mods.hotstrings.build_management = function(ctx)
				helpers.assert_eq(ctx, "context")
				return answer
			end
			helpers.assert_eq(built.groups.hotstrings_params("context"), { menu = { "row" }, disabled = true })
			answer = nil
			helpers.assert_eq(built.groups.hotstrings_params("context"), nil)
			f.take()
			f.mods.hotstrings.build_management = function() error("broken", 0) end
			helpers.assert_eq(built.groups.hotstrings_params("context"), nil)
			helpers.assert_eq(f.take(), { "error " .. LOG .. "Build error for \"hotstrings.build_management\": broken" })
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 4/ Commands =======
-- ===========================
-- ===========================

helpers.describe("menu builder: the Hotstrings commands", function()
	helpers.it("switches the engine, saves, notifies and repaints", function()
		for _, on in ipairs({ true, false }) do
			with_builder(function(f)
				hotstrings(f)
				f.ctx.state.keymap = on
				f.ctx.save_prefs = function() f.note("save"); return f.saves end
				f.ctx.notify_feature = function(name, enabled) f.note("notify " .. name .. " " .. tostring(enabled)) end
				f.ctx.updateMenu = function() f.note("update") end
				f.saves = true
				local _, built = build(f)
				local toggle = built.ctx.commands.hotstrings_toggle
				local switched = on and "stop disable hotstrings" or "start enable hotstrings"
				f.take()
				helpers.assert_eq(toggle(), true)
				helpers.assert_true(rawequal(f.switched_ctx, f.ctx))
				helpers.assert_eq(f.take(), { switched, "save", "notify notify.hotstrings " .. tostring(not on), "update" })
				f.saves = 1
				helpers.assert_eq(toggle(), false)
				helpers.assert_eq(f.take(), { switched, "save" })
				f.started = false
				helpers.assert_eq(toggle(), false)
				helpers.assert_eq(f.take(), { switched })
				f.ctx.paused = true
				helpers.assert_eq(toggle(), false)
				helpers.assert_eq(f.take(), { "warn " .. LOG .. "Hotstrings switch refused: the script is paused." })
			end)
		end
	end)

	helpers.it("(leave-text-alone) turns the text's switch over and ticks its row", function()
		with_builder(function(f)
			hotstrings(f)
			local on = false
			f.provide({ ["hotstrings.engine.matcher.quiet_typing"] = {
				toggle = function() on = not on; return on end, is_on = function() return on end } })
			local _, built = build(f)
			helpers.assert_eq(built.ctx.state_getters.leave_text_alone_on(), false)
			for _, state in ipairs({ true, false }) do
				helpers.assert_eq(built.ctx.commands.leave_text_alone(), true, "off is no refusal")
				helpers.assert_eq(built.ctx.state_getters.leave_text_alone_on(), state)
			end
		end)
	end)

	helpers.it("opens the palette and runs the two scope commands", function()
		with_builder(function(f)
			hotstrings(f)
			f.provide({ ["core.ui.engine.window_opener"] = function(module) return function() return "opens " .. module end end })
			local _, built = build(f)
			local commands = built.ctx.commands
			helpers.assert_eq(commands.hotstring_palette_open(), "opens hotstrings.ui.hotstring_palette")
			helpers.assert_eq(commands.learned_words_open(), "opens dictionary.engine.learned_words_window")
			helpers.assert_eq(commands.gif_search_open(), "opens keyboard.engine.gifs.window")
			for command, mode in pairs({ scope_restore = "recommended", scope_clear = "clear" }) do
				f.ctx.apply_preference_scope = nil
				helpers.assert_eq(commands[command](), false)
				for answer, committed in pairs({ [true] = true, [1] = false }) do
					f.ctx.apply_preference_scope = function(...)
						helpers.assert_eq({ ... }, { "hotstrings", mode })
						return answer
					end
					helpers.assert_eq(commands[command](), committed)
				end
			end
		end)
	end)
end)





-- =========================
-- =========================
-- ======= 5/ Status =======
-- =========================
-- =========================

helpers.describe("menu builder: the live Hotstrings status", function()
	helpers.it("greys the declared row of each condition that holds", function()
		for _, case in ipairs({
			{ signature = "taps_down,focus_unchecked", taps = true, focus = true }, { signature = "taps_down", taps = true },
			{ signature = "focus_unchecked", focus = true }, {},
		}) do
			with_builder(function(f)
				hotstrings(f)
				f.signature = case.signature
				local _, built = build(f)
				local taps, focus = built.providers.hotstrings_taps_down, built.providers.hotstrings_focus_unchecked
				helpers.assert_eq(taps(), case.taps and { { status = "taps_down", of = "hotstrings_menu.hotstrings_taps_down" } } or {})
				helpers.assert_eq(focus(),
					case.focus and { { status = "focus_unchecked", of = "hotstrings_menu.hotstrings_focus_unchecked" } } or {})
				f.refused = { taps_down = true, focus_unchecked = true }
				helpers.assert_eq({ taps(), focus() }, { {}, {} })
			end)
		end
	end)

	helpers.it("watches the conditions it painted and reads them again live", function()
		with_builder(function(f)
			hotstrings(f)
			build(f)
			helpers.assert_eq(f.watches, {}, "nothing repaints without an owner")
			f.ctx.keymap, f.ctx.updateMenu = { "engine" }, function() end
			f.status, f.signature = "unreachable", "taps_down"
			build(f)
			local watch = f.watches[1]
			helpers.assert_eq({ #f.watches, watch.painted }, { 1, "taps_down" })
			helpers.assert_true(rawequal(watch.repaint, f.ctx.updateMenu))
			f.signature = "focus_unchecked"
			helpers.assert_eq(watch.read(), "focus_unchecked")
			helpers.assert_true(rawequal(f.status_asked.keymap, f.ctx.keymap))
			for value, paused in pairs({ [true] = true, [1] = false }) do
				f.ctx.is_paused, f.ctx.paused = nil, value
				watch.read()
				helpers.assert_eq(f.status_asked.paused, paused)
				f.ctx.is_paused, f.ctx.paused = function() return value end, not paused
				watch.read()
				helpers.assert_eq(f.status_asked.paused, paused, "the live pause wins over the painted one")
			end
		end)
	end)
end)
