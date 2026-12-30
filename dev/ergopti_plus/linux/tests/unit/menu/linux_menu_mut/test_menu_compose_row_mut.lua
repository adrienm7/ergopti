--- tests/unit/menu/linux_menu_mut/test_menu_compose_row_mut.lua

--- ==============================================================================
--- MODULE: Compose Input Method Row Paths And States (Linux)
--- DESCRIPTION:
--- Where the installer's state word is read, which label each word draws and
--- what is logged for a word nobody knows.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")
local Fixture = require("tests.support.menu.menu_compose_row_mut_fixture")
local STATE = Fixture.STATE
local with_row = Fixture.with_row
local env = Fixture.env
local context = Fixture.context

helpers.describe("compose input method row: state file and labels", function()
	helpers.it("reads the installer's state file in the user XKB tree (menu-mut)", function()
		with_row(function(Row)
			helpers.assert_eq(Row.STATE_FILE, STATE)
			helpers.assert_eq(Row.ROOT_ENV, "ERGOPTI_XKB_USER_ROOT")
			helpers.assert_eq(Row.state_path(env({ ERGOPTI_XKB_USER_ROOT = "/x/xkb" })), "/x/xkb/" .. STATE)
			helpers.assert_eq(Row.state_path(env({ ERGOPTI_XKB_USER_ROOT = "" })), "/home/u/.config/xkb/" .. STATE)
			helpers.assert_eq(Row.state_path(env({})), "/home/u/.config/xkb/" .. STATE)
			doubles.with_fields(os, { getenv = env({ ERGOPTI_XKB_USER_ROOT = "/from/env" }) }, function()
				helpers.assert_eq(Row.state_path(), "/from/env/" .. STATE)
			end)
		end)
	end)

	helpers.it("names one label for every installer state (menu-mut)", function()
		with_row(function(Row)
			helpers.assert_eq(Row.label_key("ibus_active"), "menu.layout.compose_ibus")
			helpers.assert_eq(Row.label_key("other_active"), "menu.layout.compose_other_input_method")
			helpers.assert_eq(Row.label_key("no_ibus"), "menu.layout.compose_single_character")
			helpers.assert_eq(Row.label_key("ibus_enabled", "ibus"), "menu.layout.compose_ibus")
			helpers.assert_eq(Row.label_key("ibus_enabled", "xim"), "menu.layout.compose_ibus_next_login")
			helpers.assert_eq(Row.label_key("ibus_enabled", nil), "menu.layout.compose_ibus_next_login")
			helpers.assert_eq(Row.label_key("unknown"), nil)
		end)
	end)

	helpers.it("draws one disabled row from the state word and the login's IM module (menu-mut)", function()
		with_row(function(Row, lines)
			local paths = {}
			local rows = Row.rows(context("ibus_enabled\n", { GTK_IM_MODULE = "ibus", ERGOPTI_XKB_USER_ROOT = "/x" }, paths))
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(rows[1].label, "t:menu.layout.compose_ibus")
			helpers.assert_eq(rows[1].disabled, true)
			helpers.assert_eq(paths[1], "/x/" .. STATE)
			helpers.assert_eq(Row.rows(context("ibus_enabled", {}))[1].label, "t:menu.layout.compose_ibus_next_login")
			helpers.assert_eq(Row.rows(context("no_ibus \n\n", {}))[1].label, "t:menu.layout.compose_single_character")
			helpers.assert_eq(#lines, 0)
		end)
	end)

	helpers.it("draws nothing without a state file and logs an unknown word (menu-mut)", function()
		with_row(function(Row, lines)
			helpers.assert_eq(#Row.rows(context(nil)), 0)
			helpers.assert_eq(#lines, 0)
			for _, text in ipairs({ "nonsense\n", "no_ibus extra", "" }) do
				helpers.assert_eq(#Row.rows(context(text, { ERGOPTI_XKB_USER_ROOT = "/x" })), 0, text)
			end
			helpers.assert_eq(#lines, 3)
			helpers.assert_eq(lines[1], "error|menu.ui.compose_input_method_row|Unknown Compose input method state in /x/"
				.. STATE .. ": " .. string.format("%q", "nonsense\n") .. ".")
		end)
	end)
end)


helpers.describe("compose input method row: state file and labels", function()
	helpers.it("reads the real file in binary and tolerates its absence (menu-mut)", function()
		with_row(function(Row)
			local dir = os.tmpname()
			os.remove(dir)
			assert(os.execute("mkdir -p '" .. dir .. "'"))
			local ctx = { t = function(key) return key end, getenv = env({ ERGOPTI_XKB_USER_ROOT = dir }) }
			helpers.assert_eq(#Row.rows(ctx), 0)
			local handle = assert(io.open(dir .. "/" .. STATE, "wb"))
			handle:write("other_active\n")
			handle:close()
			local real_open, modes, closed = io.open, {}, 0
			doubles.with_fields(io, { open = function(path, mode)
				modes[#modes + 1] = mode
				local file = real_open(path, mode)
				if not file then return nil end
				return { read = function(_, what) return file:read(what) end,
					close = function() closed = closed + 1; return file:close() end }
			end }, function()
				helpers.assert_eq(Row.rows(ctx)[1].label, "menu.layout.compose_other_input_method")
			end)
			helpers.assert_eq(modes[1], "rb")
			helpers.assert_eq(closed, 1)
			os.remove(dir .. "/" .. STATE)
			os.remove(dir)
		end)
	end)

	helpers.it("falls back to the process environment (menu-mut)", function()
		with_row(function(Row)
			doubles.with_fields(os, { getenv = env({ ERGOPTI_XKB_USER_ROOT = "/env", GTK_IM_MODULE = "ibus" }) }, function()
				local paths = {}
				local ctx = context("ibus_enabled", {}, paths)
				ctx.getenv = nil
				helpers.assert_eq(Row.rows(ctx)[1].label, "t:menu.layout.compose_ibus")
				helpers.assert_eq(paths[1], "/env/" .. STATE)
			end)
		end)
	end)
end)
