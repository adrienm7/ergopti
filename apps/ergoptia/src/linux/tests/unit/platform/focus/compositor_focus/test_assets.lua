--- tests/unit/platform/focus/compositor_focus/test_assets.lua

--- ==============================================================================
--- MODULE: Compositor focus — the desktop-side files agree with the daemon
--- DESCRIPTION:
--- The GNOME Shell extension, the KWin script, the worker and the installer
--- each spell the bus name, the interface or the package identity, because
--- JavaScript and bash cannot read the Lua owner. A rename on one side would
--- leave every call unanswered and the focus silently unknown, so each copy is
--- pinned here to platform/focus/compositor_focus.lua and to the package metadata.
--- ==============================================================================

local helpers = require("tests.helpers")

local function read(relative)
	local handle = assert(io.open(helpers.driver_root() .. "/" .. relative, "rb"), relative)
	local text = handle:read("*a")
	handle:close()
	return text
end

local function constant(text, name)
	return text:match("const " .. name .. " = '([^']+)';")
end

helpers.describe("compositor_focus: shipped desktop files", function()
	helpers.it("(wayland-desktop-focus) the extension and the KWin script call the daemon's name", function()
		local Focus = helpers.load_module("platform.focus.compositor_focus")
		for _, path in ipairs({ "platform/desktop_focus/gnome/extension.js", "platform/desktop_focus/kwin/contents/code/main.js" }) do
			local text = read(path)
			helpers.assert_eq(constant(text, "BUS_NAME"), Focus.BUS_NAME, path)
			helpers.assert_eq(constant(text, "OBJECT_PATH"), Focus.OBJECT_PATH, path)
			helpers.assert_eq(constant(text, "INTERFACE"), Focus.INTERFACE, path)
			helpers.assert_true(text:find("'Activated'", 1, true) ~= nil and text:find("'Cleared'", 1, true) ~= nil, path)
		end
		local Worker = helpers.load_module("platform.focus.compositor_focus_worker")
		helpers.assert_true(Worker.INTROSPECTION:find('<interface name="' .. Focus.INTERFACE .. '">', 1, true) ~= nil,
			"the worker exports the interface the desktops call")
	end)

	helpers.it("(gnome-runtime-switch) the extension exports the layout switch the daemon calls", function()
		local Switch = helpers.load_module("layouts.adapters.input_source_switch")
		local text = read("platform/desktop_focus/gnome/extension.js")
		helpers.assert_eq(constant(text, "INPUT_SOURCE_PATH"), Switch.GNOME_SWITCH_PATH)
		helpers.assert_eq(constant(text, "INPUT_SOURCE_INTERFACE"), Switch.GNOME_SWITCH_INTERFACE)
		helpers.assert_true(text:find('<method name="Activate">', 1, true) ~= nil
			and text:find('<arg type="b" direction="out"', 1, true) ~= nil, "Activate(s) -> b, as the plan expects")
		helpers.assert_true(text:find("source.activate(true)", 1, true) ~= nil,
			"an interactive activation, as the Shell's own switcher, so the recent list follows")
	end)

	helpers.it("(wayland-desktop-focus) the installer and the worker name the shipped packages", function()
		local json = require("core.text.engine.json")
		local gnome = json.decode(read("platform/desktop_focus/gnome/metadata.json"))
		local kwin = json.decode(read("platform/desktop_focus/kwin/metadata.json"))
		local installer = read("install/compositor_focus.sh")
		helpers.assert_eq(installer:match('\nGNOME_FOCUS_UUID="([^"]+)"'), gnome.uuid)
		helpers.assert_eq(helpers.load_module("platform.focus.compositor_focus").GNOME_EXTENSION_UUID, gnome.uuid,
			"the worker asks GNOME Shell for the extension the installer ships")
		helpers.assert_eq(installer:match('\nKWIN_FOCUS_ID="([^"]+)"'), kwin.KPlugin.Id)
		helpers.assert_eq(helpers.load_module("platform.focus.compositor_focus_worker").KWIN_SCRIPT_ID, kwin.KPlugin.Id)
		helpers.assert_eq(kwin["X-Plasma-MainScript"], "code/main.js")
		helpers.assert_eq(kwin.KPackageStructure, "KWin/Script")
		-- GNOME refuses to load an extension that does not list the running
		-- version; the module syntax the extension uses needs 45 or later.
		helpers.assert_eq(gnome["shell-version"][1], "45")
		-- Every major version from there on, through 51: Fedora 44 and Ubuntu
		-- 26.04 ship GNOME 50, rawhide 51, and a list that stopped at 49 left
		-- the extension OUT_OF_DATE there, with per-application rules and the
		-- layout switch silently off (proved loading on 50.6 and 51.1 in
		-- headless Fedora sessions, 2026-11-25).
		for index, version in ipairs(gnome["shell-version"]) do
			helpers.assert_eq(version, tostring(44 + index), "contiguous shell versions")
		end
		helpers.assert_true(#gnome["shell-version"] >= 7, "GNOME 50 and 51 are listed")
	end)
end)
