--- tests/unit/ai/ui/test_ai_menu_delays_behaviour.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu Delays Behaviour
--- DESCRIPTION:
--- The absent and refused AI parent, and the trigger delay rows: what a preset or
--- a typed value writes, and what a refusal leaves unchanged.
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
local read_file = World.read_file
local write_file = World.write_file

--- The row of one trigger delay.
local function delay(rows, key)
	return must(rows, head(key))
end

helpers.describe("AI submenu (linux): the whole parent", function()
	helpers.it("draws only the absent rows when the driver has no engine", function()
		with_menu({ ctx_without = { "llm" } }, function(w)
			local rows = w.build()
			helpers.assert_true(rows ~= nil and #rows > 0, "the absent AI still explains itself")
			helpers.assert_nil(find(rows, tr("menu.llm.enable")), "no switch without an engine")
		end)
	end)

	helpers.it("builds nothing for a context the parent cannot admit", function()
		with_menu({ ctx = setmetatable({}, {}) }, function(w)
			setmetatable(w.ctx, {})
			helpers.assert_nil(w.menu.build(w.ctx))
		end)
	end)
end)

helpers.describe("AI submenu (linux): the trigger delays", function()
	helpers.it("labels the current delay, ticks its preset and writes another one", function()
		with_menu({}, function(w)
			local rows = w.build()
			local row = delay(rows, "menu.llm.debounce_label")
			helpers.assert_eq(row.title, string.format(tr("menu.llm.debounce_label"), "500 ms"))
			helpers.assert_eq(choice(row, "500 ms").checked, true)
			helpers.assert_eq(choice(row, "300 ms").checked, false)
			helpers.assert_eq(choice(row, "300 ms").fn(), true)
			helpers.assert_eq(w.changed, 1)
			helpers.assert_contains(w.text(), "debounce_ms = 300")
			local again = delay(w.build(), "menu.llm.debounce_label")
			helpers.assert_eq(again.title, string.format(tr("menu.llm.debounce_label"), "300 ms"))
			helpers.assert_eq(choice(again, "300 ms").checked, true)
		end)
	end)

	helpers.it("offers Never for the debounce only, and names it", function()
		with_menu({}, function(w)
			local rows = w.build()
			local debounce = delay(rows, "menu.llm.debounce_label")
			local never = choice(debounce, tr("menu.settings.never"))
			helpers.assert_eq(never.checked, false)
			local interval = delay(rows, "menu.llm.min_interval_label")
			for _, item in ipairs(interval.menu) do
				helpers.assert_true(item.title ~= tr("menu.settings.never"), "the rate floor has no Never")
			end
			never.fn()
			local settings = w.settings("trigger_settings")
			helpers.assert_eq(settings.get("debounce_ms"), settings.NEVER_MS)
			local again = delay(w.build(), "menu.llm.debounce_label")
			helpers.assert_eq(again.title, string.format(tr("menu.llm.debounce_label"), tr("menu.settings.never")))
			helpers.assert_eq(choice(again, tr("menu.settings.never")).checked, true)
		end)
	end)

	helpers.it("writes the minimum interval under its own key", function()
		with_menu({}, function(w)
			local interval = delay(w.build(), "menu.llm.min_interval_label")
			helpers.assert_eq(interval.title, string.format(tr("menu.llm.min_interval_label"), "300 ms"))
			helpers.assert_eq(choice(interval, "1000 ms").fn(), true)
			helpers.assert_contains(w.text(), "min_request_interval_ms = 1000")
		end)
	end)

	helpers.it("reports one failed save and keeps the value when the file refuses the write", function()
		with_menu({}, function(w)
			local row = delay(w.build(), "menu.llm.debounce_label")
			local before = w.text()
			helpers.assert_eq(w.refuse_writes(function() return choice(row, "300 ms").fn() end), false)
			helpers.assert_eq(w.text(), before)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(#w.notices, 1)
			helpers.assert_eq(w.notices[1].message, tr("dialog.personal_info.save_failed_title"))
			helpers.assert_eq(w.notices[1].level, "error")
		end)
	end)

	helpers.it("refuses a retained choice once the configuration folder moved", function()
		with_menu({}, function(w)
			local row = delay(w.build(), "menu.llm.debounce_label")
			local moved = w.path .. ".moved"
			write_file(moved, DEFAULT_CONFIG)
			w.root = moved
			helpers.assert_eq(choice(row, "300 ms").fn(), false)
			helpers.assert_eq(read_file(moved), DEFAULT_CONFIG)
			helpers.assert_eq(w.text(), DEFAULT_CONFIG)
			helpers.assert_eq(w.changed, 0)
			os.remove(moved)
		end)
	end)
end)

helpers.describe("AI submenu (linux): the trigger delays, part 2", function()
	helpers.it("asks for another delay with the group's caption and saves the answer", function()
		with_menu({}, function(w)
			local row = delay(w.build(), "menu.llm.debounce_label")
			local custom = row.menu[#row.menu]
			custom.fn()
			helpers.assert_eq(#w.numeric, 1)
			local spec = w.numeric[1].spec
			helpers.assert_eq(spec.title, tr("menu.llm.trigger_menu_title"))
			helpers.assert_eq(spec.key, "llm.trigger.debounce_ms")
			helpers.assert_eq(spec.value, 500)
			helpers.assert_eq(spec.default, require("menu.engine.manifest_reader").default_for("llm.trigger.debounce_ms"))
			helpers.assert_true(rawequal(w.numeric[1].webview, w.ctx.webview))
			helpers.assert_eq(spec.on_save(450), true)
			helpers.assert_contains(w.text(), "debounce_ms = 450")
			helpers.assert_eq(w.changed, 1)
		end)
	end)

	helpers.it("names the declared range when the typed delay is outside it", function()
		with_menu({}, function(w)
			local row = delay(w.build(), "menu.llm.min_interval_label")
			row.menu[#row.menu].fn()
			local spec = w.numeric[1].spec
			helpers.assert_eq(spec.on_save(-5), false)
			helpers.assert_eq(#w.notices, 1)
			local check = require("settings.engine.value_check")
			local expected = check.refusal_text("llm.trigger.min_request_interval_ms",
				check.check_value(check.declaration("llm.trigger.min_request_interval_ms"), -5), tr)
			helpers.assert_eq(w.notices[1].message, expected)
			helpers.assert_eq(w.notices[1].level, "error")
			helpers.assert_eq(w.text(), DEFAULT_CONFIG)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("writes nothing for a prompt whose page is gone", function()
		with_menu({}, function(w)
			local row = delay(w.build(), "menu.llm.debounce_label")
			row.menu[#row.menu].fn()
			local spec = w.numeric[1].spec
			helpers.assert_eq(spec.on_save(450, function() return false end), false)
			helpers.assert_eq(w.text(), DEFAULT_CONFIG)
			helpers.assert_eq(#w.notices, 0)
			helpers.assert_eq(spec.on_save(450, function() return true end), true)
			helpers.assert_contains(w.text(), "debounce_ms = 450")
		end)
	end)

	helpers.it("refuses an answer typed over a configuration changed meanwhile", function()
		with_menu({}, function(w)
			local row = delay(w.build(), "menu.llm.debounce_label")
			row.menu[#row.menu].fn()
			local spec = w.numeric[1].spec
			helpers.assert_eq(w.settings("settings").set("temperature", 0.5), true)
			local before = w.text()
			helpers.assert_eq(spec.on_save(450), false)
			helpers.assert_eq(w.text(), before)
			helpers.assert_eq(w.changed, 0)
			helpers.assert_eq(#w.notices, 1)
			helpers.assert_eq(w.notices[1].message, tr("dialog.personal_info.save_failed_title"))
		end)
	end)
end)

helpers.describe("AI submenu (linux): the trigger delays, part 3", function()
	helpers.it("reports a typed delay the file refused, once", function()
		with_menu({}, function(w)
			local row = delay(w.build(), "menu.llm.debounce_label")
			row.menu[#row.menu].fn()
			local spec = w.numeric[1].spec
			helpers.assert_eq(w.refuse_writes(function() return spec.on_save(450) end), false)
			helpers.assert_eq(#w.notices, 1)
			helpers.assert_eq(w.text(), DEFAULT_CONFIG)
			helpers.assert_eq(w.changed, 0)
		end)
	end)

	helpers.it("greys the whole trigger group while the AI is off", function()
		with_menu({ config = "[llm]\nenabled = false\n", enabled = false }, function(w)
			local rows = w.build()
			helpers.assert_eq(must(rows, tr("menu.llm.trigger_menu_title")).disabled, true)
			helpers.assert_eq(must(rows, tr("menu.llm.display_menu_title")).disabled, true)
			helpers.assert_eq(must(rows, tr("menu.llm.nav_menu_title")).disabled, true)
		end)
		with_menu({}, function(w)
			local rows = w.build()
			helpers.assert_nil(must(rows, tr("menu.llm.trigger_menu_title")).disabled)
			helpers.assert_nil(must(rows, tr("menu.llm.display_menu_title")).disabled)
			helpers.assert_nil(must(rows, tr("menu.llm.nav_menu_title")).disabled)
		end)
	end)
end)
