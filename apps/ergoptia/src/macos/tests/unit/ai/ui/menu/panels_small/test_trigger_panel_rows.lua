--- tests/unit/ai/ui/menu/panels_small/test_trigger_panel_rows.lua

--- ==============================================================================
--- MODULE: Trigger Panel Rows Behaviour
--- DESCRIPTION:
--- Pins the debounce, request interval, app exclusion and instant trigger rows
--- of the trigger submenu, and what each click hands to the settings owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu.panels_small_fixture")

local TOGGLES = {
	{ row = "menu.llm.instant_on_word_end", key = "llm_instant_on_word_end", fn = "set_llm_instant_on_word_end" },
	{ row = "menu.llm.after_hotstring", key = "llm_after_hotstring", fn = "set_llm_after_hotstring" },
	{ row = "menu.llm.inline_autotype", key = "llm_inline_autotype", fn = "set_llm_inline_autotype" },
}

local function build(world, overrides)
	return world.panel("trigger").build(world.ctx(overrides))
end

local function tooltip_choice(rows, value)
	local parent = assert(Fixture.row(rows, "menu.llm.while_hotstring_tooltip"))
	return assert(Fixture.row(parent.menu, "menu.llm.while_hotstring_tooltip_" .. value)), parent
end

helpers.describe("trigger panel timing rows", function()
	helpers.it("shows debounce and interval in whole milliseconds with their resets", function()
		Fixture.run(function(world)
			local rows = build(world)
			local titles = Fixture.titles(rows)
			helpers.assert_eq({ titles[1], titles[2], titles[3], titles[4] },
				{ "debounce=456 ms…", "reset=350 ms", "interval=750 ms…", "reset=500 ms" })
			for index = 1, 4 do
				helpers.assert_eq(rows[index].disabled, nil)
				rows[index].fn()
			end
			helpers.assert_eq(world.settings.calls,
				{ "set_debounce", "reset_debounce", "set_min_request_interval", "reset_min_request_interval" })
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("greys the timing and exclusion rows while disabled", function()
		Fixture.run(function(world)
			local rows = build(world, { is_disabled = true })
			for index = 1, 4 do helpers.assert_eq(rows[index].disabled, true) end
			helpers.assert_eq(Fixture.row(rows, "excluded=").disabled, true)
		end)
	end)

	helpers.it("offers no reset at the default values", function()
		Fixture.run(function(world)
			world.set("llm_debounce", 0.35)
			world.set("llm_min_request_interval", 0.5)
			local titles = Fixture.titles(build(world))
			helpers.assert_eq({ titles[1], titles[2], titles[3] },
				{ "debounce=350 ms…", "interval=500 ms…", "menu.llm.instant_on_word_end" })
		end)
	end)

	helpers.it("converts seconds to milliseconds exactly, on delays of several seconds", function()
		Fixture.run(function(world)
			world.set("llm_debounce", 2)
			world.set("llm_min_request_interval", 3)
			world.defaults.llm_debounce = 4
			world.defaults.llm_min_request_interval = 5
			local titles = Fixture.titles(build(world))
			helpers.assert_eq({ titles[1], titles[2], titles[3], titles[4] },
				{ "debounce=2000 ms…", "reset=4000 ms", "interval=3000 ms…", "reset=5000 ms" })
		end)
	end)

	helpers.it("says never only for a negative debounce", function()
		Fixture.run(function(world)
			world.set("llm_debounce", -1)
			helpers.assert_eq(build(world)[1].title, "debounce=never")
			world.set("llm_debounce", 0)
			helpers.assert_eq(build(world)[1].title, "debounce=0 ms…")
		end)
	end)

	helpers.it("shows the default for an unreadable stored delay", function()
		Fixture.run(function(world)
			world.set("llm_debounce", "soon")
			world.set("llm_min_request_interval", "later")
			local titles = Fixture.titles(build(world))
			helpers.assert_eq({ titles[1], titles[3] }, { "debounce=350 ms…", "interval=500 ms…" })
			world.set("llm_debounce", "0.2")
			world.set("llm_min_request_interval", "0.9")
			titles = Fixture.titles(build(world))
			helpers.assert_eq({ titles[1], titles[3] }, { "debounce=200 ms…", "interval=900 ms…" })
		end)
	end)
end)

helpers.describe("trigger panel app exclusions", function()
	helpers.it("counts the excluded apps with the plural only above one", function()
		Fixture.run(function(world)
			for _, case in ipairs({
				{ apps = nil, title = "excluded=0 app" },
				{ apps = {}, title = "excluded=0 app" },
				{ apps = { "A" }, title = "excluded=1 app" },
				{ apps = { "A", "B" }, title = "excluded=2 apps" },
			}) do
				world.state.llm_disabled_apps = case.apps
				local rows = build(world)
				local row, index = Fixture.row(rows, "excluded=")
				helpers.assert_eq(row.title, case.title)
				helpers.assert_eq(index, #rows)
				helpers.assert_eq(row.disabled, nil)
				helpers.assert_eq(Fixture.titles(row.menu), { "picker-row" })
			end
		end)
	end)

	helpers.it("hands the picker the stored list and commits its new list", function()
		Fixture.run(function(world)
			build(world)
			helpers.assert_eq(world.picker.apps, world.state.llm_disabled_apps)
			helpers.assert_eq(world.picker.placeholder, "menu.llm.exclude_from_ai")
			helpers.assert_eq(world.picker.on_change({ "Two" }), "committed")
			helpers.assert_eq(world.transactions, { {
				key = "llm_disabled_apps", value = { "Two" },
				runtime_fn = "set_llm_disabled_apps", publish_setting = false,
			} })
		end)
	end)

	helpers.it("refuses and names the setting when no transaction owner exists", function()
		Fixture.run(function(world)
			build(world)
			world.settings.apply_setting_transaction = nil
			helpers.assert_eq(world.picker.on_change({ "Two" }), false)
			helpers.assert_eq(world.log, {
				"error menu_llm.trigger_panel: Trigger setting 'llm_disabled_apps' refused because the transaction owner is unavailable.",
			})
		end)
	end)
end)

helpers.describe("trigger panel instant triggers", function()
	for _, toggle in ipairs(TOGGLES) do
		helpers.it("shows and toggles " .. toggle.key, function()
			Fixture.run(function(world)
				local row = assert(Fixture.row(build(world), toggle.row))
				helpers.assert_eq(row.checked, false)
				helpers.assert_eq(row.disabled, nil)
				row.fn()
				helpers.assert_eq(world.transactions, { {
					key = toggle.key, value = true, runtime_fn = toggle.fn, publish_setting = false,
				} })
				world.set(toggle.key, true)
				row = assert(Fixture.row(build(world), toggle.row))
				helpers.assert_eq(row.checked, true)
				row.fn()
				helpers.assert_eq(world.transactions[2].value, false)
			end)
		end)

		helpers.it("greys and refuses " .. toggle.key .. " without a live master", function()
			Fixture.run(function(world)
				local row = assert(Fixture.row(build(world), toggle.row))
				world.state.llm_enabled = false
				helpers.assert_eq(row.fn(), false)
				helpers.assert_eq(assert(Fixture.row(build(world), toggle.row)).disabled, true)
				world.state.llm_enabled = true
				local greyed = assert(Fixture.row(build(world, { is_disabled = true }), toggle.row))
				helpers.assert_eq(greyed.disabled, true)
				helpers.assert_eq(greyed.fn(), false)
				helpers.assert_eq(world.transactions, {})
			end)
		end)
	end

	helpers.it("ticks inline autotype only for a real boolean", function()
		Fixture.run(function(world)
			world.set("llm_inline_autotype", "yes")
			helpers.assert_eq(Fixture.row(build(world), "menu.llm.inline_autotype").checked, false)
		end)
	end)

end)

helpers.describe("trigger panel tooltip policy", function()
	helpers.it("ticks the current tooltip policy and commits only another one", function()
		Fixture.run(function(world)
			local rows = build(world)
			local wait, parent = tooltip_choice(rows, "wait")
			local both = tooltip_choice(rows, "both")
			helpers.assert_eq(parent.disabled, nil)
			helpers.assert_eq(wait.checked, true)
			helpers.assert_eq(both.checked, false)
			helpers.assert_eq(wait.fn(), false)
			helpers.assert_eq(world.transactions, {})
			both.fn()
			helpers.assert_eq(world.transactions, { {
				key = "llm_while_hotstring_tooltip", value = "both",
				runtime_fn = "set_llm_while_hotstring_tooltip", publish_setting = false,
			} })
			world.set("llm_while_hotstring_tooltip", "both")
			rows = build(world)
			helpers.assert_eq(tooltip_choice(rows, "both").checked, true)
			helpers.assert_eq(tooltip_choice(rows, "wait").checked, false)
		end)
	end)

	helpers.it("reads an unhydrated tooltip policy as the manifest default", function()
		Fixture.run(function(world)
			world.state.llm_while_hotstring_tooltip = nil
			world.manifest_defaults["llm.trigger.while_hotstring_tooltip"] = "both"
			local rows = build(world)
			helpers.assert_eq(tooltip_choice(rows, "both").checked, true)
			tooltip_choice(rows, "both").fn()
			helpers.assert_eq(world.transactions, {})
			tooltip_choice(rows, "wait").fn()
			helpers.assert_eq(world.transactions[1].value, "wait")
		end)
	end)

	helpers.it("refuses a held tooltip choice once the master is off", function()
		Fixture.run(function(world)
			local both = tooltip_choice(build(world), "both")
			world.state.llm_enabled = false
			helpers.assert_eq(both.fn(), false)
			helpers.assert_eq(world.transactions, {})
		end)
	end)
end)
