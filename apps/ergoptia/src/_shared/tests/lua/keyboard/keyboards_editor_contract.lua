--- _shared/tests/lua/keyboard/keyboards_editor_contract.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Contract
--- DESCRIPTION:
--- What every message of the keyboards editor writes in tap_hold.toml, and what
--- it refuses, run by both drivers that have the editor.
--- ==============================================================================

local M = {}

local PAD, SPARE = "046d_c31c", "1a2b_3c4d"

--- A session over a document held in memory.
local function session_over(document)
	local host = { document = document, writes = 0, pushed = {}, refuse = false }
	host.session = require("tap_hold.engine.keyboards_editor").new({
		platform = "test",
		read = function() return host.document end,
		write = function(_, mutate)
			if host.refuse then return false end
			host.writes = host.writes + 1
			mutate(host.document)
			return true
		end,
		connected = function() return { { id = PAD, name = "Pad" }, { id = SPARE, name = "Spare" } } end,
		pick = function(target, current, on_picked)
			host.picker = { target = target, current = current, confirm = on_picked }
			return true
		end,
		label = function(action) return "«" .. action .. "»" end,
		holds = function() return { { kind = "modifier", id = "ctrl", label = "Ctrl" }, { kind = "layer", id = "nav", label = "Nav" } } end,
		layout = function() return "Test layout", { base = { KeyA = "a" } } end,
		push = function(state) host.pushed[#host.pushed + 1] = state end,
	})
	host.first = host.session:handle("ready")
	function host.send(action, message)
		message = message or {}
		message.action, message.session = action, host.first.session
		return (host.session:handle(message))
	end
	return host
end

--- A document whose pad has one of each kind of entry.
local function filled()
	return { tap_hold = { keys = { caps_lock = { tap_action = "copy" } } }, keyboards = { [PAD] = { name = "My pad",
		keys = { KeyA = { tap_action = "copy", hold_modifier = "ctrl" }, KeyB = { enabled = false } },
		chords = { ctrl_KeyA = "paste" } } } }
end

local function register_changes(helpers, driver)
	helpers.describe("keyboards editor, changes on " .. driver .. " (keyboards-editor)", function()
		helpers.it("sets a tap, then a hold, and keeps the rest of the file", function()
			local host = session_over(filled())
			helpers.assert_nil(host.send("assign", { keyboard = PAD, key = "KeyC" }))
			helpers.assert_eq(host.picker.target, { id = PAD, name = "KeyC", chord = false })
			helpers.assert_eq(host.picker.confirm("cut"), true)
			helpers.assert_eq(host.pushed[1].notice, "saved")
			host.send("hold", { keyboard = PAD, key = "KeyC", kind = "layer", id = "nav" })
			helpers.assert_eq(host.document.keyboards[PAD].keys.KeyC, { tap_action = "cut", hold_layer = "nav" })
			host.send("hold", { keyboard = PAD, key = "KeyC", kind = "modifier", id = "ctrl" })
			helpers.assert_eq(host.document.keyboards[PAD].keys.KeyC, { tap_action = "cut", hold_modifier = "ctrl" }, "one hold at a time")
			helpers.assert_eq(host.document.tap_hold, filled().tap_hold)
		end)

		helpers.it("sets a chord, and offers its action again", function()
			local host = session_over(filled())
			host.send("assign", { keyboard = PAD, key = "ctrl_shift_KeyA" })
			host.picker.confirm("cut")
			helpers.assert_eq(host.document.keyboards[PAD].chords, { ctrl_KeyA = "paste", ctrl_shift_KeyA = "cut" })
			host.send("assign", { keyboard = PAD, key = "ctrl_KeyA" })
			helpers.assert_eq(host.picker.current, "paste")
		end)

		helpers.it("gives a key back, or makes it itself, and leaves no empty table", function()
			local host = session_over(filled())
			host.send("native", { keyboard = PAD, key = "KeyA" })
			helpers.assert_eq(host.document.keyboards[PAD].keys.KeyA, { enabled = false })
			host.send("clear", { keyboard = PAD, key = "KeyA" })
			host.send("clear", { keyboard = PAD, key = "KeyB" })
			host.send("clear", { keyboard = PAD, key = "ctrl_KeyA" })
			helpers.assert_eq(host.document.keyboards[PAD], { name = "My pad" })
		end)

		helpers.it("a key whose only setting was its hold leaves with it", function()
			local host = session_over({ keyboards = { [PAD] = { keys = { KeyA = { hold_layer = "nav" } } } } })
			host.send("hold", { keyboard = PAD, key = "KeyA", kind = "none" })
			helpers.assert_eq(host.document, {}, "no empty table stays")
		end)

		helpers.it("adds a connected keyboard, renames it and forgets it", function()
			local host = session_over({})
			host.send("add", { keyboard = SPARE })
			helpers.assert_eq(host.document.keyboards, { [SPARE] = { name = "Spare" } })
			host.send("rename", { keyboard = SPARE, name = "Left pad" })
			helpers.assert_eq(host.document.keyboards[SPARE].name, "Left pad")
			local state = host.send("remove", { keyboard = SPARE })
			helpers.assert_eq(state.keyboards, {})
			helpers.assert_eq(host.document, {})
		end)
	end)
end

local function register_answers(helpers, driver)
	helpers.describe("keyboards editor, answers on " .. driver .. " (keyboards-editor)", function()
		helpers.it("sends every list as a list, an empty one too (keyboards-editor-empty-lists)", function()
			local encode = require("core.text.engine.json").encode
			local none = encode(session_over({}).first)
			helpers.assert_true(none:find('"keyboards":[]', 1, true) ~= nil, none)
			local both = encode(session_over({ keyboards = { [PAD] = {}, [SPARE] = {} } }).first)
			for _, list in ipairs({ "connected", "keys", "chords" }) do
				helpers.assert_true(both:find('"' .. list .. '":[]', 1, true) ~= nil, both)
			end
		end)

		helpers.it("lists what the file says and the keyboards it does not have yet", function()
			local state = session_over(filled()).first
			helpers.assert_eq({ state.layout, state.levels }, { "Test layout", { base = { KeyA = "a" } } })
			helpers.assert_eq(state.connected, { { id = SPARE, name = "Spare" } })
			helpers.assert_eq(state.keyboards, { { id = PAD, name = "My pad", connected = true,
				keys = { { code = "KeyA", native = false, tap = "copy", label = "«copy»", hold = { kind = "modifier", id = "ctrl" } },
					{ code = "KeyB", native = true, tap = "", label = "" } },
				chords = { { name = "ctrl_KeyA", action = "paste", label = "«paste»" } } } })
		end)

		helpers.it("refuses what the drivers would refuse, and writes nothing", function()
			local host = session_over(filled())
			for _, message in ipairs({
				{ "assign", { keyboard = PAD, key = "shift_ctrl_KeyA" } }, { "assign", { keyboard = PAD, key = "caps_lock" } },
				{ "assign", { keyboard = SPARE, key = "KeyA" } }, { "assign", { keyboard = "pad", key = "KeyA" } },
				{ "hold", { keyboard = PAD, key = "KeyA", kind = "modifier", id = "hyper" } },
				{ "hold", { keyboard = PAD, key = "ctrl_KeyA", kind = "modifier", id = "ctrl" } },
				{ "add", { keyboard = "0000_0000" } }, { "add", { keyboard = PAD } },
				{ "rename", { keyboard = PAD, name = "" } }, { "rename", { keyboard = PAD, name = "a\nb" } }, { "explode", {} },
			}) do
				helpers.assert_nil(host.send(message[1], message[2]), message[1])
			end
			helpers.assert_eq(host.writes, 0)
			helpers.assert_nil(host.picker)
		end)

		helpers.it("says when a write is refused, and shows what the file still holds", function()
			local host = session_over(filled())
			host.refuse = true
			local state = host.send("clear", { keyboard = PAD, key = "KeyA" })
			helpers.assert_eq(state.notice, "write_refused")
			helpers.assert_eq(#state.keyboards[1].keys, 2)
		end)

		helpers.it("hears no page but its own, and nothing once closed", function()
			local host = session_over(filled())
			helpers.assert_nil((host.session:handle({ action = "remove", session = "keyboards-0", keyboard = PAD })))
			host.send("assign", { keyboard = PAD, key = "KeyC" })
			local _, close = host.session:handle({ action = "cancel", session = host.first.session })
			helpers.assert_eq(close, true)
			helpers.assert_eq(host.picker.confirm("cut"), false, "a pick after the window closed sets nothing")
			helpers.assert_eq(host.writes, 0)
		end)
	end)
end

--- Registers the contract.
--- @param helpers table The driver's test helpers.
--- @param driver string
function M.register(helpers, driver)
	register_changes(helpers, driver)
	register_answers(helpers, driver)
end

return M
