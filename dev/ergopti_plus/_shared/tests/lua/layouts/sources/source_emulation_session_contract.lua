--- _shared/tests/lua/layouts/sources/source_emulation_session_contract.lua

--- ==============================================================================
--- MODULE: Layout Source Emulation Session Contract
--- DESCRIPTION:
--- What a press, a release and the passing of time do on a compiled layout
--- source, at the edges the shared typing vectors do not reach: the exact
--- millisecond a tap becomes a hold, a key released while another waits, a dead
--- key ended by a key that types nothing, Caps Lock beside a shortcut, and the
--- state a session keeps or drops.
--- ==============================================================================

local M = {}

--- A session over a table with the given records and a native base layer.
local function session_of(Engine, fields)
	local source = { format = Engine.FORMAT, version = Engine.VERSION,
		layers = { { id = "base", native = true, selectors = { { required = {}, optional = { "shift", "caps_lock" } } }, keys = {} } } }
	for field, value in pairs(fields) do
		if field == "layers" then
			for _, layer in ipairs(value) do source.layers[#source.layers + 1] = layer end
		elseif field == "base" then
			for name, part in pairs(value) do source.layers[1][name] = part end
		else
			source[field] = value
		end
	end
	return Engine.new_session(Engine.compile(source))
end

local function text(value) return { type = "text", text = value } end
local function key(code, ...) return { type = "key", key = code, modifiers = { ... } } end
local function modifier(id, down) return { type = "modifier", id = id, down = down } end

--- Custom modifiers and the state a session tells of.
local function modifier_cases(helpers, Engine)
	local MODIFIERS = { { id = "mod3", mode = "held", keys = { "CapsLock", "Backslash" } },
		{ id = "lock4", mode = "locked", keys = { "F1" } }, { id = "mod5", mode = "held", keys = { "AltRight" } } }

	helpers.it("holds a modifier while its key is down, whichever key holds it", function()
		local session = session_of(Engine, { modifiers = MODIFIERS })
		helpers.assert_eq(Engine.active(session, "mod3"), false)
		helpers.assert_eq({ Engine.press(session, "CapsLock", {}, 0) }, { true, {} })
		helpers.assert_eq(Engine.active(session, "mod3"), true)
		Engine.press(session, "Backslash", {}, 1)
		helpers.assert_eq(Engine.active(session, "mod3"), true, "a second key of it does not undo it")
		Engine.release(session, "Backslash", 2)
		Engine.release(session, "CapsLock", 3)
		helpers.assert_eq(Engine.active(session, "mod3"), false)
	end)

	helpers.it("toggles a locked modifier at each press, its auto-repeat aside", function()
		local session = session_of(Engine, { modifiers = MODIFIERS })
		for _, expected in ipairs({ true, false, true }) do
			Engine.press(session, "F1", {}, 0)
			helpers.assert_eq({ Engine.press(session, "F1", {}, 1) }, { true, {} }, "the repeat is swallowed")
			helpers.assert_eq({ Engine.release(session, "F1", 2) }, { true, {} })
			helpers.assert_eq(Engine.active(session, "lock4"), expected)
		end
	end)

	helpers.it("reads AltGr as a level unless a custom modifier holds that key", function()
		local layers = { { id = "altgr", selectors = { { required = { "alt_right" }, optional = {} } }, keys = { KeyA = { text = "æ" } } },
			{ id = "fifth", selectors = { { required = { "mod5" }, optional = {} } }, keys = { KeyA = { text = "α" } } } }
		local session = session_of(Engine, { modifiers = MODIFIERS, layers = layers })
		helpers.assert_eq({ Engine.press(session, "KeyA", { alt_right = true }, 0) }, { true, { text("æ") } })
		Engine.press(session, "AltRight", { alt_right = true }, 1)
		helpers.assert_eq({ Engine.press(session, "KeyA", { alt_right = true }, 2) }, { true, { text("α") } })
		helpers.assert_eq({ Engine.press(session, "KeyA", { alt = true }, 3) }, { false, {} }, "no layer takes both")
	end)

	helpers.it("leaves a key to the OS when the driver reports no modifier at all", function()
		local session = session_of(Engine, {})
		helpers.assert_eq({ Engine.press(session, "KeyA", nil, 0) }, { false, {} })
		helpers.assert_eq({ Engine.release(session, "KeyA", 1) }, { false, {} })
		helpers.assert_eq({ Engine.press(session, "KeyA", { control = false }, 2) }, { false, {} })
	end)
end

--- Dead keys.
local function dead_key_cases(helpers, Engine)
	--- A session on an emulated layer with an acute accent and a silent dead key.
	local function session_with(fields)
		fields.dead_keys = {
			acute = { terminator = "´", inputs = { e = { text = "é" }, [""] = { text = "NONE" } }, dead_inputs = {} },
			silent = { terminator = "", inputs = { e = { text = "ê" } }, dead_inputs = {} },
		}
		fields.base = { keys = { KeyD = { dead_key = "acute" }, KeyS = { dead_key = "silent" }, KeyE = { text = "e" },
			KeyF = { text = "E", compose = "e" }, KeyN = { text = "" }, KeyT = { key = "Tab" }, KeyO = { disabled = true } },
			compose_keys = { KeyR = { text = "R", compose = "e" }, KeyX = { text = "x" } } }
		return session_of(Engine, fields)
	end
	--- What a key types after the acute accent.
	local function after_acute(session, code, held)
		helpers.assert_eq({ Engine.press(session, "KeyD", {}, 0) }, { true, {} })
		Engine.release(session, "KeyD", 1)
		return { Engine.press(session, code, held or {}, 2) }
	end

	helpers.it("composes with the key's identity, else types its end before the key", function()
		for code, expected in pairs({
			KeyE = { true, { text("é") } }, KeyF = { true, { text("é") } }, KeyR = { true, { text("é") } },
			KeyN = { true, { text("´"), text("") } }, KeyT = { true, { text("´"), key("Tab") } }, KeyO = { true, { text("´") } },
			KeyX = { false, { text("´") } }, KeyZ = { false, { text("´") } },
		}) do
			local session = session_with({})
			helpers.assert_eq(after_acute(session, code), expected, code)
			helpers.assert_eq({ Engine.press(session, "KeyE", {}, 3) }, { true, { text("e") } }, "nothing is pending after " .. code)
		end
	end)

	helpers.it("types no end for a dead key that has none", function()
		local session = session_with({})
		Engine.press(session, "KeyS", {}, 0)
		helpers.assert_eq({ Engine.press(session, "KeyT", {}, 1) }, { true, { key("Tab") } })
	end)

	helpers.it("ends before a shortcut, a remapped key and a key no layer takes", function()
		local fields = { shortcuts = { { key = "KeyJ", modifiers = { "control" }, send_key = "Home", send_modifiers = { "shift" } } },
			remaps = { { key = "Insert", to = "Delete" }, { key = "Pause", to = "" } } }
		helpers.assert_eq(after_acute(session_with(fields), "KeyJ", { control = true }), { true, { text("´"), key("Home", "shift") } })
		helpers.assert_eq(after_acute(session_with(fields), "Insert", { shift = true, caps_lock = true }),
			{ true, { text("´"), key("Delete", "shift") } })
		helpers.assert_eq(after_acute(session_with(fields), "Pause"), { true, { text("´") } })
		helpers.assert_eq(after_acute(session_with(fields), "KeyA", { meta = true }), { false, { text("´") } })
	end)
end

--- Caps Lock beside a shortcut's modifiers.
local function shortcut_cases(helpers, Engine)
	helpers.it("ignores Caps Lock unless the shortcut names it, wherever it names it", function()
		local session = session_of(Engine, { shortcuts = {
			{ key = "KeyJ", modifiers = { "control" }, send_key = "Home", send_modifiers = {} },
			{ key = "KeyK", modifiers = { "caps_lock", "control" }, send_key = "End", send_modifiers = {} },
			{ key = "KeyL", modifiers = { "control", "caps_lock" }, send_key = "Tab", send_modifiers = {} },
		} })
		local plain, caps = { control = true }, { control = true, caps_lock = true }
		for _, case in ipairs({ { "KeyJ", plain, "Home" }, { "KeyJ", caps, "Home" }, { "KeyK", caps, "End" }, { "KeyL", caps, "Tab" } }) do
			helpers.assert_eq({ Engine.press(session, case[1], case[2], 0) }, { true, { key(case[3]) } }, case[1])
		end
		for _, code in ipairs({ "KeyK", "KeyL" }) do
			helpers.assert_eq({ Engine.press(session, code, plain, 0) }, { false, {} }, code .. " without Caps Lock")
		end
	end)
end

-- Space types a space or holds Shift; Tab types a tab or holds the custom
-- modifier; D is a dead key, whose release is the engine's too.
local TAP_HOLDS = { tap_holds = {
	{ key = "Space", tap = { text = " " }, hold_modifier = "shift", threshold_ms = 200 },
	{ key = "Tab", tap = { key = "Tab" }, hold_modifier = "mod3", threshold_ms = 200 },
}, modifiers = { { id = "mod3", mode = "held", keys = { "CapsLock" } } },
	dead_keys = { acute = { terminator = "´", inputs = {}, dead_inputs = {} } },
	base = { keys = { KeyD = { dead_key = "acute" }, KeyA = { text = "a" } } } }

--- The moment a tap becomes a hold.
local function threshold_cases(helpers, Engine)
	--- A session whose space bar went down at 1000 ms.
	local function pressed_space()
		local session = session_of(Engine, TAP_HOLDS)
		helpers.assert_eq({ Engine.press(session, "Space", {}, 1000) }, { true, {} })
		return session
	end

	helpers.it("taps up to the last millisecond before the threshold and holds from it on", function()
		local session = pressed_space()
		helpers.assert_eq({ Engine.press(session, "KeyA", {}, 1199) }, { true, { text(" "), text("a") } })
		helpers.assert_eq({ Engine.release(session, "Space", 1300) }, { true, {} }, "the tap is typed once")
		session = pressed_space()
		helpers.assert_eq({ Engine.press(session, "KeyA", {}, 1200) }, { true, { modifier("shift", true), text("a") } })
		helpers.assert_eq({ Engine.release(session, "Space", 1300) }, { true, { modifier("shift", false) } })
		helpers.assert_eq({ Engine.release(pressed_space(), "Space", 1199) }, { true, { text(" ") } })
		helpers.assert_eq({ Engine.release(pressed_space(), "Space", 1200) }, { true, {} }, "a long press alone types nothing")
	end)

	helpers.it("starts a hold by itself once its threshold has passed", function()
		local session = pressed_space()
		helpers.assert_eq(Engine.tick(session, 1199), {})
		helpers.assert_eq(Engine.tick(session, 1200), { modifier("shift", true) })
		helpers.assert_eq(Engine.tick(session, 1500), {}, "once")
		helpers.assert_eq(Engine.tick(session_of(Engine, TAP_HOLDS), 5000), {}, "nothing waits")
	end)

	helpers.it("settles a waiting key before a second tap-hold, not before a custom modifier", function()
		local session = pressed_space()
		helpers.assert_eq({ Engine.press(session, "Tab", {}, 1100) }, { true, { text(" ") } })
		session = pressed_space()
		helpers.assert_eq({ Engine.press(session, "CapsLock", {}, 1100) }, { true, {} })
		helpers.assert_eq({ Engine.release(session, "Space", 1150) }, { true, { text(" ") } })
	end)
end

--- What a hold does to the keys around it.
local function hold_cases(helpers, Engine)
	helpers.it("answers a release to the key it belongs to", function()
		local session = session_of(Engine, TAP_HOLDS)
		Engine.press(session, "KeyD", {}, 900)
		Engine.press(session, "Space", {}, 1000)
		helpers.assert_eq({ Engine.release(session, "KeyD", 1100) }, { true, {} }, "the space still waits")
		helpers.assert_eq(Engine.tick(session, 1200), { modifier("shift", true) })
		Engine.press(session, "KeyD", {}, 1220)
		helpers.assert_eq({ Engine.release(session, "KeyD", 1230) }, { true, {} }, "the hold goes on")
		helpers.assert_eq({ Engine.release(session, "Space", 1250) }, { true, { modifier("shift", false) } })
		helpers.assert_eq({ Engine.release(session, "Space", 1260) }, { false, {} }, "it was released already")
	end)

	helpers.it("holds a custom modifier without telling the OS", function()
		local session = session_of(Engine, TAP_HOLDS)
		Engine.press(session, "Tab", {}, 0)
		helpers.assert_eq(Engine.active(session, "mod3"), false)
		helpers.assert_eq(Engine.tick(session, 200), {})
		helpers.assert_eq(Engine.active(session, "mod3"), true)
		helpers.assert_eq({ Engine.release(session, "Tab", 300) }, { true, {} })
		helpers.assert_eq(Engine.active(session, "mod3"), false)
	end)

	helpers.it("sends a held native layer's key with that layer's modifiers, each once", function()
		local session = session_of(Engine, {
			layers = { { id = "native_altgr", native = true, keys = {},
				selectors = { { required = { "alt_right", "mod3", "shift_left", "mod3" }, optional = {} }, { required = { "meta" }, optional = {} } } } },
			modifiers = TAP_HOLDS.modifiers,
			tap_holds = { { key = "Space", tap = { text = " " }, hold_layer = "native_altgr", threshold_ms = 200 } },
		})
		Engine.press(session, "Space", {}, 0)
		helpers.assert_eq({ Engine.press(session, "KeyA", { alt_right = true, control = true, caps_lock = true }, 200) },
			{ true, { key("KeyA", "control", "alt_right", "mod3", "shift_left") } })
		helpers.assert_eq({ Engine.release(session, "Space", 300) }, { true, {} })
		helpers.assert_eq({ Engine.press(session, "KeyA", {}, 400) }, { false, {} }, "the base layer is back")
	end)

	helpers.it("drops everything at a reset, releasing the modifier it pressed", function()
		local session = session_of(Engine, TAP_HOLDS)
		Engine.press(session, "KeyD", {}, 0)
		Engine.press(session, "CapsLock", {}, 0)
		Engine.press(session, "Space", {}, 0)
		Engine.tick(session, 200)
		Engine.press(session, "Tab", {}, 210)
		helpers.assert_eq(Engine.reset(session), { modifier("shift", false) })
		helpers.assert_eq(Engine.active(session, "mod3"), false)
		helpers.assert_eq(Engine.tick(session, 5000), {}, "no hold starts later")
		for _, code in ipairs({ "KeyD", "CapsLock", "Space", "Tab" }) do
			helpers.assert_eq({ Engine.release(session, code, 5000) }, { false, {} }, code)
		end
		helpers.assert_eq({ Engine.press(session, "KeyA", {}, 5001) }, { true, { text("a") } }, "no dead key is pending")
		helpers.assert_eq(Engine.reset(session), {})
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Engine = require("layouts.engine.composer.source_emulation")
	helpers.describe("layout source emulation session (shared contract)", function()
		modifier_cases(helpers, Engine)
		dead_key_cases(helpers, Engine)
		shortcut_cases(helpers, Engine)
		threshold_cases(helpers, Engine)
		hold_cases(helpers, Engine)
	end)
end

return M
