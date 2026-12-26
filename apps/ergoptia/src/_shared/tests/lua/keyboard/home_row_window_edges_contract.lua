--- _shared/tests/lua/keyboard/home_row_window_edges_contract.lua

--- ==============================================================================
--- MODULE: Home Row Window and Settings Edges Contract
--- DESCRIPTION:
--- What the home row window and the reader of `[home_row]` do at their edges:
--- the reasons told, what a missing port leaves, and the test field.
--- ==============================================================================

local Editor = require("tap_hold.engine.home_row_editor")
local Settings = require("tap_hold.engine.home_row_settings")

local M = {}

local function is_table(value) return type(value) == "table" and value[1] == nil end

local function ports_of(host, board)
	return {
		platform = "linux",
		read = function() return host.document end,
		write = function(what, mutate)
			host.writes[#host.writes + 1] = what
			mutate(host.document)
			return host.saved
		end,
		board = function() return board end,
		layout = function() return "Test layout", {} end,
		lone_tap_ms = function() return 500 end,
		push = function(message) host.pushed[#host.pushed + 1] = message end,
	}
end

--- @param extra table|nil Ports added to the required ones.
local function session_over(document, board, extra)
	local host = { document = document, writes = {}, pushed = {}, saved = true }
	local ports = ports_of(host, board)
	for name, port in pairs(extra or {}) do ports[name] = port end
	host.session = Editor.new(ports)
	host.first = host.session:handle("ready")
	function host.send(action, message)
		message = message or {}
		message.action, message.session = action, host.first.session
		return (host.session:handle(message))
	end
	return host
end

local function window_cases(helpers, board)
	helpers.it("names its page, the page's bridge, its receiver and its off reason", function()
		helpers.assert_eq({ Editor.APP_ID, Editor.BRIDGE_NAME, Editor.RECEIVE, Editor.OFF_REASON },
			{ "home_row", "home_row_bridge", "receiveHomeRow", "home_row.off_reason" })
	end)

	helpers.it("needs its platform and every required port", function()
		for _, name in ipairs({ "platform", "read", "write", "board", "layout", "push" }) do
			local ports = ports_of({}, board)
			ports[name] = nil
			local ok, err = pcall(Editor.new, ports)
			local needle = name == "platform" and "needs its platform and its ports" or "needs its " .. name .. " port"
			helpers.assert_true(not ok and tostring(err):find("home row window " .. needle, 1, true) ~= nil, tostring(err))
		end
	end)

	helpers.it("gives each window its own token, and hears nothing before it is ready", function()
		local host = { document = {}, writes = {}, pushed = {}, saved = true }
		local first, second = Editor.new(ports_of(host, board)), Editor.new(ports_of(host, board))
		helpers.assert_true(first.token:match("^home%-row%-%d+$") ~= nil, first.token)
		helpers.assert_true(first.token ~= second.token)
		helpers.assert_nil((first:handle({ action = "set", home_row = {}, session = first.token })))
		helpers.assert_eq(host.writes, {})
	end)

	helpers.it("shows the fingering and why the home row cannot run, when the driver tells", function()
		local state = session_over({}, board, { fingering = function() return "profile" end,
			reason = function() return "home_row.why" end }).first
		helpers.assert_eq({ state.fingering, state.reason, state.platform }, { "profile", "home_row.why", "linux" })
		state = session_over({}, board).first
		helpers.assert_eq({ state.fingering, state.reason }, {})
	end)

	helpers.it("names what it writes, and says when the write is refused", function()
		local host = session_over({}, board)
		helpers.assert_eq(host.send("set", { home_row = { enabled = true } }).notice, "saved")
		helpers.assert_eq(host.writes, { "home row" })
		host.saved = "yes"
		helpers.assert_eq(host.send("set", { home_row = {} }).notice, "write_refused")
	end)

	helpers.it("refuses a list or a word where a table of keys belongs", function()
		local host = session_over({}, board)
		for _, wrong in ipairs({ { "left" }, "left" }) do
			helpers.assert_eq(host.send("set", { home_row = { hands = wrong } }).notice, "write_refused")
		end
		helpers.assert_eq(host.writes, {})
	end)

	helpers.it("opens in the driver's window", function()
		local host = { document = {}, writes = {}, pushed = {} }
		local opened
		local window = { open = function(_, make) opened = make(); return true end }
		helpers.assert_eq(Editor.open(window, function() return ports_of(host, board) end), true)
		helpers.assert_true(opened.session ~= nil)
	end)

	helpers.it("keeps the Studio's fingering profile in the Studio's folder", function()
		helpers.assert_eq(Editor.fingering_path("cfg", { source = { folder = "src" }, studio = { profile_file = "p.json" } }),
			"cfg/src/p.json")
	end)
end

--- A test field whose driver tells nothing, with a record of what is set aside.
local function field(board, extra)
	local aside = {}
	local ports = { set_aside = function(on) aside[#aside + 1] = on end }
	for name, port in pairs(extra or {}) do ports[name] = port end
	local host = session_over({ home_row = { enabled = true } }, board, ports)
	host.aside = aside
	return host
end

local function test_field_cases(helpers, board)
	helpers.it("hears only presses and releases with a code and a time", function()
		local host = field(board)
		host.send("test", { on = true })
		for _, message in ipairs({ { code = 3, value = 1, at = 1 }, { code = "KeyF", value = 1, at = "1" },
			{ code = "KeyF", value = 2, at = 1 }, { code = "KeyF", value = "1", at = 1 } }) do
			helpers.assert_nil(host.send("key", message))
		end
		helpers.assert_eq(host.pushed, {})
		helpers.assert_nil(host.send("tick", { at = "1" }))
		helpers.assert_eq(host.pushed, {})
		helpers.assert_nil(host.send("tick", { at = 1 }))
		helpers.assert_eq(host.pushed, { { session = host.first.session, deadline = false } })
	end)

	helpers.it("ignores a key and a tick before the field is entered", function()
		local host = field(board)
		helpers.assert_nil(host.send("key", { code = "KeyF", value = 1, at = 1 }))
		helpers.assert_nil(host.send("tick", { at = 1 }))
		helpers.assert_eq(host.pushed, {})
	end)

	helpers.it("sets the driver aside once per entry, and gives it back once", function()
		local host = field(board)
		host.send("test", { on = "yes" })
		helpers.assert_eq(host.aside, {})
		host.send("test", { on = true })
		host.send("test", { on = true })
		helpers.assert_eq(host.aside, { true, false, true })
		host.session:close()
		host.session:close()
		helpers.assert_eq(host.aside, { true, false, true, false })
	end)

	helpers.it("decides the keys itself when the driver says it cannot tell", function()
		local asked = {}
		local host = field(board, { test = function(decide) asked[#asked + 1] = decide or false return false end })
		host.send("test", { on = true })
		host.send("key", { code = "KeyF", value = 1, at = 1000 })
		helpers.assert_eq(host.pushed[1].deadline, 1250)
		host.send("test", { on = false })
		helpers.assert_eq(#asked, 1, "a driver that never told is not told to stop")
		helpers.assert_eq(host.aside, { true, false })
	end)

	helpers.it("works where the driver has nothing to set aside", function()
		local host = session_over({ home_row = { enabled = true } }, board)
		host.send("test", { on = true })
		host.send("key", { code = "KeyF", value = 1, at = 1000 })
		host.send("key", { code = "KeyF", value = 0, at = 1100 })
		helpers.assert_eq(host.pushed[#host.pushed - 1].decision.why, "released_first")
		host.send("test", { on = false })
	end)

	helpers.it("rounds the time waited, and drops a decision that comes after its end", function()
		local watched
		local host = field(board, { test = function(decide) watched = decide or watched return true end })
		host.send("test", { on = true })
		watched("KeyD", "letter", "typing", 0.5)
		helpers.assert_eq(host.pushed[1].decision.waited, 1)
		host.session:close()
		watched("KeyD", "letter", "typing", 1)
		helpers.assert_eq(#host.pushed, 1)
	end)
end

local function read(board, stored, system)
	local reported = {}
	local settings = Settings.read({ home_row = stored }, board, system or "linux", is_table, function(path, detail)
		reported[#reported + 1] = table.concat(path, ".") .. " | " .. tostring(detail)
	end)
	table.sort(reported)
	return settings, reported
end

local function settings_cases(helpers, board)
	helpers.it("names its section and its data file", function()
		helpers.assert_eq({ Settings.SECTION, Settings.DATA_PATH }, { "home_row", "tap_hold/data/home_row.toml" })
	end)

	helpers.it("gives the reason of each value it leaves out", function()
		local settings, reported = read(board, { enabled = 1, hold_ms = 99, prior_idle_ms = 1.5, quick_tap_ms = "1",
			colour = 1, preset = "abcd", one_shot_hand = "none", hands = { KeyA = "foot", Nope = "left" },
			keys = { KeyG = "ctrl", KeyA = "hyper" } })
		local ms = "it must be a whole number of ms from "
		helpers.assert_eq(reported, {
			"home_row.colour | no home row setting has this name",
			"home_row.enabled | it must be true or false",
			"home_row.hands.KeyA | a key of the typing block is under left or right",
			"home_row.hands.Nope | a key of the typing block is under left or right",
			"home_row.hold_ms | " .. ms .. "100 to 1000",
			"home_row.keys.KeyA | it must hold ctrl, shift, alt or super",
			"home_row.keys.KeyG | it is not a key of the home row",
			"home_row.one_shot_hand | it must be left, right or both",
			"home_row.preset | no order has this name",
			"home_row.prior_idle_ms | " .. ms .. "0 to 500",
			"home_row.quick_tap_ms | " .. ms .. "0 to 500",
		})
		helpers.assert_eq({ settings.enabled, settings.hold_ms, settings.one_shot_hand }, { false, 250, "left" })
		helpers.assert_eq(settings.keys, {})
	end)

	helpers.it("takes a time at its bounds", function()
		local settings, reported = read(board, { hold_ms = 1000, prior_idle_ms = 0 })
		helpers.assert_eq({ settings.hold_ms, settings.prior_idle_ms, reported }, { 1000, 0, {} })
		helpers.assert_eq(read(board, { hold_ms = 100 }).hold_ms, 100)
	end)

	helpers.it("reports a table of the wrong shape and reads the rest", function()
		local _, reported = read(board, { hands = 3, keys = { "a" } })
		helpers.assert_eq(reported, { "home_row.hands | it must be a table of keys", "home_row.keys | it must be a table of keys" })
		local settings, all = read(board, { "a" })
		helpers.assert_eq(all, { "home_row | it must be a table" })
		helpers.assert_eq(settings.preset, "gacs")
		local bad = pcall(Settings.read, {}, board, "plan9", is_table, function() end)
		helpers.assert_eq(bad, false)
		helpers.assert_eq(pcall(Settings.preset_keys, board, "abcd"), false)
	end)

	helpers.it("applies the user's hands, keys and switches over the board", function()
		local settings, reported = read(board, { hands = { KeyA = "right" }, opposite_hand = false, layer_one_shots = true,
			keys = { KeyA = "", KeyS = "ctrl" } })
		helpers.assert_eq({ settings.hands.KeyA, settings.hands.KeyS, settings.hands.KeyJ, reported }, { "right", "left", "right", {} })
		helpers.assert_eq({ settings.opposite_hand, settings.layer_one_shots }, { false, true })
		helpers.assert_eq({ settings.keys, settings.preset }, { { KeyS = "ctrl" }, nil })
		for _, hand in ipairs({ "left", "right", "both" }) do
			local read_back, refusals = read(board, { one_shot_hand = hand })
			helpers.assert_eq({ read_back.one_shot_hand, refusals }, { hand, {} })
		end
		local shaped = read(board, { keys = 3, hands = 3 })
		helpers.assert_eq({ shaped.preset, shaped.hands.KeyA, shaped.keys.KeyA ~= nil }, { "gacs", "left", true })
	end)
end

local function machine_cases(helpers, board)
	helpers.it("names what it is asked for and does not know", function()
		local ok, err = pcall(Settings.preset_keys, board, "abcd")
		helpers.assert_true(not ok and tostring(err):find("no home row preset is named abcd", 1, true) ~= nil, tostring(err))
		ok, err = pcall(Settings.read, {}, board, "plan9", is_table, function() end)
		helpers.assert_true(not ok and tostring(err):find("no home row order for the system plan9", 1, true) ~= nil, tostring(err))
	end)

	helpers.it("counts the keys under a hand and Space as typing, and arms one hand's one-shots", function()
		local machine = Settings.machine(read(board, { enabled = true, layer_one_shots = true, one_shot_hand = "right" }),
			board, function(code) return code end, 500)
		helpers.assert_eq({ machine.flow.KeyT, machine.flow.Space, machine.flow.Tab, machine.flow.CapsLock }, { true, true })
		helpers.assert_eq({ machine.one_shot.KeyJ, machine.one_shot.KeyA }, { true })
	end)

	helpers.it("makes no machine when nothing is on or no key holds", function()
		local function machine(stored)
			return Settings.machine(read(board, stored), board, function(code) return code end, 500)
		end
		helpers.assert_eq(machine({}), nil)
		local none = {}
		for code in pairs(read(board, {}).keys) do none[code] = "" end
		helpers.assert_eq(machine({ enabled = true, keys = none }), nil)
		local layer = machine({ layer_one_shots = true, one_shot_hand = "both" })
		helpers.assert_eq({ layer.tap_hold, layer.one_shot.KeyA, layer.one_shot.KeyJ }, { false, true, true })
		local held = machine({ enabled = true })
		helpers.assert_eq({ held.tap_hold, held.one_shot, held.opposite_hand, held.escape, held.flow.CapsLock },
			{ true, {}, true, "Escape" })
		helpers.assert_true(held.modifiers.ShiftLeft == true)
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	local handle = assert(io.open(helpers.driver_root() .. "/../_shared/" .. Settings.DATA_PATH, "r"))
	local board = require("core.text.engine.toml_codec").decode(handle:read("*a"))
	handle:close()
	local Json, Codec = require("core.text.engine.json"), require("core.text.engine.toml_codec")
	local cases = assert(io.open(helpers.driver_root() .. "/../_shared/tests/corpus/home_row/settings.json", "r"))
	local corpus = assert(Json.decode(cases:read("*a")))
	cases:close()
	require("tests.lua.keyboard.home_row_settings_contract").run(helpers, corpus, board, Codec.decode)
	helpers.describe("home row window and settings: edges (" .. driver .. ") (home-row-edges)", function()
		window_cases(helpers, board)
		test_field_cases(helpers, board)
		settings_cases(helpers, board)
		machine_cases(helpers, board)
	end)
end

return M
