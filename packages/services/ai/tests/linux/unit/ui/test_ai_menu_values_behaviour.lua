--- tests/unit/ai/ui/test_ai_menu_values_behaviour.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Values Behaviour
--- DESCRIPTION:
--- The display, navigation chord and generation value rows of the AI submenu:
--- what each click writes and what a refusal leaves unchanged.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local head = World.head
local find = World.find
local must = World.must
local choice = World.choice
local with_menu = World.with_menu
local DEFAULT_CONFIG = World.DEFAULT_CONFIG

local function profiles(w) return w.settings("profile_settings") end

local function display(w) return must(w.build(), tr("menu.llm.display_menu_title")) end

local function settings(w) return w.settings("display_settings") end

local MULTI = "[llm]\nenabled = true\n[llm.profiles]\nnum_predictions = 3\n"

local SWITCHES = {
	{ key = "menu.llm.show_info_bar", name = "show_info_bar", checked = function(v) return v end },
	{ key = "menu.llm.show_streaming", name = "streaming", checked = function(v) return v end },
	{ key = "menu.llm.show_all_at_once", name = "streaming_multi", checked = function(v) return not v end },
}

helpers.describe("AI submenu (linux): the display group", function()
	for _, switch in ipairs(SWITCHES) do
		helpers.it("flips " .. switch.name .. " and redraws", function()
			with_menu({ config = MULTI }, function(w)
				local before = settings(w).get(switch.name)
				local row = must(display(w).menu, tr(switch.key))
				helpers.assert_eq(row.checked, switch.checked(before))
				helpers.assert_nil(row.disabled)
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq(settings(w).get(switch.name), not before)
				helpers.assert_eq(w.changed, 1)
				helpers.assert_eq(must(display(w).menu, tr(switch.key)).checked, switch.checked(not before))
			end)
		end)
		helpers.it("keeps " .. switch.name .. " when the file refuses the write", function()
			with_menu({ config = MULTI }, function(w)
				local row = must(display(w).menu, tr(switch.key))
				helpers.assert_eq(w.refuse_writes(function() return row.fn() end), false)
				helpers.assert_eq(w.changed, 0)
				helpers.assert_eq(w.text(), MULTI)
			end)
		end)
	end

	helpers.it("refuses retained streaming and info-bar clicks after a source change", function()
		for _, key in ipairs({ "menu.llm.show_info_bar", "menu.llm.show_streaming" }) do
			with_menu({ config = MULTI }, function(w)
				local row = must(display(w).menu, tr(key))
				helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
				local before = w.text()
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(w.text(), before)
				helpers.assert_eq(w.changed, 0)
			end)
		end
	end)

	helpers.it("greys the token streaming of a backend without partial frames", function()
		with_menu({ config = "[llm]\nenabled = true\n[llm.models]\nselected_backend = \"api\"\n",
			before = function(w) w.backend = "api" end }, function(w)
			local row = must(display(w).menu, tr("menu.llm.show_streaming"))
			helpers.assert_eq(row.disabled, true)
			helpers.assert_eq(row.checked, false)
		end)
	end)

	helpers.it("greys streaming and info bar when the saved switch is not the running one", function()
		with_menu({ config = "[llm]\nenabled = false\n" }, function(w)
			local rows = display(w).menu
			helpers.assert_eq(must(rows, tr("menu.llm.show_streaming")).disabled, true)
			helpers.assert_eq(must(rows, tr("menu.llm.show_info_bar")).disabled, true)
		end)
	end)

	helpers.it("greys streaming when the engine publishes no revision", function()
		with_menu({ without = { "streaming_revision" } }, function(w)
			local rows = display(w).menu
			helpers.assert_eq(must(rows, tr("menu.llm.show_streaming")).disabled, true)
			helpers.assert_eq(must(rows, tr("menu.llm.show_info_bar")).disabled, true)
		end)
	end)

	helpers.it("refuses show-all for a single suggestion", function()
		with_menu({ config = "[llm]\nenabled = true\n[llm.profiles]\nnum_predictions = 1\n" }, function(w)
			local row = must(display(w).menu, tr("menu.llm.show_all_at_once"))
			helpers.assert_eq(row.disabled, true)
		end)
	end)
end)

helpers.describe("AI submenu (linux): the display group, part 2", function()
	helpers.it("refuses a retained show-all once the AI went off", function()
		with_menu({ config = MULTI }, function(w)
			local row = must(display(w).menu, tr("menu.llm.show_all_at_once"))
			w.enabled = false
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(w.text(), MULTI)
		end)
	end)

	helpers.it("chooses the indentation of the selected suggestion", function()
		with_menu({ config = MULTI }, function(w)
			local row = must(display(w).menu, head("menu.llm.indent_label"))
			local values = settings(w).indent_values()
			helpers.assert_eq(#row.menu, #values)
			helpers.assert_eq(row.menu[5].checked, true)
			helpers.assert_eq(row.menu[2].fn(), true)
			helpers.assert_eq(settings(w).get("pred_indent"), values[2])
			helpers.assert_eq(w.changed, 1)
			row = must(display(w).menu, head("menu.llm.indent_label"))
			helpers.assert_eq(row.menu[2].checked, true)
		end)
	end)

	helpers.it("refuses a retained or unsaved indentation", function()
		with_menu({ config = MULTI }, function(w)
			local row = must(display(w).menu, head("menu.llm.indent_label"))
			helpers.assert_eq(w.refuse_writes(function() return row.menu[2].fn() end), false)
			helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
			local before = w.text()
			helpers.assert_eq(row.menu[3].fn(), false)
			helpers.assert_eq(w.text(), before)
			helpers.assert_eq(w.changed, 0)
		end)
	end)
end)

local function chords(w, key)
	return must(must(w.build(), tr("menu.llm.nav_menu_title")).menu, head(key))
end

local names = function(modifiers)
	return require("platform.input.keycodes.key_names").modifiers_label(modifiers, "linux", tr)
end

helpers.describe("AI submenu (linux): the navigation chords", function()
	helpers.it("reads each chord as its key names and ticks the stored one", function()
		with_menu({ config = "[llm]\nenabled = true\n" }, function(w)
			local settings = w.settings("navigation_settings")
			helpers.assert_eq(settings.set_navigation({ "ctrl", "shift" }), true)
			helpers.assert_eq(settings.set({ "alt" }), true)
			local nav, val = chords(w, "menu.llm.nav_label"), chords(w, "menu.llm.val_label")
			helpers.assert_contains(nav.title, " — " .. names({ "ctrl", "shift" }))
			helpers.assert_eq(val.title, string.format(tr("menu.llm.val_label"), names({ "alt" })))
			for _, pair in ipairs({ { nav, names({ "ctrl", "shift" }) }, { val, names({ "alt" }) } }) do
				for _, row in ipairs(pair[1].menu) do
					helpers.assert_eq(row.checked, row.title == pair[2], row.title)
				end
			end
		end)
	end)

	helpers.it("stores a chosen chord and redraws", function()
		with_menu({}, function(w)
			local settings = w.settings("navigation_settings")
			local nav = chords(w, "menu.llm.nav_label")
			helpers.assert_eq(choice(nav, names({ "ctrl" })).fn(), true)
			helpers.assert_eq(settings.get_navigation(), { "ctrl" })
			local val = chords(w, "menu.llm.val_label")
			helpers.assert_eq(choice(val, names({ "alt" })).fn(), true)
			helpers.assert_eq(settings.get(), { "alt" })
			helpers.assert_eq(w.changed, 2)
			helpers.assert_eq(choice(chords(w, "menu.llm.val_label"), tr("menu.settings.no_modifier")).fn(), true)
			helpers.assert_eq(settings.get(), {})
			helpers.assert_eq(choice(chords(w, "menu.llm.nav_label"), tr("menu.llm.arrows_only")).fn(), true)
			helpers.assert_eq(settings.get_navigation(), {})
		end)
	end)

	helpers.it("reports a chord that was not saved", function()
		with_menu({}, function(w)
			local row = choice(chords(w, "menu.llm.nav_label"), names({ "ctrl" }))
			local shown = {}
			require("settings.engine.publication.save_failure").present = function(translate, show) shown[#shown + 1] = { translate, show } end
			helpers.assert_eq(w.refuse_writes(function() return row.fn() end), false)
			helpers.assert_eq(#shown, 1)
			helpers.assert_true(rawequal(shown[1][1], i18n_safe))
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("treats a setter that raises as not saved", function()
		with_menu({}, function(w)
			local settings = w.settings("navigation_settings")
			local set = settings.set
			settings.set = function() error("broken owner") end
			local row = choice(chords(w, "menu.llm.val_label"), names({ "alt" }))
			local shown = 0
			require("settings.engine.publication.save_failure").present = function() shown = shown + 1 end
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(shown, 1)
			helpers.assert_eq(w.changed, 0)
			settings.set = set
		end)
	end)
end)

local function settings(w) return w.settings("settings") end

helpers.describe("AI submenu (linux): the generation values", function()
	helpers.it("ticks and writes a suggestion count", function()
		with_menu({}, function(w)
			local row = must(w.build(), head("menu.llm.num_predictions_label"))
			helpers.assert_eq(row.title, string.format(tr("menu.llm.num_predictions_label"), 3))
			helpers.assert_eq(row.menu[3].checked, true)
			helpers.assert_eq(row.menu[4].checked, false)
			helpers.assert_eq(row.menu[7].fn(), true)
			helpers.assert_eq(profiles(w).get("num_predictions"), 7)
			helpers.assert_eq(w.changed, 1)
			helpers.assert_eq(row.menu[10].fn == nil, false)
		end)
	end)

	helpers.it("labels, ticks and writes each numeric value", function()
		with_menu({}, function(w)
			local rows = w.build()
			local temperature = must(rows, tr("menu.llm.generation.temperature"))
			helpers.assert_eq(temperature.title,
				tr("menu.llm.generation.temperature") .. " — " .. tostring(settings(w).get("temperature")))
			local min_words = must(rows, head("menu.llm.min_words_label"))
			helpers.assert_eq(min_words.title, string.format(tr("menu.llm.min_words_label"), settings(w).get("min_words")))
			local max_words = must(rows, head("menu.llm.max_words_label"))
			helpers.assert_eq(max_words.title, string.format(tr("menu.llm.max_words_label"), settings(w).get("max_words")))
			local context = must(rows, tr("menu.llm.generation.context_length"))
			helpers.assert_eq(context.title,
				tr("menu.llm.generation.context_length") .. " — " .. tostring(settings(w).get("context_length")))
			helpers.assert_eq(choice(temperature, "0.5").fn(), true)
			helpers.assert_eq(settings(w).get("temperature"), 0.5)
			local again = must(w.build(), tr("menu.llm.generation.temperature"))
			helpers.assert_eq(choice(again, "0.5").checked, true)
			helpers.assert_eq(choice(again, "0.1").checked, false)
		end)
	end)

	helpers.it("asks for another value under the setting's own caption", function()
		with_menu({}, function(w)
			local rows = w.build()
			for _, setting in ipairs({
				{ name = "temperature", key = "menu.llm.generation.temperature" },
				{ name = "context_length", key = "menu.llm.generation.context_length" },
			}) do
				local row = must(rows, tr(setting.key))
				row.menu[#row.menu].fn()
				local spec = w.numeric[#w.numeric].spec
				helpers.assert_eq(spec.title, tr(setting.key))
				helpers.assert_eq(spec.key, "llm.generation." .. setting.name)
				helpers.assert_eq(spec.value, settings(w).get(setting.name))
				helpers.assert_eq(spec.default,
					require("menu.engine.manifest_reader").default_for("llm.generation." .. setting.name))
			end
		end)
	end)
end)

local CHECKS = {
	{ key = "menu.llm.auto_raise_temp", name = "auto_raise_temp" },
	{ key = "menu.llm.reset_on_nav", name = "reset_on_nav" },
}

helpers.describe("AI submenu (linux): the generation values, part 2", function()
	for _, check in ipairs(CHECKS) do
		helpers.it("flips " .. check.name .. " and redraws", function()
			with_menu({}, function(w)
				local before = settings(w).get(check.name)
				local row = find(w.build(), head(check.key)) or find(w.build(), "  " .. head(check.key))
				helpers.assert_true(row ~= nil, check.key)
				helpers.assert_eq(row.checked, before)
				helpers.assert_nil(row.disabled)
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq(settings(w).get(check.name), not before)
				helpers.assert_eq(w.changed, 1)
			end)
		end)
		helpers.it("keeps " .. check.name .. " when the AI went off or the write failed", function()
			with_menu({}, function(w)
				local row = find(w.build(), head(check.key)) or find(w.build(), "  " .. head(check.key))
				helpers.assert_eq(w.refuse_writes(function() return row.fn() end), false)
				w.enabled = false
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(w.text(), DEFAULT_CONFIG)
				helpers.assert_eq(w.changed, 0)
			end)
		end)
	end

	helpers.it("offers the temperature raise only from two suggestions", function()
		for count, greyed in pairs({ [1] = true, [2] = false }) do
			with_menu({ config = "[llm]\nenabled = true\n[llm.profiles]\nnum_predictions = " .. count .. "\n" }, function(w)
				local rows = w.build()
				local row = find(rows, head("menu.llm.auto_raise_temp")) or find(rows, "  " .. head("menu.llm.auto_raise_temp"))
				helpers.assert_eq(row.disabled == true, greyed, "count " .. count)
			end)
		end
	end)

	helpers.it("greys the two checks while the AI is off", function()
		with_menu({ enabled = false, config = "[llm]\nenabled = false\n" }, function(w)
			local rows = w.build()
			for _, check in ipairs(CHECKS) do
				local row = find(rows, head(check.key)) or find(rows, "  " .. head(check.key))
				helpers.assert_eq(row.disabled, true, check.name)
			end
			helpers.assert_eq(must(rows, head("menu.llm.num_predictions_label")).disabled, true)
		end)
	end)
end)
