--- _shared/tests/lua/keyboard/keyboards_editor_edges_contract.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Edges Contract
--- DESCRIPTION:
--- What the keyboards editor refuses, what it leaves alone on a keyboard with
--- nothing set, and how it listens for a key.
--- ==============================================================================

local Editor = require("tap_hold.engine.keyboards_editor")

local M = {}

local PAD, SPARE = "046d_c31c", "1a2b_3c4d"

--- The ports of a session over a document held in memory.
--- @param host table Records what the ports are asked.
local function ports_of(host)
	return {
		platform = "test",
		read = function() return host.document end,
		write = function(what, mutate)
			host.writes[#host.writes + 1] = what
			mutate(host.document)
			return true
		end,
		connected = function() return { { id = PAD, name = "Pad" } } end,
		pick = function(target, current, on_picked)
			host.picker = { target = target, current = current, confirm = on_picked }
			return host.opens
		end,
		label = function(action) return "«" .. action .. "»" end,
		holds = function() return { { kind = "modifier", id = "ctrl", label = "Ctrl" } } end,
		layout = function() return "Test layout", {} end,
		push = function(state) host.pushed[#host.pushed + 1] = state end,
	}
end

--- @param document table
--- @param with_hear boolean Whether the host hears keys.
local function session_over(document, with_hear)
	local host = { document = document, writes = {}, pushed = {}, heard = {}, opens = true }
	local ports = ports_of(host)
	if with_hear then
		ports.hear = function(on, heard) host.heard[#host.heard + 1] = { on = on, say = heard } end
	end
	host.session = Editor.new(ports)
	host.first = host.session:handle("ready")
	function host.send(action, message)
		message = message or {}
		message.action, message.session = action, host.first.session
		return (host.session:handle(message))
	end
	return host
end

local function named_only()
	return { keyboards = { [PAD] = { name = "My pad" } } }
end

local function session_cases(helpers)
	helpers.it("names its page, the page's bridge and the function that takes the state", function()
		-- The three names the page's own files are written against.
		helpers.assert_eq({ Editor.APP_ID, Editor.BRIDGE_NAME, Editor.RECEIVE },
			{ "keyboards_editor", "keyboards_editor_bridge", "receiveKeyboards" })
	end)

	helpers.it("needs its platform and every port", function()
		local host = { document = {}, writes = {}, pushed = {} }
		local ports = ports_of(host)
		ports.platform = nil
		local ok, err = pcall(Editor.new, ports)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("The keyboards editor needs its platform and its ports.", 1, true) ~= nil, tostring(err))
		for _, name in ipairs({ "read", "write", "connected", "pick", "label", "holds", "layout", "push" }) do
			ports = ports_of(host)
			ports[name] = nil
			ok, err = pcall(Editor.new, ports)
			helpers.assert_true(not ok and tostring(err):find("needs its " .. name .. " port", 1, true) ~= nil, name)
		end
	end)

	helpers.it("gives each window its own token, and hears nothing before it is ready", function()
		local host = { document = named_only(), writes = {}, pushed = {} }
		local first, second = Editor.new(ports_of(host)), Editor.new(ports_of(host))
		helpers.assert_true(first.token:match("^keyboards%-%d+$") ~= nil, first.token)
		helpers.assert_true(first.token ~= second.token)
		local reply = first:handle({ action = "remove", keyboard = PAD, session = first.token })
		helpers.assert_nil(reply)
		helpers.assert_eq(host.writes, {})
	end)

	helpers.it("opens in the driver's window", function()
		local host = { document = {}, writes = {}, pushed = {} }
		local opened
		local window = { open = function(_, make) opened = make(); return true end }
		helpers.assert_eq(Editor.open(window, function() return ports_of(host) end), true)
		helpers.assert_true(opened.session ~= nil)
	end)
end

local function listing_cases(helpers)
	helpers.it("names a keyboard by its own name, else the device's, else nothing", function()
		local host = session_over({ keyboards = { [PAD] = { keys = { KeyA = { hold_modifier = "", tap_action = 3 } } },
			[SPARE] = { keys = {} } } })
		local rows = host.first.keyboards
		helpers.assert_eq({ rows[1].name, rows[1].connected, rows[2].name, rows[2].connected }, { "Pad", true, "", false })
		helpers.assert_eq({ rows[1].keys[1].hold, rows[1].keys[1].tap, rows[1].keys[1].label }, { nil, "", "" })
	end)

	helpers.it("offers the action a key or a chord runs now, and nothing for none", function()
		local host = session_over({ keyboards = { [PAD] = { keys = { KeyA = { tap_action = "copy" } } } } })
		for _, case in ipairs({ { "KeyA", "copy" }, { "KeyB", "" }, { "ctrl_KeyA", "" } }) do
			host.send("assign", { keyboard = PAD, key = case[1] })
			helpers.assert_eq(host.picker.current, case[2], case[1])
		end
	end)
end

local function bare_cases(helpers)
	helpers.it("writes on a keyboard that sets nothing yet", function()
		for _, case in ipairs({
			{ "assign", "KeyA", { keys = { KeyA = { tap_action = "cut" } } } },
			{ "assign", "ctrl_KeyA", { chords = { ctrl_KeyA = "cut" } } },
			{ "native", "KeyA", { keys = { KeyA = { enabled = false } } } },
		}) do
			local host = session_over(named_only())
			host.send(case[1], { keyboard = PAD, key = case[2] })
			if case[1] == "assign" then host.picker.confirm("cut") end
			case[3].name = "My pad"
			helpers.assert_eq(host.document.keyboards[PAD], case[3], case[1])
			helpers.assert_eq(host.writes, { "keyboards." .. PAD })
		end
	end)

	helpers.it("clears a key that was never set without a fault, and keeps the others", function()
		local host = session_over(named_only())
		host.send("clear", { keyboard = PAD, key = "ctrl_KeyA" })
		host.send("clear", { keyboard = PAD, key = "KeyA" })
		helpers.assert_eq(host.document, named_only())
		host = session_over({ keyboards = { [PAD] = { keys = { KeyA = { tap_action = "a" }, KeyB = { tap_action = "b" } } } } })
		host.send("clear", { keyboard = PAD, key = "KeyA" })
		helpers.assert_eq(host.document.keyboards[PAD].keys, { KeyB = { tap_action = "b" } })
	end)

	helpers.it("sets one hold in place of every other, on a key it switches on", function()
		local host = session_over({ keyboards = { [PAD] = { keys = { KeyA = { enabled = false, hold_action = "x",
			hold_layer = "nav" } } } } })
		host.send("hold", { keyboard = PAD, key = "KeyA", kind = "modifier", id = "ctrl" })
		helpers.assert_eq(host.document.keyboards[PAD].keys.KeyA, { hold_modifier = "ctrl" })
	end)
end

local function refusal_cases(helpers)
	helpers.it("writes nothing for what it cannot name", function()
		local host = session_over(named_only())
		helpers.assert_nil(host.send("remove", { keyboard = SPARE }))
		helpers.assert_nil(host.send("rename", { keyboard = SPARE, name = "x" }))
		for _, action in ipairs({ "assign", "hold", "native", "clear" }) do
			helpers.assert_nil(host.send(action, { keyboard = SPARE, key = "KeyA", kind = "none" }), action)
			helpers.assert_nil(host.send(action, { keyboard = PAD, key = "caps_lock", kind = "none" }), action)
		end
		helpers.assert_nil(host.send("hold", { keyboard = PAD, key = "ctrl_KeyA", kind = "none" }))
		helpers.assert_nil(host.send("native", { keyboard = PAD, key = "ctrl_KeyA" }))
		helpers.assert_eq(host.writes, {})
	end)

	helpers.it("takes a name of 100 bytes and no more", function()
		local host = session_over(named_only())
		host.send("rename", { keyboard = PAD, name = string.rep("n", 100) })
		helpers.assert_eq(#host.document.keyboards[PAD].name, 100)
		helpers.assert_nil(host.send("rename", { keyboard = PAD, name = string.rep("n", 101) }))
		helpers.assert_eq(#host.writes, 1)
	end)

	helpers.it("sets nothing from an empty pick, and says when the picker did not open", function()
		local host = session_over(named_only())
		host.send("assign", { keyboard = PAD, key = "KeyA" })
		for _, picked in ipairs({ "", 3, false }) do helpers.assert_eq(host.picker.confirm(picked), false) end
		helpers.assert_eq(host.writes, {})
		host.opens = false
		local state = host.send("assign", { keyboard = PAD, key = "KeyA" })
		helpers.assert_eq(state.notice, "picker_refused")
	end)
end

local function listen_cases(helpers)
	helpers.it("answers nothing to a listen on a host that hears no key", function()
		local host = session_over(named_only(), false)
		helpers.assert_nil(host.send("listen", { on = true }))
		host.session:close()
	end)

	helpers.it("tells the page the key it heard, and stops listening at its end", function()
		local host = session_over(named_only(), true)
		helpers.assert_nil(host.send("listen", { on = true }))
		helpers.assert_eq(host.heard[1].on, true)
		local say = host.heard[1].say
		say("not a key")
		helpers.assert_eq(#host.pushed, 0)
		say("usage_000c_0192")
		say("ctrl_KeyA")
		helpers.assert_eq({ host.pushed[1].heard, host.pushed[2].heard }, { "usage_000c_0192", "ctrl_KeyA" })
		host.send("listen", { on = "yes" })
		helpers.assert_eq(host.heard[2].on, false)
		host.session:close()
		helpers.assert_eq(host.heard[3].on, false)
		say("KeyA")
		helpers.assert_eq(#host.pushed, 2)
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	helpers.describe("keyboards editor: edges (" .. driver .. ") (keyboards-editor-edges)", function()
		session_cases(helpers)
		listing_cases(helpers)
		bare_cases(helpers)
		refusal_cases(helpers)
		listen_cases(helpers)
	end)
end

return M
