--- common/tests/lua/keyboard/home_row_editor_contract.lua

--- ==============================================================================
--- MODULE: Home Row Window Contract
--- DESCRIPTION:
--- What every message of the home row window writes in tap_hold.toml, what it
--- refuses, and what its test field is told, run by both Lua drivers. The Windows
--- session answers the same cases in unit/tap_hold/ui/test_home_row_window.ahk.
--- ==============================================================================

local M = {}

--- A session over a document held in memory.
--- @param document table
--- @param read_board function () -> the decoded shared home_row.toml.
--- @param extra table|nil More ports.
local function session_over(document, read_board, extra)
	local host = { document = document, writes = 0, pushed = {}, refuse = false, aside = {} }
	local ports = {
		platform = "linux",
		read = function() return host.document end,
		write = function(_, mutate)
			if host.refuse then return false end
			host.writes = host.writes + 1
			mutate(host.document)
			return true
		end,
		board = read_board,
		layout = function() return "Test layout", { base = { KeyA = "a" } } end,
		lone_tap_ms = function() return 500 end,
		set_aside = function(on) host.aside[#host.aside + 1] = on end,
		push = function(message) host.pushed[#host.pushed + 1] = message end,
	}
	for name, port in pairs(extra or {}) do ports[name] = port end
	host.session = require("tap_hold.engine.home_row_editor").new(ports)
	host.first = host.session:handle("ready")
	function host.send(action, message)
		message = message or {}
		message.action, message.session = action, host.first.session
		return (host.session:handle(message))
	end
	return host
end

local function register_changes(helpers, driver, read_board)
	helpers.describe("home row window, changes on " .. driver .. " (home-row-window)", function()
		helpers.it("shows the settings in force, the board and the layout", function()
			local state = session_over({ home_row = { enabled = true, hold_ms = 300 } }, read_board).first
			helpers.assert_eq({ state.settings.enabled, state.settings.hold_ms, state.settings.preset }, { true, 300, "gacs" })
			helpers.assert_eq({ state.layout, state.levels.base.KeyA }, { "Test layout", "a" })
			helpers.assert_eq(state.board.default_preset.linux, "gacs")
			helpers.assert_nil(state.reason)
		end)

		helpers.it("replaces its own table and keeps the rest of the file", function()
			local host = session_over({ tap_hold = { inherit_defaults = true }, home_row = { hold_ms = 300 } }, read_board)
			local state = host.send("set", { home_row = { enabled = true, keys = { KeyA = "shift", KeyS = "" } } })
			helpers.assert_eq(state.notice, "saved")
			helpers.assert_eq(host.document, { tap_hold = { inherit_defaults = true },
				home_row = { enabled = true, keys = { KeyA = "shift", KeyS = "" } } })
			helpers.assert_eq({ state.settings.keys, state.settings.hold_ms }, { { KeyA = "shift" }, 250 })
		end)

		helpers.it("leaves no table for the defaults", function()
			local host = session_over({ home_row = { enabled = true } }, read_board)
			helpers.assert_eq(host.send("set", { home_row = {} }).settings.enabled, false)
			helpers.assert_eq(host.document, {})
		end)

		helpers.it("writes nothing the drivers would refuse", function()
			local host = session_over({}, read_board)
			for _, wrong in ipairs({ { enabled = "yes" }, { hold_ms = 5 }, { preset = "abcd" }, { colour = 1 },
				{ keys = { KeyG = "ctrl" } }, { keys = { KeyA = "hyper" } }, { hands = { KeyA = "foot" } }, { one_shot_hand = "none" } }) do
				helpers.assert_eq(host.send("set", { home_row = wrong }).notice, "write_refused")
			end
			helpers.assert_nil(host.send("set", { home_row = "all" }))
			helpers.assert_eq({ host.writes, host.document }, { 0, {} })
		end)

		helpers.it("says when a write is refused, and shows what the file still holds", function()
			local host = session_over({}, read_board)
			host.refuse = true
			local state = host.send("set", { home_row = { enabled = true } })
			helpers.assert_eq({ state.notice, state.settings.enabled }, { "write_refused", false })
		end)
	end)
end

local function register_test_field(helpers, driver, read_board)
	helpers.describe("home row window, test field on " .. driver .. " (home-row-window)", function()
		helpers.it("decides the page's keys itself where the driver cannot tell, its rules set aside", function()
			local host = session_over({ home_row = { enabled = true } }, read_board)
			host.send("test", { on = true })
			for _, key in ipairs({ { "KeyF", 1, 1000 }, { "KeyJ", 1, 1050 }, { "KeyJ", 0, 1100 }, { "KeyF", 0, 1150 } }) do
				host.send("key", { code = key[1], value = key[2], at = key[3] })
			end
			local told = {}
			for _, message in ipairs(host.pushed) do told[#told + 1] = message.decision end
			helpers.assert_eq(told[1], { code = "KeyF", became = "modifier", why = "nested", waited = 100, modifier = "shift" })
			host.send("test", { on = false })
			helpers.assert_eq(host.aside, { true, false })
			local before = #host.pushed
			host.send("key", { code = "KeyF", value = 1, at = 2000 })
			helpers.assert_eq(#host.pushed, before, "nothing is decided once the field is left")
		end)

		helpers.it("tells the page when a letter held alone is decided", function()
			local host = session_over({ home_row = { enabled = true } }, read_board)
			host.send("test", { on = true })
			host.send("key", { code = "KeyF", value = 1, at = 1000 })
			local deadline = host.pushed[#host.pushed].deadline
			helpers.assert_eq(deadline, 1250)
			host.send("tick", { at = deadline })
			helpers.assert_eq(host.pushed[#host.pushed - 1].decision.why, "delay")
			helpers.assert_eq(host.pushed[#host.pushed].deadline, false)
		end)

		helpers.it("opens on a file with a wrong value, and still tells its decisions", function()
			local host = session_over({ home_row = { enabled = true, hold_ms = 5 } }, read_board)
			helpers.assert_eq({ host.first.settings.enabled, host.first.settings.hold_ms }, { true, 250 })
			host.send("test", { on = true })
			host.send("key", { code = "KeyF", value = 1, at = 1000 })
			host.send("tick", { at = 1250 })
			helpers.assert_eq(host.pushed[#host.pushed - 1].decision,
				{ code = "KeyF", became = "modifier", why = "delay", waited = 250, modifier = "shift" })
		end)

		helpers.it("decides nothing while the setting is off", function()
			local host = session_over({}, read_board)
			host.send("test", { on = true })
			host.send("key", { code = "KeyF", value = 1, at = 1000 })
			helpers.assert_eq(#host.pushed, 0)
		end)

		helpers.it("passes on the driver's own decisions, and stops when the window closes", function()
			local watched
			local host = session_over({ home_row = { enabled = true } }, read_board, { test = function(decide) watched = decide return true end })
			host.send("test", { on = true })
			watched("KeyD", "letter", "typing", 0.4)
			helpers.assert_eq(host.pushed[1].decision, { code = "KeyD", became = "letter", why = "typing", waited = 0, modifier = "ctrl" })
			helpers.assert_eq(host.aside, {}, "the driver's own rules stay at work")
			host.session:handle({ action = "cancel", session = host.first.session })
			helpers.assert_nil(watched)
			helpers.assert_nil(host.send("set", { home_row = {} }))
		end)
	end)
end

--- Registers the contract.
--- @param helpers table The driver's test helpers.
--- @param driver string
--- @param read_board function () -> the decoded shared home_row.toml.
function M.register(helpers, driver, read_board)
	register_changes(helpers, driver, read_board)
	register_test_field(helpers, driver, read_board)
end

return M
