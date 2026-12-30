--- tests/unit/platform/input/adapters/test_key_state.lua

--- ==============================================================================
--- MODULE: Key State Port
--- DESCRIPTION:
--- Reads the held modifiers through the masks Hammerspoon really exposes, and
--- checks what the port promises when macOS gives no answer: a key it cannot read
--- is up, a side it cannot tell is unknown, and only an error is reported as one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")

-- The device bits of NSEvent, as hs.eventtap.event.rawFlagMasks names them.
local MASKS = {
	deviceLeftControl = 0x1, deviceLeftShift = 0x2, deviceRightShift = 0x4, deviceLeftCommand = 0x8,
	deviceRightCommand = 0x10, deviceLeftAlternate = 0x20, deviceRightAlternate = 0x40, deviceRightControl = 0x2000,
}

--- Copies the masks without the named ones, as an older Hammerspoon would expose.
local function masks_without(...)
	local copy = {}
	for name, mask in pairs(MASKS) do copy[name] = mask end
	for _, name in ipairs({ ... }) do copy[name] = nil end
	return copy
end

--- An hs table answering these flags; the raw bits come only when asked for.
--- @param raw integer|nil Device bits.
--- @param flags table|nil Side-agnostic flags.
--- @param masks table|nil Raw flag masks; nil when Hammerspoon exposes none.
local function keyboard(raw, flags, masks)
	return { eventtap = {
		checkKeyboardModifiers = function(with_raw)
			local answer = {}
			for name, held in pairs(flags or {}) do answer[name] = held end
			if with_raw == true then answer._raw = raw end
			return answer
		end,
		event = { rawFlagMasks = masks },
	} }
end

--- Runs a case over one hs table.
local function with_state(hs_table, callback)
	World.with_adapter("platform.input.key_state", { hs = hs_table }, callback)
end

-- Every way macOS can leave the modifier state unanswered without an error.
local UNANSWERED = {
	{ "no eventtap module", {} },
	{ "no modifier query", { eventtap = {} } },
	{ "a query without answer", { eventtap = { checkKeyboardModifiers = function() return nil end } } },
}

local RAISING = { eventtap = { checkKeyboardModifiers = function() error("event server gone") end } }

helpers.describe("key state: is a modifier down", function()
	for name, canonical in pairs({
		shift = "shift", LShift = "shift", RShift = "shift", ctrl = "ctrl", LCtrl = "ctrl", RCtrl = "ctrl",
		alt = "alt", LAlt = "alt", RAlt = "alt", cmd = "cmd", LCmd = "cmd", RCmd = "cmd", fn = "fn",
	}) do
		helpers.it("reads " .. name .. " from the " .. canonical .. " flag alone", function()
			with_state(keyboard(0, { [canonical] = true }), function(KeyState)
				helpers.assert_eq(KeyState.isDown(name), true)
				helpers.assert_eq(KeyState.isUp(name), false)
			end)
			local others = { shift = true, ctrl = true, alt = true, cmd = true, fn = true }
			others[canonical] = nil
			with_state(keyboard(0, others), function(KeyState)
				helpers.assert_eq(KeyState.isDown(name), false)
				helpers.assert_eq(KeyState.isUp(name), true)
			end)
		end)
	end

	for _, case in ipairs(UNANSWERED) do
		helpers.it("answers up, without an error, for " .. case[1], function()
			with_state(case[2], function(KeyState, logger)
				helpers.assert_eq(KeyState.isDown("shift"), false)
				helpers.assert_eq(KeyState.isUp("shift"), true)
				helpers.assert_eq(logger.count("error"), 0)
			end)
		end)
	end

	helpers.it("answers up and reports a query that raises", function()
		with_state(RAISING, function(KeyState, logger)
			helpers.assert_eq(KeyState.isDown("shift"), false)
			helpers.assert_eq(logger.count("error", "event server gone"), 1)
		end)
	end)
end)

helpers.describe("key state: the side of Shift", function()
	for _, case in ipairs({
		{ MASKS.deviceLeftShift, MASKS, "left", "the left Shift" },
		{ MASKS.deviceRightShift, MASKS, "right", "the right Shift" },
		{ MASKS.deviceLeftShift | MASKS.deviceRightShift, MASKS, nil, "both Shifts" },
		{ MASKS.deviceLeftControl, MASKS, nil, "another modifier" },
		{ MASKS.deviceLeftControl, masks_without("deviceLeftShift"), nil, "another modifier, left mask unknown" },
		{ MASKS.deviceLeftControl, masks_without("deviceRightShift"), nil, "another modifier, right mask unknown" },
		{ MASKS.deviceRightShift, masks_without("deviceLeftShift"), "right", "the right Shift, left mask unknown" },
		{ MASKS.deviceLeftShift, masks_without("deviceRightShift"), "left", "the left Shift, right mask unknown" },
		{ MASKS.deviceLeftShift, nil, nil, "a held Shift without masks" },
		{ nil, MASKS, nil, "a held Shift without device bits" },
	}) do
		helpers.it("answers " .. tostring(case[3]) .. " for " .. case[4], function()
			with_state(keyboard(case[1], { shift = true }, case[2]), function(KeyState, logger)
				helpers.assert_eq(KeyState.get_shift_side(), case[3])
				helpers.assert_eq(logger.count("error"), 0, "an unknown side is no error")
			end)
		end)
	end

	helpers.it("answers nothing when the event API is missing", function()
		local world = keyboard(MASKS.deviceLeftShift, { shift = true }, MASKS)
		world.eventtap.event = nil
		with_state(world, function(KeyState, logger)
			helpers.assert_nil(KeyState.get_shift_side())
			helpers.assert_eq(logger.count("error"), 0)
		end)
	end)

	for _, case in ipairs(UNANSWERED) do
		helpers.it("answers nothing, without an error, for " .. case[1], function()
			with_state(case[2], function(KeyState, logger)
				helpers.assert_nil(KeyState.get_shift_side())
				helpers.assert_eq(logger.count("error"), 0)
			end)
		end)
	end

	helpers.it("answers nothing and reports a query that raises", function()
		with_state(RAISING, function(KeyState, logger)
			helpers.assert_nil(KeyState.get_shift_side())
			helpers.assert_eq(logger.count("error", "event server gone"), 1)
		end)
	end)
end)

helpers.describe("key state: a right-hand AltGr modifier", function()
	for _, case in ipairs({
		{ MASKS.deviceRightCommand, {}, MASKS, true, "the right command" },
		{ MASKS.deviceRightAlternate, {}, MASKS, true, "the right option" },
		{ MASKS.deviceLeftCommand, { cmd = true }, MASKS, false, "the left command" },
		{ MASKS.deviceLeftAlternate, { alt = true }, MASKS, false, "the left option" },
		{ MASKS.deviceLeftControl, {}, masks_without("deviceRightCommand"), false, "Control, command mask unknown" },
		{ MASKS.deviceLeftControl, {}, masks_without("deviceRightAlternate"), false, "Control, option mask unknown" },
		{ nil, { cmd = true }, MASKS, true, "a command without device bits" },
		{ MASKS.deviceRightCommand, { cmd = true }, nil, true, "a command without masks" },
		{ nil, { alt = true }, MASKS, false, "an option without device bits" },
	}) do
		helpers.it("answers " .. tostring(case[4]) .. " for " .. case[5], function()
			with_state(keyboard(case[1], case[2], case[3]), function(KeyState, logger)
				helpers.assert_eq(KeyState.is_right_altgr_held(), case[4])
				helpers.assert_eq(logger.count("error"), 0)
			end)
		end)
	end

	helpers.it("falls back to the command flag when the event API is missing", function()
		local world = keyboard(0, { cmd = true })
		world.eventtap.event = nil
		with_state(world, function(KeyState)
			helpers.assert_eq(KeyState.is_right_altgr_held(), true)
		end)
	end)

	for _, case in ipairs(UNANSWERED) do
		helpers.it("answers false, without an error, for " .. case[1], function()
			with_state(case[2], function(KeyState, logger)
				helpers.assert_eq(KeyState.is_right_altgr_held(), false)
				helpers.assert_eq(logger.count("error"), 0)
			end)
		end)
	end

	helpers.it("answers false and reports a query that raises", function()
		with_state(RAISING, function(KeyState, logger)
			helpers.assert_eq(KeyState.is_right_altgr_held(), false)
			helpers.assert_eq(logger.count("error", "event server gone"), 1)
		end)
	end)
end)

helpers.describe("key state: the held modifiers in words", function()
	local ALL_BITS = 0
	for _, mask in pairs(MASKS) do ALL_BITS = ALL_BITS | mask end
	local ALL_FLAGS = { cmd = true, alt = true, ctrl = true, shift = true, fn = true }

	for _, case in ipairs({
		{ MASKS.deviceRightCommand, { cmd = true }, MASKS, "rcmd" },
		{ MASKS.deviceLeftCommand, { cmd = true }, MASKS, "lcmd" },
		{ MASKS.deviceRightAlternate, { alt = true }, MASKS, "ropt" },
		{ MASKS.deviceLeftAlternate, { alt = true }, MASKS, "lopt" },
		{ MASKS.deviceRightControl, { ctrl = true }, MASKS, "rctrl" },
		{ MASKS.deviceLeftControl, { ctrl = true }, MASKS, "lctrl" },
		{ MASKS.deviceRightShift, { shift = true }, MASKS, "rshift" },
		{ MASKS.deviceLeftShift, { shift = true }, MASKS, "lshift" },
		{ ALL_BITS, ALL_FLAGS, MASKS, "rcmd lcmd ropt lopt rctrl lctrl rshift lshift fn(generic)" },
		{ 0, ALL_FLAGS, MASKS, "cmd(generic) alt(generic) ctrl(generic) shift(generic) fn(generic)" },
		{ 0, {}, MASKS, "(none)" },
		{ MASKS.deviceLeftControl, { ctrl = true }, masks_without("deviceRightControl"), "lctrl" },
		-- Masks this Hammerspoon does not name leave every family without a side.
		{ MASKS.deviceLeftControl, ALL_FLAGS, {}, "cmd(generic) alt(generic) ctrl(generic) shift(generic) fn(generic)" },
		{ nil, ALL_FLAGS, MASKS, "cmd alt ctrl shift fn" },
		{ 0, { alt = true }, nil, "alt" },
		{ nil, {}, nil, "(none)" },
	}) do
		helpers.it("reads " .. case[4] .. " from bits " .. tostring(case[1]), function()
			with_state(keyboard(case[1], case[2], case[3]), function(KeyState)
				helpers.assert_eq(KeyState.describe_held_modifiers(), case[4])
			end)
		end)
	end

	helpers.it("lists the plain flags when the event API is missing", function()
		local world = keyboard(MASKS.deviceLeftShift, { shift = true })
		world.eventtap.event = nil
		with_state(world, function(KeyState)
			helpers.assert_eq(KeyState.describe_held_modifiers(), "shift")
		end)
	end)

	for _, case in ipairs(UNANSWERED) do
		helpers.it("says the state is unavailable for " .. case[1], function()
			with_state(case[2], function(KeyState)
				helpers.assert_eq(KeyState.describe_held_modifiers(), "(unavailable)")
			end)
		end)
	end

	helpers.it("says so when the query raises", function()
		with_state(RAISING, function(KeyState)
			helpers.assert_eq(KeyState.describe_held_modifiers(), "(error)")
		end)
	end)
end)

helpers.describe("key state: the CapsLock lock", function()
	for _, case in ipairs({
		{ true, true, "on" }, { false, false, "off" }, { "yes", true, "on for any true value" }, { nil, false, "off by default" },
	}) do
		helpers.it("switches the lock " .. case[3], function()
			local requested
			with_state({ hid = { capslock = { set = function(state) requested = state; return state end } } },
				function(KeyState, logger)
					helpers.assert_eq(KeyState.set_capslock(case[1]), true)
					helpers.assert_eq(requested, case[2])
					helpers.assert_eq(logger.count("error"), 0)
				end)
		end)
	end

	for _, case in ipairs({
		{ "keeps the other state", function(state) return not state end },
		{ "gives no answer", function() return nil end },
		{ "raises", function() error("HID refused") end },
	}) do
		helpers.it("refuses and reports a lock that " .. case[1], function()
			with_state({ hid = { capslock = { set = case[2] } } }, function(KeyState, logger)
				helpers.assert_eq(KeyState.set_capslock(true), false)
				helpers.assert_eq(logger.count("error"), 1)
			end)
		end)
	end

	for _, method in ipairs({ "toggle_capslock", "capslock_on" }) do
		helpers.it(method .. " says the lock is unavailable without the HID API", function()
			for _, world in ipairs({ {}, { hid = {} }, { hid = { capslock = { toggle = true, get = true } } } }) do
				with_state(world, function(KeyState)
					local state, reason = KeyState[method]()
					helpers.assert_nil(state)
					helpers.assert_contains(reason, "unavailable")
				end)
			end
		end)
	end
end)
