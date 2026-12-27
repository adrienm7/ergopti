--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_system_status.lua

--- ==============================================================================
--- MODULE: Gestures menu system status
--- DESCRIPTION:
--- The macOS section: the conflicts still on, the pinch state, the refresh row
--- and the grayed reason row while Accessibility is missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.gestures_menu_fixture")

local TRANSLATED = {
	["gestures.system.conflicts_caption"] = "Conflicts: %s",
	["gestures.system.clear"] = "All clear",
}

local function status(conflicts, pinch, body, extra)
	F.run({ setup = function(runtime, f)
		f.translations = TRANSLATED
		runtime.conflicts, runtime.pinch = conflicts, pinch
		if extra then extra(runtime, f) end
	end }, function(f)
		f.build()
		body(f, F.find(f.item.submenu, #conflicts == 0 and "All clear" or "Conflicts: " .. #conflicts))
	end)
end

local function titles(rows)
	local result = {}
	for _, row in ipairs(rows) do result[#result + 1] = row.title end
	return result
end

helpers.describe("gestures menu: system gesture status", function()
	helpers.it("lists each conflict, clickable to the settings, under their count", function()
		status({ { label = "first" }, { label = "second" } }, nil, function(f, row)
			helpers.assert_eq(titles(row.menu), { "first", "second", "gestures.system.pinch_unknown", "ui_apps.btn_refresh" })
			row.menu[1].fn()
			row.menu[2].fn()
			helpers.assert_eq(#F.calls(f, "open_system_gestures"), 2)
			helpers.assert_nil(F.find(f.item.submenu, "All clear"))
		end)
	end)

	helpers.it("counts a single conflict", function()
		status({ { label = "only" } }, nil, function(_, row)
			helpers.assert_eq(row.menu[1].title, "only")
		end)
	end)

	helpers.it("renders with the caller's section captions", function()
		F.run({ context = function(ctx)
			ctx.section_label = function(key) return "Counted " .. key end
		end }, function(f)
			f.build()
			helpers.assert_true(F.find(f.item.submenu, "Counted menu.gestures.header_system") ~= nil)
		end)
	end)

	helpers.it("says all is clear without a conflict", function()
		status({}, nil, function(f, row)
			helpers.assert_eq(titles(row.menu), { "gestures.system.pinch_unknown", "ui_apps.btn_refresh" })
			helpers.assert_nil(F.find(f.item.submenu, "Conflicts: 0"))
		end)
	end)

	for _, case in ipairs({ { true, "gestures.system.pinch_enabled" }, { "on", "gestures.system.pinch_enabled" },
		{ false, "gestures.system.pinch_disabled" }, { nil, "gestures.system.pinch_unknown" } }) do
		helpers.it("shows the pinch state " .. tostring(case[1]) .. " once, clickable to the settings", function()
			status({}, case[1], function(f, row)
				helpers.assert_eq(titles(row.menu), { case[2], "ui_apps.btn_refresh" })
				row.menu[1].fn()
				helpers.assert_eq(#F.calls(f, "open_system_gestures"), 1)
			end)
		end)
	end

	helpers.it("refreshes the cached system gestures and rebuilds afterwards", function()
		status({}, true, function(f, row)
			helpers.assert_eq(row.menu[2].fn(), true)
			local refreshes = F.calls(f, "refresh")
			helpers.assert_eq(#refreshes, 1)
			helpers.assert_true(refreshes[1][2] == f.ctx.updateMenu)
		end)
	end)

	for _, broken in ipairs({ "gesture_system_macos_children", "gesture_system_status_macos_frame", "two_rows" }) do
		helpers.it("shows no status when its declared frame fails (" .. broken .. ")", function()
			F.run({}, function(f)
				local renderer = require("menu.engine.manifest_menu")
				local render = renderer.template_rows
				renderer.template_rows = function(key, ...)
					if key == broken then return nil end
					if broken == "two_rows" and key == "gesture_system_status_macos_frame" then
						return { { label = "extra one" }, { label = "extra two" } }
					end
					return render(key, ...)
				end
				f.build()
				helpers.assert_nil(F.find(f.item.submenu, "gestures.system.clear"))
				helpers.assert_nil(F.find(f.item.submenu, "extra one"))
				helpers.assert_true(F.find(f.item.submenu, "menu.gestures.system_settings") ~= nil)
			end)
		end)
	end
end)

helpers.describe("gestures menu: a status frame the manifest lacks", function()
	helpers.it("reports the missing children frame without a second error about the status", function()
		F.run({}, function(f)
			local renderer = require("menu.engine.manifest_menu")
			local render = renderer.template_rows
			renderer.template_rows = function(key, ...)
				if key == "gesture_system_macos_children" then return render("absent_frame", ...) end
				return render(key, ...)
			end
			f.build()
			helpers.assert_true(#F.logged(f, "absent_frame") > 0, "the missing frame is reported")
			helpers.assert_eq(#F.logged(f, "gesture_system_status_clear"), 0)
		end)
	end)
end)

helpers.describe("gestures menu: waiting for Accessibility", function()
	local function gate(open)
		return function()
			package.loaded["keyboard.adapters.event_tap_gate"] = {
				is_open = function() return open end, on_change = function() end,
			}
		end
	end

	helpers.it("adds its grayed reason row and marks the parent while the permission is missing", function()
		F.run({ setup = gate(false) }, function(f)
			f.build()
			local row = F.find(f.item.submenu, "menu.accessibility.waiting")
			helpers.assert_true(row ~= nil)
			helpers.assert_eq(row.disabled, true)
			local decorated = f.item.label
			helpers.assert_true(decorated ~= "menu.gestures.title")
			helpers.assert_true(decorated:find("menu.gestures.title", 1, true) ~= nil)
		end)
	end)

	helpers.it("adds nothing once the permission is granted", function()
		F.run({ setup = gate(true) }, function(f)
			f.build()
			helpers.assert_nil(F.find(f.item.submenu, "menu.accessibility.waiting"))
			helpers.assert_eq(f.item.label, "menu.gestures.title")
		end)
	end)
end)
