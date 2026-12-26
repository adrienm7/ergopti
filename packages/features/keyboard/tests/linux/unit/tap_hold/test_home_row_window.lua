--- tests/unit/keyboard/tap_hold/test_home_row_window.lua

--- ==============================================================================
--- MODULE: Home Row Window Test (Linux)
--- DESCRIPTION:
--- The host over a real tap_hold.toml, the tray's real writer and the running
--- hook: a change is saved and in force at once, and the test field is told what
--- the hook decided of the keys it received.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.keyboard.tap_dance_session")

local KEY_F, KEY_J = 33, 36
local REPLACED = { "core.ui.ui.webview_manager", "keyboard.ui.typed_layout", "tap_hold.engine.writer",
	"tap_hold.engine.manager", "tap_hold.ui.home_row", "core.ui.ui.session_window" }

--- Runs body(host, drive) with the window open on the session's file.
local function with_window(text, body)
	Session.with_session(Session.HEAD .. text, function(drive, s)
		local saved = {}
		for _, name in ipairs(REPLACED) do saved[name] = package.loaded[name] end
		local host = { scripts = {} }
		package.loaded["core.ui.ui.webview_manager"] = {
			show = function() return true end, current_epoch = function() return 7 end,
			eval_js = function(_, script) host.scripts[#host.scripts + 1] = script return true end,
		}
		package.loaded["keyboard.ui.typed_layout"] = { now = function() return "Test", { base = { KeyF = "e" } } end }
		package.loaded["tap_hold.engine.manager"] = s.manager
		package.loaded["tap_hold.engine.writer"] = Session.writer(s)
		package.loaded["tap_hold.ui.home_row"], package.loaded["core.ui.ui.session_window"] = nil, nil
		local ok, detail = xpcall(function()
			local Window = require("tap_hold.ui.home_row")
			helpers.assert_eq(Window.bridge_name, require("core.ui.ui.webkit_host").APP_BRIDGES.home_row)
			helpers.assert_eq(Window.open(), true)
			local context = { epoch = 7, close_owned_window = function() return true end }
			local function message(script) return require("core.text.engine.json").decode(script:match("receiveHomeRow%((.*)%)")) end
			function host.last() return message(host.scripts[#host.scripts]) end
			function host.told()
				local decisions = {}
				for _, script in ipairs(host.scripts) do decisions[#decisions + 1] = message(script).decision end
				return decisions
			end
			Window.on_message("ready", nil, context)
			host.token = host.last().session
			function host.send(message)
				message.session = host.token
				Window.on_message(message, nil, context)
			end
			body(host, drive, s)
			Window._reset()
		end, debug.traceback)
		for _, name in ipairs(REPLACED) do package.loaded[name] = saved[name] end
		if not ok then error(detail, 0) end
	end)
end

local SHORTCUT = { { KEY_F, 1, 1000 }, { KEY_J, 1, 1050 }, { KEY_J, 0, 1090 }, { KEY_F, 0, 1130 } }

helpers.describe("the window of the home row modifiers (home-row-window)", function()
	helpers.it("turns them on at once, and tells what each letter became", function()
		with_window("", function(host, drive)
			helpers.assert_eq({ host.last().platform, host.last().levels.base.KeyF }, { "linux", "e" })
			helpers.assert_eq((drive(SHORTCUT)), "33:1 36:1 36:0 33:0")
			host.send({ action = "set", home_row = { enabled = true } })
			helpers.assert_eq(host.last().notice, "saved")
			host.send({ action = "test", on = true })
			local later = {}
			for index, event in ipairs(SHORTCUT) do later[index] = { event[1], event[2], event[3] + 5000 } end
			helpers.assert_eq((drive(later)), "42:1 36:1 36:0 42:0")
			helpers.assert_eq(host.told(), { { code = "KeyF", became = "modifier", why = "nested", waited = 90, modifier = "shift" },
				{ code = "KeyJ", became = "letter", why = "shortcut", waited = 0, modifier = "shift" } })
			host.send({ action = "test", on = false })
			local before = #host.scripts
			for index, event in ipairs(SHORTCUT) do later[index] = { event[1], event[2], event[3] + 9000 } end
			helpers.assert_eq((drive(later)), "42:1 36:1 36:0 42:0", "the modifiers stay in force once the field is left")
			helpers.assert_eq(#host.scripts, before)
		end)
	end)

	helpers.it("says why nothing happens while the tap-holds are off", function()
		with_window("", function(host, _, s)
			helpers.assert_nil(host.last().reason)
			s.manager.set_enabled(false)
			host.send({ action = "set", home_row = { enabled = true } })
			helpers.assert_eq(host.last().reason, "home_row.off_reason")
		end)
	end)
end)
