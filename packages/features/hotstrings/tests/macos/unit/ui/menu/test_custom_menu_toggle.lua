--- hotstrings/tests/macos/unit/ui/menu/test_custom_menu_toggle.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Menu — Section Clicks
--- DESCRIPTION:
--- A click on a personal section: the engine is started before it is switched
--- on, the choice is saved and announced only once the engine acknowledged it,
--- and a personal file that no longer owns its source refuses the click.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.custom")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local function standard(w)
	w.group("personal", { { name = "a_b", count = 2 } }, true)
	w.group("custom", { { name = "z_z", description = "Zed" } })
end

local function click(w, title) return Rows.click(Rows.get({ w.build(nil) }, title)) end

local function untouched(w, label)
	helpers.assert_eq({ w.desk.saves, w.desk.redraws, #w.desk.features },
		{ 0, 0, 0 }, label)
end

helpers.describe("personal hotstrings menu: section clicks", function()
	helpers.it("switches a section off and back on, announcing each acknowledged choice", function()
		World.run(function(w)
			standard(w)
			click(w, "a b (2)")
			helpers.assert_eq(w.km.is_section_enabled("personal", "a_b"), false)
			helpers.assert_eq(w.km.count("start"), 0, "switching off starts nothing")
			click(w, "a b (2)")
			helpers.assert_eq(w.km.is_section_enabled("personal", "a_b"), true)
			helpers.assert_eq(w.km.count("start"), 1)
			helpers.assert_eq(w.desk.features, { { "a b", false }, { "a b", true } })
			helpers.assert_eq({ w.desk.saves, w.desk.redraws }, { 2, 2 })
			click(w, "Zed")
			helpers.assert_eq(w.km.is_section_enabled("custom", "z_z"), false)
			helpers.assert_eq(w.desk.features[3], { "Zed", false })
			helpers.assert_eq(#w.asked, 0, "only personal files ask the canonical choices")
		end)
	end)

	helpers.it("leaves a section off when the engine does not start", function()
		World.run(function(w)
			standard(w)
			w.km.off["personal/a_b"] = true
			w.km.refuse.start = true
			click(w, "a b (2)")
			helpers.assert_eq(w.km.count("enable_section"), 0)
			untouched(w, "refused start")
		end)
	end)

	helpers.it("publishes nothing when the engine refuses or has no such writer", function()
		World.run(function(w)
			standard(w)
			w.km.refuse.disable_section = true
			click(w, "a b (2)")
			untouched(w, "refused writer")
			w.km.disable_section = nil
			click(w, "a b (2)")
			untouched(w, "missing writer")
		end)
	end)

	helpers.it("neither announces nor redraws a choice the save refused", function()
		World.run(function(w)
			standard(w)
			w.desk.save_answer = false
			click(w, "a b (2)")
			helpers.assert_eq({ w.desk.saves, w.desk.redraws, #w.desk.features }, { 1, 0, 0 })
		end)
	end)

	helpers.it("switches on a section of an engine that cannot report its sections", function()
		World.run(function(w)
			standard(w)
			w.km.is_section_enabled = nil
			click(w, "a b (2)")
			helpers.assert_eq(w.km.count("enable_section"), 1)
			helpers.assert_eq(w.km.count("disable_section"), 0)
		end)
	end)

	helpers.it("survives an engine gone between the menu and the click", function()
		World.run(function(w)
			standard(w)
			local row = Rows.get({ w.build(nil) }, "a b (2)")
			w.ctx.keymap = nil
			Rows.click(row)
			untouched(w, "no engine")
		end)
	end)
end)

helpers.describe("personal hotstrings menu: personal file sections", function()
	local function filed(w)
		return w.file({ "work.toml" }, { { name = "one", count = 4 } })
	end

	helpers.it("asks the canonical choices with the target state before writing", function()
		World.run(function(w)
			local id = filed(w)
			click(w, "one (4)")
			helpers.assert_eq(w.asked, { { { group = id, section = "one", enabled = false } } })
			helpers.assert_eq(w.km.is_section_enabled(id, "one"), false)
			click(w, "one (4)")
			helpers.assert_eq(w.asked[2], { { group = id, section = "one", enabled = true } })
			helpers.assert_eq(w.bound[1], id)
		end)
	end)

	helpers.it("refuses a click once the file lost its source or its choices", function()
		World.run(function(w)
			local id = filed(w)
			for _, case in ipairs({ { "admitted", false }, { "admitted", "yes" }, { "admission_throws", true },
				{ "choices_available", false } }) do
				local field, value = case[1], case[2]
				local previous = w[field]
				local row = Rows.get({ w.build(nil) }, "one (4)")
				w[field] = value
				Rows.click(row)
				w[field] = previous
				helpers.assert_eq(w.km.count("disable_section"), 0, field)
				helpers.assert_eq(w.km.is_section_enabled(id, "one"), true)
				untouched(w, field)
			end
			helpers.assert_eq(#w.desk.notices, 4, "each refusal is told to the user")
		end)
	end)
end)
