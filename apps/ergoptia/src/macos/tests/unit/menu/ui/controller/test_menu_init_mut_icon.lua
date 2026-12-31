--- tests/unit/menu/ui/controller/test_menu_init_mut_icon.lua

--- ==============================================================================
--- MODULE: Menu Controller Icon Tests
--- DESCRIPTION:
--- The menu-bar icon a variant, a pause, a logo file and a status text draw, of
--- the menu controller, over recording doubles of every module it wires.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")
local ProductNames = require("core.i18n.engine.product_names")

local ACTIVE = "/shared/tray/data/ergopti_tray.png"
local PAUSED = "/shared/tray/_generated/ergopti_tray_paused.png"
local COMPLEX = "/shared/tray/data/ergopti_tray_white.png"

--- Returns the log line of one missing logo file.
local function missing_line(path)
	return ProductNames.fill("Menu-bar logo '" .. path
		.. "' is missing; the warning sign is drawn instead. Reinstall {@app}.")
end

--- Lists the arguments of every icon call since the journal was cleared.
--- @param w table World.
--- @return table calls { name, first argument, second argument }
local function drawn(w)
	local list = {}
	for _, call in ipairs(w.calls) do
		if call.name:find("^menubar%.set") then list[#list + 1] = { call.name, call[1], call[2] } end
	end
	return list
end





-- =======================
-- =======================
-- ======= 1/ Icon =======
-- =======================
-- =======================

helpers.describe("menu controller icon", function()
	helpers.it("draws the running logo once at boot, though the boot asks twice", function()
		World.run(function(w)
			w.start()
			helpers.assert_eq(drawn(w), {
				{ "menubar.setTooltip", "t:accessibility.tray_tip" },
				{ "menubar.setTitle", "" },
				{ "menubar.setIcon", w.logo, false },
				{ "menubar.setTitle", "" },
			})
			helpers.assert_eq(w.last("load_image")[1], ACTIVE)
			helpers.assert_eq(w.last("logo.setSize")[1], { w = 19, h = 19 })
			helpers.assert_eq(w.count("hs.canvas.new"), 0)
			helpers.assert_eq(w.lines("error"), {})
		end)
	end)

	helpers.it("redraws when the pause changes, and only then", function()
		World.run(function(w)
			w.start()
			w.clear()
			w.menu.refresh_icon()
			helpers.assert_eq(drawn(w), {})
			w.on["is_paused"] = true
			w.menu.refresh_icon()
			helpers.assert_eq(w.last("load_image")[1], PAUSED)
			helpers.assert_eq(w.last("menubar.setTooltip")[1], "t:accessibility.tray_tip_paused")
			w.clear()
			w.menu.refresh_icon()
			helpers.assert_eq(drawn(w), {})
			w.on["is_paused"] = nil
			w.menu.refresh_icon()
			helpers.assert_eq(w.last("load_image")[1], ACTIVE)
		end)
	end)

	helpers.it("draws the running logo without a pause owner", function()
		for _, arrange in ipairs({
			function(w) w.mods["shortcuts.engine"].is_paused = nil end,
			function(w) w.break_module("shortcuts.engine") end,
		}) do
			World.run(function(w)
				arrange(w)
				w.start()
				helpers.assert_eq(w.last("load_image")[1], ACTIVE)
			end)
		end
	end)

	helpers.it("reads an unknown pause state as running", function()
		World.run(function(w)
			w.start()
			w.clear()
			w.on["is_paused"] = function() return nil end
			w.menu.refresh_icon()
			helpers.assert_eq(drawn(w), {})
		end)
	end)

	helpers.it("draws the detailed logo at 26 points and the simple one at 19", function()
		World.run(function(w)
			w.state.menubar_icon = "v2"
			w.start()
			helpers.assert_eq(w.last("load_image")[1], COMPLEX)
			helpers.assert_eq(w.last("logo.setSize")[1], { w = 26, h = 26 })
			w.state.menubar_icon = "v1"
			w.menu.refresh_icon()
			helpers.assert_eq(w.last("load_image")[1], ACTIVE)
			helpers.assert_eq(w.last("logo.setSize")[1], { w = 19, h = 19 })
		end)
	end)
end)

helpers.describe("menu controller logo rendering", function()
	helpers.it("reports an unknown variant once and draws the default", function()
		World.run(function(w)
			w.state.menubar_icon = "v9"
			w.start()
			w.on["is_paused"] = true
			w.menu.refresh_icon()
			helpers.assert_eq(w.last("load_image")[1], PAUSED)
			helpers.assert_eq(w.lines("error"),
				{ "config.toml [ui] menubar_icon is 'v9', not a known variant — drawing v1." })
		end)
	end)

	helpers.it("renders a large logo through a tight canvas", function()
		World.run(function(w)
			w.logo = World.image(w, "logo", 64)
			w.rendered = World.image(w, "rendered")
			w.start()
			helpers.assert_eq(w.options("hs.canvas.new"), { x = 0, y = 0, w = 19, h = 19 })
			helpers.assert_eq(w.canvas[1].type, "image")
			helpers.assert_true(w.canvas[1].image == w.logo)
			helpers.assert_eq(w.canvas[1].frame, { x = 1, y = 1, w = 17, h = 17 })
			helpers.assert_eq(w.canvas[1].imageScaling, "scaleProportionally")
			helpers.assert_eq(w.count("canvas.delete"), 1)
			helpers.assert_eq(w.last("rendered.setSize")[1], { w = 19, h = 19 })
			helpers.assert_eq(w.count("logo.setSize"), 0)
			helpers.assert_true(w.last("menubar.setIcon")[1] == w.rendered)
		end)
	end)

	helpers.it("keeps the source logo when the canvas renders nothing", function()
		World.run(function(w)
			w.logo = World.image(w, "logo", 64)
			w.start()
			helpers.assert_true(w.last("menubar.setIcon")[1] == w.logo)
			helpers.assert_eq(w.last("logo.setSize")[1], { w = 19, h = 19 })
		end)
	end)

	for _, case in ipairs({ { 23, 23, 0 }, { 24, 10, 1 }, { 10, 24, 1 } }) do
		helpers.it(("a %dx%d logo needs %d canvas"):format(case[1], case[2], case[3]), function()
			World.run(function(w)
				w.logo = World.image(w, "logo", case[1], case[2])
				w.start()
				helpers.assert_eq(w.count("hs.canvas.new"), case[3])
				helpers.assert_eq(w.count("canvas.delete"), case[3])
			end)
		end)
	end

	helpers.it("sizes and draws the source logo where hs.canvas is absent", function()
		World.run(function(w)
			w.logo = World.image(w, "logo", 64)
			w.hs.canvas = nil
			w.start()
			helpers.assert_true(w.last("menubar.setIcon")[1] == w.logo)
		end)
	end)

	helpers.it("draws an image that has no setSize as it is", function()
		World.run(function(w)
			w.logo = { name = "bare" }
			w.start()
			helpers.assert_true(w.last("menubar.setIcon")[1] == w.logo)
			helpers.assert_eq(w.last("menubar.setIcon")[2], false)
		end)
	end)
end)

helpers.describe("menu controller warning sign", function()
	helpers.it("draws the warning sign for a missing logo, reported once per file", function()
		World.run(function(w)
			w.logo_files[ACTIVE] = false
			w.start()
			helpers.assert_eq(drawn(w), {
				{ "menubar.setTooltip", "t:accessibility.tray_tip_icon_missing" },
				{ "menubar.setTitle", "" },
				{ "menubar.setIcon" },
				{ "menubar.setTitle", "⚠︎" },
			})
			helpers.assert_eq(w.count("load_image"), 0)
			w.menu.set_status_text("12 %")
			helpers.assert_eq(w.last("menubar.setTitle")[1], "⚠︎ 12 %")
			helpers.assert_eq(w.lines("error"), { missing_line(ACTIVE) })
			w.logo_files[PAUSED] = false
			w.on["is_paused"] = true
			w.menu.set_status_text(nil)
			helpers.assert_eq(#w.lines("error"), 2)
			helpers.assert_eq(w.last("menubar.setTooltip")[1], "t:accessibility.tray_tip_paused_icon_missing")
		end)
	end)

	helpers.it("reports the path below tray when the shared tree is unreachable", function()
		World.run(function(w)
			w.mods["core.fs.engine.paths"].shared = function() return nil end
			w.logo_files["data/ergopti_tray.png"] = false
			w.start()
			helpers.assert_eq(w.lines("error"), { missing_line("data/ergopti_tray.png") })
		end)
	end)

	helpers.it("draws the warning sign for an undecodable logo, reported once", function()
		World.run(function(w)
			w.on["load_image"] = function() return nil, "bad PNG" end
			w.start()
			helpers.assert_eq(drawn(w), {
				{ "menubar.setTooltip", "t:accessibility.tray_tip" },
				{ "menubar.setTitle", "" },
				{ "menubar.setIcon" },
				{ "menubar.setTitle", "⚠︎" },
			})
			w.menu.set_status_text("busy")
			helpers.assert_eq(w.lines("error"), { "Menu-bar logo '" .. ACTIVE
				.. "' could not be decoded; the warning sign is drawn instead: bad PNG." })
		end)
	end)

	helpers.it("reports a refused tooltip and still draws", function()
		World.run(function(w)
			w.on["menubar.setTooltip"] = function() error("no tooltip", 0) end
			w.start()
			helpers.assert_eq(w.lines("error"), { "Menu-bar tooltip could not be set: no tooltip." })
			helpers.assert_true(w.last("menubar.setIcon")[1] == w.logo)
		end)
	end)
end)

helpers.describe("menu controller status text", function()
	helpers.it("shows a status text and its tooltip through later redraws until cleared", function()
		World.run(function(w)
			w.start()
			w.clear()
			w.menu.set_status_text("40 %", "Installing")
			helpers.assert_eq(drawn(w), {
				{ "menubar.setTooltip", "Installing" },
				{ "menubar.setTitle", " 40 %" },
				{ "menubar.setIcon", w.logo, false },
			})
			w.clear()
			w.menu.refresh_icon()
			helpers.assert_eq(w.last("menubar.setTitle")[1], " 40 %")
			w.clear()
			w.menu.set_status_text(nil, "ignored")
			helpers.assert_eq(drawn(w), {
				{ "menubar.setTooltip", "t:accessibility.tray_tip" },
				{ "menubar.setTitle", "" },
				{ "menubar.setIcon", w.logo, false },
				{ "menubar.setTitle", "" },
			})
			helpers.assert_eq(w.lines("debug"), { "Menu-bar status text set to nil." })
		end)
	end)

	helpers.it("accepts only text as a status and as its tooltip", function()
		World.run(function(w)
			w.start()
			w.menu.set_status_text("on", 12)
			helpers.assert_eq(w.last("menubar.setTooltip")[1], "t:accessibility.tray_tip")
			helpers.assert_eq(w.last("menubar.setTitle")[1], " on")
			for _, refused in ipairs({ "", 5 }) do
				w.menu.set_status_text(refused, "tip")
				helpers.assert_eq(w.last("menubar.setTitle")[1], "")
				helpers.assert_eq(w.last("menubar.setTooltip")[1], "t:accessibility.tray_tip")
			end
		end)
	end)

	helpers.it("gives the AI menu an icon that takes a text, and a reset", function()
		World.run(function(w)
			w.start()
			local deps = w.options("llm.create")
			w.clear()
			deps.update_icon("AI")
			helpers.assert_eq(w.last("menubar.setTitle")[1], " AI")
			deps.update_icon(true)
			helpers.assert_eq(w.last("menubar.setTitle")[1], " true")
			w.logo_files[ACTIVE] = false
			deps.update_icon(true)
			helpers.assert_eq(w.last("menubar.setTitle")[1], "⚠︎ true")
			w.logo_files[ACTIVE] = nil
			w.clear()
			deps.update_icon()
			helpers.assert_eq(w.last("menubar.setTitle")[1], "", "a text drawn once is not the drawn state")
			w.clear()
			deps.reset_menubar()
			helpers.assert_eq(drawn(w), { { "menubar.setIcon" }, { "menubar.setTitle", "" } })
		end)
	end)
end)
