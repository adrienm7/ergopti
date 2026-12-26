--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_swipe.lua

--- ==============================================================================
--- MODULE: Gestures menu swipe settings
--- DESCRIPTION:
--- The mode and step submenus of a swipe slot: captions, ticks, the default
--- mark, and what choosing a row stores.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.gestures_menu_fixture")
local Manifest = require("menu.engine.manifest_reader")
local Sensitivity = require("gestures.engine.sensitivity")

local TRANSLATED = {
	["menu.gestures.mode_current"] = "Mode: %s",
	["menu.gestures.sensitivity_current"] = "Step: %s",
}

local function swipe(options, body)
	options = options or {}
	F.run({ state = options.state, setup = function(runtime, f)
		f.translations = TRANSLATED
		if options.setup then options.setup(runtime, f) end
	end }, function(f)
		f.build()
		body(f, F.slot_row(f.item.submenu, "swipe_3_left"))
	end)
end

local function group(row, prefix)
	for _, child in ipairs(row.menu) do
		if child.title:sub(1, #prefix) == prefix then return child end
	end
end

local function step_rows(row)
	local rows = {}
	for _, child in ipairs(group(row, "Step:").menu) do
		if child.title:match("^%d") then rows[#rows + 1] = child end
	end
	return rows
end

helpers.describe("gestures menu: swipe mode", function()
	for mode, caption in pairs({ x1 = "menu.gestures.mode_single", incremental = "menu.gestures.mode_incremental" }) do
		helpers.it("captions and ticks the stored mode " .. mode, function()
			swipe({ setup = function(runtime) runtime.modes.swipe_3_left = mode end }, function(_, row)
				local modes = group(row, "Mode:")
				helpers.assert_eq(modes.title, "Mode: " .. caption)
				helpers.assert_eq(F.find(modes.menu, "menu.gestures.mode_single").checked == true, mode == "x1")
				helpers.assert_eq(F.find(modes.menu, "menu.gestures.mode_incremental").checked == true,
					mode == "incremental")
				-- The step only matters while the swipe repeats.
				helpers.assert_eq(group(row, "Step:").disabled == true, mode ~= "incremental")
			end)
		end)
	end

	helpers.it("shows the single mode for a runtime without modes", function()
		swipe({ setup = function(runtime) runtime.get_mode = nil end }, function(_, row)
			helpers.assert_eq(group(row, "Mode:").title, "Mode: menu.gestures.mode_single")
			helpers.assert_eq(F.find(row.menu, "menu.gestures.mode_single").checked, true)
		end)
	end)

	for title, mode in pairs({ ["menu.gestures.mode_single"] = "x1",
		["menu.gestures.mode_incremental"] = "incremental" }) do
		helpers.it("stores the chosen mode " .. mode .. " and saves", function()
			swipe({ setup = function(runtime)
				runtime.modes.swipe_3_left = mode == "x1" and "incremental" or "x1"
			end }, function(f, row)
				helpers.assert_eq(F.find(row.menu, title).fn(), true)
				helpers.assert_eq(f.runtime.modes.swipe_3_left, mode)
				helpers.assert_eq(f.saves, 1)
				helpers.assert_eq(f.updates, 1)
				helpers.assert_eq(#F.calls(f, "begin_click"), 0, "a mode is not a click binding")
				helpers.assert_eq(#F.calls(f, "finish_click"), 0)
				helpers.assert_eq(#f.logs, 0)
			end)
		end)
	end
end)

helpers.describe("gestures menu: swipe step", function()
	helpers.it("heads the steps and lists every option with one decimal", function()
		swipe({}, function(_, row)
			local steps = group(row, "Step:")
			helpers.assert_eq(steps.menu[1].title, "§menu.gestures.sensitivity_label")
			helpers.assert_eq(steps.menu[2].title, "menu.gestures.sensitivity_hint")
			local listed, expected = {}, {}
			local default = Manifest.default_for("gestures.sensitivities.swipe_3_left")
			for _, child in ipairs(step_rows(row)) do listed[#listed + 1] = child.title end
			for _, value in ipairs(Sensitivity.options()) do
				local title = string.format("%.1f", value)
				if value == default then title = title .. " menu.gestures.default_sensitivity" end
				expected[#expected + 1] = title
			end
			helpers.assert_eq(listed, expected)
		end)
	end)

	helpers.it("ticks and captions the stored step", function()
		local stored = Sensitivity.options()[3]
		swipe({ setup = function(runtime) runtime.sensitivities.swipe_3_left = stored end }, function(_, row)
			helpers.assert_eq(group(row, "Step:").title, "Step: " .. string.format("%.1f", stored))
			local ticked = {}
			for index, child in ipairs(step_rows(row)) do
				if child.checked then ticked[#ticked + 1] = index end
			end
			helpers.assert_eq(ticked, { 3 })
		end)
	end)

	helpers.it("captions nothing and ticks nothing for a runtime without steps", function()
		swipe({ setup = function(runtime) runtime.get_sensitivity = nil end }, function(_, row)
			helpers.assert_eq(group(row, "Step:").title, "Step: ")
			for _, child in ipairs(step_rows(row)) do helpers.assert_nil(child.checked) end
		end)
	end)

	helpers.it("stores the chosen step and saves", function()
		swipe({}, function(f, row)
			helpers.assert_eq(step_rows(row)[2].fn(), true)
			helpers.assert_eq(f.runtime.sensitivities.swipe_3_left, Sensitivity.options()[2])
			helpers.assert_eq(f.saves, 1)
			helpers.assert_eq(f.updates, 1)
		end)
	end)
end)

helpers.describe("gestures menu: a row that cannot commit", function()
	helpers.it("names the setting it refused, for the single mode and for a step", function()
		swipe({ setup = function(runtime) runtime.modes.swipe_3_left = "incremental" end }, function(f, row)
			f.save_mode = "false"
			helpers.assert_eq(F.find(row.menu, "menu.gestures.mode_single").fn(), false)
			helpers.assert_eq(step_rows(row)[2].fn(), false)
			local mode = F.logged(f, "Gesture mode preference publication did not commit for 'swipe_3_left'")
			helpers.assert_eq(#mode, 1)
			helpers.assert_eq(mode[1].module, "menu.gestures")
			helpers.assert_eq(#F.logged(f, "Gesture sensitivity preference publication did not commit for 'swipe_3_left'"), 1)
		end)
	end)

	local function refused(setup, body)
		swipe({ setup = setup }, function(f, row)
			helpers.assert_eq(F.find(row.menu, "menu.gestures.mode_incremental").fn(), false)
			helpers.assert_eq(f.updates, 0)
			body(f)
		end)
	end

	for _, missing in ipairs({ "get_mode", "set_mode" }) do
		helpers.it("refuses a runtime without " .. missing .. " and says so", function()
			refused(function(runtime) runtime[missing] = nil end, function(f)
				helpers.assert_eq(#F.logged(f, "Gesture mode mutation refused because its runtime contract is incomplete."), 1)
				helpers.assert_eq(#f.logs, 1)
				helpers.assert_eq(f.saves, 0)
				helpers.assert_eq(#F.calls(f, "set_mode"), 0)
			end)
		end)
	end

	for _, read in ipairs({ "nil", "throw" }) do
		helpers.it("refuses a slot whose mode reads " .. read .. " and changes nothing", function()
			swipe({}, function(f, row)
				f.runtime.script.get_mode = read
				helpers.assert_eq(F.find(row.menu, "menu.gestures.mode_incremental").fn(), false)
				helpers.assert_eq(#F.logged(f, "Gesture mode posture could not be read for 'swipe_3_left'"), 1)
				helpers.assert_eq(#F.calls(f, "set_mode"), 0)
				helpers.assert_eq(f.saves, 0)
			end)
		end)
	end

	for _, refusal in ipairs({ "false", "nil", "throw" }) do
		helpers.it("restores the mode when the runtime answers " .. refusal, function()
			swipe({}, function(f, row)
				f.runtime.script.set_mode = { refusal, "true" }
				helpers.assert_eq(F.find(row.menu, "menu.gestures.mode_incremental").fn(), false)
				helpers.assert_eq(f.runtime.modes.swipe_3_left, "x1")
				local sets = F.calls(f, "set_mode")
				helpers.assert_eq(#sets, 2)
				helpers.assert_eq({ sets[2][2], sets[2][3], sets[2][4] }, { "swipe_3_left", "x1", false })
				helpers.assert_eq(f.saves, 0)
				helpers.assert_eq(f.updates, 0)
				helpers.assert_eq(#F.logged(f, "Gesture mode mutation did not commit for 'swipe_3_left'"), 1)
				helpers.assert_eq(#F.logged(f, "rollback did not commit"), 0)
				helpers.assert_eq(#F.calls(f, "finish_click"), 0)
			end)
		end)

		helpers.it("restores the mode when the save answers " .. refusal, function()
			swipe({}, function(f, row)
				f.save_mode = refusal
				helpers.assert_eq(F.find(row.menu, "menu.gestures.mode_incremental").fn(), false)
				helpers.assert_eq(f.runtime.modes.swipe_3_left, "x1")
				helpers.assert_eq(f.updates, 0)
				helpers.assert_eq(#F.logged(f, "Gesture mode preference publication did not commit for 'swipe_3_left'"), 1)
				helpers.assert_eq(#F.logged(f, "rollback did not commit"), 0)
			end)
		end)
	end
end)
