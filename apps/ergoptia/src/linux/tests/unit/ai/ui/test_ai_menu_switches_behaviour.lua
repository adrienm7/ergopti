--- tests/unit/ai/ui/test_ai_menu_switches_behaviour.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Switches Behaviour
--- DESCRIPTION:
--- The trigger checks, the privacy filters and the excluded applications rows of
--- the AI submenu, clicked against the real settings owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ai_menu_world")
local tr = World.tr
local head = World.head
local must = World.must
local choice = World.choice
local with_menu = World.with_menu
local DEFAULT_CONFIG = World.DEFAULT_CONFIG
local write_file = World.write_file

local SWITCHES = {
	{ key = "menu.llm.instant_on_word_end", name = "instant_on_word_end" },
	{ key = "menu.llm.after_hotstring", name = "after_hotstring" },
	{ key = "menu.llm.inline_autotype", name = "inline_autotype" },
}

helpers.describe("AI submenu (linux): the trigger switches", function()
	for _, switch in ipairs(SWITCHES) do
		helpers.it("flips " .. switch.name .. " and redraws", function()
			with_menu({}, function(w)
				local settings = w.settings("trigger_settings")
				local before = settings.get(switch.name)
				local row = must(w.build(), tr(switch.key))
				helpers.assert_eq(row.checked, before)
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq(settings.get(switch.name), not before)
				helpers.assert_eq(w.changed, 1)
				local again = must(w.build(), tr(switch.key))
				helpers.assert_eq(again.checked, not before)
			end)
		end)
		helpers.it("keeps " .. switch.name .. " when the AI went off after the menu was drawn", function()
			with_menu({}, function(w)
				local row = must(w.build(), tr(switch.key))
				w.enabled = false
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(w.text(), DEFAULT_CONFIG)
				helpers.assert_eq(w.changed, 0)
			end)
		end)
		helpers.it("does not claim " .. switch.name .. " when the file refuses the write", function()
			with_menu({}, function(w)
				local row = must(w.build(), tr(switch.key))
				helpers.assert_eq(w.refuse_writes(function() return row.fn() end), false)
				helpers.assert_eq(w.changed, 0)
				helpers.assert_eq(#w.notices, 1)
			end)
		end)
	end

	helpers.it("chooses what a shown hotstring bubble does to a prediction", function()
		with_menu({}, function(w)
			local parent = must(w.build(), head("menu.llm.while_hotstring_tooltip"))
			local wait, both = parent.menu[1], parent.menu[2]
			helpers.assert_eq(wait.checked, true)
			helpers.assert_eq(wait.fn(), false, "the choice already in force writes nothing")
			helpers.assert_eq(w.text(), DEFAULT_CONFIG)
			helpers.assert_eq(both.fn(), true)
			helpers.assert_eq(w.changed, 1)
			helpers.assert_eq(w.settings("trigger_settings").get("while_hotstring_tooltip"), "both")
		end)
	end)

	helpers.it("keeps the bubble choice when the AI is off or the write is refused", function()
		with_menu({}, function(w)
			local both = must(w.build(), head("menu.llm.while_hotstring_tooltip")).menu[2]
			w.enabled = false
			helpers.assert_eq(both.fn(), false)
			w.enabled = true
			helpers.assert_eq(w.refuse_writes(function() return both.fn() end), false)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(w.settings("trigger_settings").get("while_hotstring_tooltip"), "wait")
		end)
	end)
end)

local PRIVACY = {
	{ key = "menu.llm.disable_url_bars", name = "url_bar_filter_enabled" },
	{ key = "menu.llm.disable_password_fields", name = "secure_filter_enabled" },
}

helpers.describe("AI submenu (linux): the trigger switches, part 2", function()
	for _, filter in ipairs(PRIVACY) do
		helpers.it("flips " .. filter.name .. " from the source it was drawn with", function()
			with_menu({}, function(w)
				local settings = w.settings("trigger_settings")
				local before = settings.get(filter.name)
				local row = must(w.build(), tr(filter.key))
				helpers.assert_eq(row.checked, before)
				helpers.assert_nil(row.disabled)
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq(settings.get(filter.name), not before)
				helpers.assert_eq(w.changed, 1)
			end)
		end)
		helpers.it("does not claim " .. filter.name .. " when the file refuses the write", function()
			with_menu({}, function(w)
				local row = must(w.build(), tr(filter.key))
				helpers.assert_eq(w.refuse_writes(function() return row.fn() end), false)
				helpers.assert_eq(w.text(), DEFAULT_CONFIG)
				helpers.assert_eq(w.changed, 0)
			end)
		end)
		helpers.it("refuses " .. filter.name .. " after another setting was written", function()
			with_menu({}, function(w)
				local row = must(w.build(), tr(filter.key))
				helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
				local before = w.text()
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(w.text(), before)
				helpers.assert_eq(w.changed, 0)
			end)
		end)
		helpers.it("refuses " .. filter.name .. " after a hand edit of config.toml", function()
			with_menu({}, function(w)
				local row = must(w.build(), tr(filter.key))
				local edited = DEFAULT_CONFIG .. "# edited by hand\n"
				write_file(w.path, edited)
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(w.text(), edited)
				helpers.assert_eq(w.changed, 0)
			end)
		end)
		helpers.it("greys " .. filter.name .. " when the saved backend is not the running one", function()
			with_menu({ before = function(w) w.backend = "api" end }, function(w)
				local row = must(w.build(), tr(filter.key))
				helpers.assert_eq(row.disabled, true)
			end)
		end)
		helpers.it("greys " .. filter.name .. " when the saved switch is not the running one", function()
			with_menu({ config = "[llm]\nenabled = false\n" }, function(w)
				helpers.assert_eq(must(w.build(), tr(filter.key)).disabled, true)
			end)
		end)
		helpers.it("greys " .. filter.name .. " when the engine publishes no revision", function()
			with_menu({ without = { "streaming_revision" } }, function(w)
				helpers.assert_eq(must(w.build(), tr(filter.key)).disabled, true)
			end)
		end)
		helpers.it("keeps " .. filter.name .. " editable while paused", function()
			with_menu({ paused = true }, function(w)
				local row = must(w.build(), tr(filter.key))
				helpers.assert_nil(row.disabled)
				helpers.assert_eq(row.fn(), true)
			end)
		end)
	end
end)

--- Replaces the shared exclusion rows with a recorder of what the menu hands them.
local function recorder(w)
	package.loaded["apps.ui.menu.exclusion_rows"] = {
		caption = function(count, keys) w.exclusion.count, w.exclusion.keys = count, keys; return "EXCLUDED " .. count end,
		rows = function(spec) w.exclusion.spec = spec; return { { label = "inner" } } end,
	}
end

helpers.describe("AI submenu (linux): the excluded applications", function()
	helpers.it("hands the shared rows this driver's list, dialog and refresh", function()
		with_menu({ before = recorder, llm = { get_agent_last_app = function() return "org.gnome.gedit" end } }, function(w)
			local row = must(w.build(), "EXCLUDED 0")
			helpers.assert_nil(row.disabled)
			helpers.assert_eq(row.menu[1].title, "inner")
			helpers.assert_eq(w.exclusion.keys,
				{ none = "menu.llm.exclude_from_ai", counted = "menu.llm.disabled_in_label" })
			local spec = w.exclusion.spec
			helpers.assert_eq(spec.title, tr("menu.llm.exclude_from_ai"))
			helpers.assert_eq(spec.current(), "org.gnome.gedit")
			helpers.assert_eq(spec.set({ "firefox" }), true)
			helpers.assert_eq(spec.get(), { "firefox" })
			spec.changed()
			helpers.assert_eq(w.changed, 1)
			local answer = function() end
			helpers.assert_eq(spec.prompt("T", "body", "", false, { "a" }, answer), true)
			helpers.assert_eq(w.asked.async, { "T", "plain:body", "", false, { "a" }, answer })
		end)
	end)

	helpers.it("refuses a list write once the AI is off", function()
		with_menu({ before = recorder }, function(w)
			must(w.build(), "EXCLUDED 0")
			w.enabled = false
			helpers.assert_eq(w.exclusion.spec.set({ "firefox" }), false)
			helpers.assert_eq(w.exclusion.spec.get(), {})
			helpers.assert_nil(w.exclusion.spec.current(), "an engine with no last application offers none")
		end)
	end)

	helpers.it("counts the excluded applications in the row", function()
		with_menu({ before = recorder, config = "[llm]\nenabled = true\n[llm.trigger]\ndisabled_apps = [\"firefox\", \"kate\"]\n" }, function(w)
			must(w.build(), "EXCLUDED 2")
		end)
	end)
end)
