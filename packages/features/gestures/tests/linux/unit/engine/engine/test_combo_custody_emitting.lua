--- tests/unit/gestures/engine/engine/test_combo_custody_emitting.lua

--- ==============================================================================
--- MODULE: What a Chord Releases When the Output Channel Says No
--- DESCRIPTION:
--- Drives press_codes over a controlled channel reservation: every refusal and
--- every failed write must release what was pressed, give suspended modifiers
--- back and answer false with the kind of the failure.
--- ==============================================================================

local helpers = require("tests.helpers")

local WRITER = "platform.input.uinput_writer"
local BROKER = "platform.input.modifier_broker"
local HOOK = "platform.input.keyboard_hook"
local LOGGER = "core.logger.engine.shim"

--- Runs a body against a controlled output channel.
--- @param options table { borrow = {code=true}, fail = fn(op, code, value),
---   legacy = boolean, busy = boolean, held = {code…}, hook = any }
--- @param body function Receives the emitter and the journal.
local function with_channel(options, body)
	options = options or {}
	local journal = { ops = {}, stops = {}, logs = {} }
	local function note(op, ...)
		journal.ops[#journal.ops + 1] = table.concat({ op, ... }, " ")
	end
	local function answer(op, code, value)
		if options.fail then return options.fail(op, code, value) end
		return true
	end
	local reservation = {
		emit = function(code, value) note("emit", code, value); return answer("emit", code, value) end,
		borrow = function(code) return (options.borrow or {})[code] == true end,
		neutralize = function(code) note("neutralize", code); return answer("neutralize", code) end,
		restore = function(code) note("restore", code); return answer("restore", code) end,
		finish = function() note("finish"); return answer("finish") end,
	}
	local writer = { is_open = function() return true end,
		emit = function(code, value) note("raw", code, value); return answer("raw", code, value) end }
	local broker = { for_channel = function()
		if options.legacy then return nil end
		return { begin = function() if options.busy then return nil end return reservation end }
	end }
	local hook = options.hook
	if hook == nil then
		hook = {
			held_text_modifier_codes = function() return options.held or {} end,
			held_shortcut_modifier_codes = function() return {} end,
			emergency_stop = function(reason) journal.stops[#journal.stops + 1] = reason end,
		}
	end
	local log = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "warn", "error" }) do
		log[level] = function(_, pattern, ...)
			journal.logs[#journal.logs + 1] = level .. ": " .. string.format(pattern, ...)
		end
	end
	local names = { WRITER, BROKER, HOOK, LOGGER, "gestures.engine.combo_emitter" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded[WRITER], package.loaded[BROKER] = writer, broker
	package.loaded[HOOK], package.loaded[LOGGER] = hook, log
	local ok, err = pcall(function()
		body(helpers.load_module("gestures.engine.combo_emitter"), journal)
	end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- Refuses the listed operations, by "op code value" or "op code" or "op".
local function refusing(...)
	local refused = {}
	for _, key in ipairs({ ... }) do refused[key] = true end
	return function(op, code, value)
		local exact = table.concat({ op, code, value }, " ")
		return not refused[exact]
	end
end

local function result_of(ok, result) return { ok, result.kind } end

local FULL = { "emit 29 1", "emit 30 1", "emit 30 0", "emit 29 0", "finish" }

helpers.describe("chord custody: the reserved channel (combo-custody)", function()
	helpers.it("presses, releases in reverse, finishes and says how much", function()
		with_channel(nil, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 }, "chord")), { true, "emitted" })
			helpers.assert_eq(journal.ops, FULL)
			helpers.assert_eq(journal.logs, { "debug: Emitted 'chord' (1 modifier(s), 1 key(s))." })
			helpers.assert_eq(journal.stops, {})
		end)
	end)

	helpers.it("names a chord without a label by its codes", function()
		with_channel(nil, function(emitter, journal)
			helpers.assert_eq(emitter.press_codes({ 29, 42 }, { 30, 31 }), true)
			helpers.assert_eq(journal.logs, { "debug: Emitted '29+42|30+31' (2 modifier(s), 2 key(s))." })
		end)
	end)

	helpers.it("refuses a malformed request before any reservation", function()
		for _, request in ipairs({ { nil, { 30 } }, { {}, nil }, { {}, {} }, { "ctrl", { 30 } } }) do
			with_channel(nil, function(emitter, journal)
				helpers.assert_eq(result_of(emitter.press_codes(request[1], request[2])), { false, "refused" })
				helpers.assert_eq(journal.ops, {})
			end)
		end
	end)

	helpers.it("refuses a busy channel without writing", function()
		with_channel({ busy = true }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })), { false, "refused" })
			helpers.assert_eq(journal.ops, {})
		end)
	end)

	helpers.it("refuses a key another owner holds, and settles the reservation", function()
		with_channel({ borrow = { [30] = true } }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })), { false, "refused" })
			helpers.assert_eq(journal.ops, { "finish" })
			helpers.assert_eq(journal.stops, {})
		end)
	end)

	helpers.it("stops the keyboard when that reservation cannot be settled", function()
		with_channel({ borrow = { [30] = true }, fail = refusing("finish") }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })),
				{ false, "custody_unresolved" })
			helpers.assert_eq(journal.stops, { "gesture output custody unresolved" })
		end)
	end)

	helpers.it("reports unresolved custody when a finished chord cannot be settled", function()
		with_channel({ fail = refusing("finish") }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })),
				{ false, "custody_unresolved" })
			helpers.assert_eq(journal.ops, FULL)
			helpers.assert_eq(journal.stops, { "gesture output custody unresolved" })
		end)
	end)

	helpers.it("answers even when the hook has no emergency stop", function()
		with_channel({ fail = refusing("finish"), hook = {} }, function(emitter)
			helpers.assert_eq(result_of(emitter.press_codes({}, { 30 })), { false, "custody_unresolved" })
		end)
	end)

end)

helpers.describe("chord custody: modifiers held by others (combo-custody)", function()
	helpers.it("does not press or release a modifier it borrows", function()
		with_channel({ borrow = { [29] = true } }, function(emitter, journal)
			helpers.assert_eq(emitter.press_codes({ 29 }, { 30 }), true)
			helpers.assert_eq(journal.ops, { "emit 30 1", "emit 30 0", "finish" })
		end)
	end)

	helpers.it("lifts foreign modifiers in order, gives them back in reverse, keeps the family", function()
		with_channel({ borrow = { [125] = true, [56] = true, [97] = true, [42] = true } },
			function(emitter, journal)
				helpers.assert_eq(emitter.press_codes({ 29 }, { 30 }), true)
				helpers.assert_eq(journal.ops, { "neutralize 42", "neutralize 56", "neutralize 125",
					"emit 29 1", "emit 30 1", "emit 30 0", "emit 29 0",
					"restore 125", "restore 56", "restore 42", "finish" })
			end)
	end)

	helpers.it("lifts a code a hold keeps down that is no modifier key", function()
		with_channel({ held = { 58 }, borrow = { [58] = true } }, function(emitter, journal)
			helpers.assert_eq(emitter.press_codes({}, { 30 }), true)
			helpers.assert_eq(journal.ops[1], "neutralize 58")
		end)
	end)

	helpers.it("gives back what it lifted when lifting the next is refused or raises", function()
		for _, throws in ipairs({ false, true }) do
			local fail = function(op, code)
				if op == "neutralize" and code == 56 then
					if throws then error("controlled refusal") end
					return false
				end
				return true
			end
			with_channel({ borrow = { [42] = true, [56] = true }, fail = fail }, function(emitter, journal)
				helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })), { false, "native_failed" })
				helpers.assert_eq(journal.ops,
					{ "neutralize 42", "neutralize 56", "restore 56", "restore 42", "finish" })
			end)
		end
	end)

end)

helpers.describe("chord custody: a write that fails (combo-custody)", function()
	helpers.it("releases only the keys whose press was acknowledged, last first", function()
		with_channel({ fail = refusing("emit 31 1") }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30, 31 })), { false, "native_failed" })
			helpers.assert_eq(journal.ops,
				{ "emit 29 1", "emit 30 1", "emit 31 1", "emit 30 0", "emit 29 0", "finish" })
		end)
	end)

	helpers.it("retries a refused release once during cleanup", function()
		local refused = false
		local fail = function(op, code, value)
			if op == "emit" and code == 30 and value == 0 and not refused then refused = true; return false end
			return true
		end
		with_channel({ fail = fail }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })), { false, "native_failed" })
			helpers.assert_eq(journal.ops,
				{ "emit 29 1", "emit 30 1", "emit 30 0", "emit 30 0", "emit 29 0", "finish" })
		end)
	end)

	helpers.it("does not release a second time what already came up", function()
		with_channel({ fail = refusing("emit 29 0") }, function(emitter, journal)
			helpers.assert_eq(emitter.press_codes({ 29 }, { 30, 31 }), false)
			helpers.assert_eq(journal.ops, { "emit 29 1", "emit 30 1", "emit 31 1", "emit 31 0",
				"emit 30 0", "emit 29 0", "emit 29 0", "finish" })
		end)
	end)

	helpers.it("says custody is unresolved when the cleanup cannot release a key", function()
		with_channel({ fail = refusing("emit 30 1", "emit 29 0") }, function(emitter)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })),
				{ false, "custody_unresolved" })
		end)
	end)

	helpers.it("says custody is unresolved when a failed chord cannot be settled", function()
		with_channel({ fail = refusing("emit 30 1", "finish") }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({}, { 30 })), { false, "custody_unresolved" })
			helpers.assert_eq(journal.stops, { "gesture output custody unresolved" })
		end)
	end)

	helpers.it("retries only the modifier that could not come back", function()
		local options = { borrow = { [42] = true, [56] = true }, fail = refusing("restore 42") }
		with_channel(options, function(emitter, journal)
			helpers.assert_eq(emitter.press_codes({}, { 30 }), false)
			helpers.assert_eq(journal.ops, { "neutralize 42", "neutralize 56", "emit 30 1", "emit 30 0",
				"restore 56", "restore 42", "restore 42", "finish" })
		end)
	end)

	helpers.it("never lifts a requested code, even one that is no modifier key", function()
		with_channel({ held = { 58 }, borrow = { [58] = true } }, function(emitter, journal)
			helpers.assert_eq(emitter.press_codes({ 58 }, { 30 }), true)
			helpers.assert_eq(journal.ops, { "emit 30 1", "emit 30 0", "finish" })
		end)
	end)

end)

helpers.describe("chord custody: a release that fails (combo-custody)", function()
	helpers.it("fails when the last modifier cannot be released, and says custody is unresolved", function()
		for _, throws in ipairs({ false, true }) do
			local fail = function(op, code, value)
				if op == "emit" and code == 29 and value == 0 then
					if throws then error("controlled refusal") end
					return false
				end
				return true
			end
			with_channel({ fail = fail }, function(emitter)
				helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })),
					{ false, "custody_unresolved" })
			end)
		end
	end)

	helpers.it("says custody is unresolved when a lifted modifier cannot come back", function()
		with_channel({ borrow = { [56] = true }, fail = refusing("restore 56") }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })),
				{ false, "custody_unresolved" })
			helpers.assert_eq(journal.ops[#journal.ops], "finish")
		end)
	end)
end)

helpers.describe("chord custody: a legacy channel (combo-custody)", function()
	helpers.it("releases every key it tried to press, even the refused one", function()
		with_channel({ legacy = true, fail = refusing("raw 30 1") }, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 })), { false, "native_failed" })
			helpers.assert_eq(journal.ops, { "raw 29 1", "raw 30 1", "raw 30 0", "raw 29 0" })
		end)
	end)

	helpers.it("leaves a modifier the hand holds alone", function()
		with_channel({ legacy = true, held = { 29 } }, function(emitter, journal)
			helpers.assert_eq(emitter.press_codes({ 29 }, { 30 }), true)
			helpers.assert_eq(journal.ops, { "raw 30 1", "raw 30 0" })
		end)
	end)

	helpers.it("treats a hook that cannot say what is held as holding nothing", function()
		local hooks = {
			7, -- not a table
			{}, -- no accessor
			{ held_text_modifier_codes = function() error("controlled") end,
				held_shortcut_modifier_codes = function() return "29" end },
		}
		for _, hook in ipairs(hooks) do
			with_channel({ legacy = true, hook = hook }, function(emitter, journal)
				helpers.assert_eq(emitter.press_codes({ 29 }, { 30 }), true)
				helpers.assert_eq(journal.ops, { "raw 29 1", "raw 30 1", "raw 30 0", "raw 29 0" })
			end)
		end
	end)

	helpers.it("treats a hook that cannot load as holding nothing", function()
		with_channel({ legacy = true }, function(emitter, journal)
			local saved_preload = package.preload[HOOK]
			package.loaded[HOOK] = nil
			package.preload[HOOK] = function() error("no hook") end
			local called, accepted = pcall(emitter.press_codes, { 29 }, { 30 })
			package.preload[HOOK] = saved_preload
			helpers.assert_eq({ called, accepted }, { true, true })
			helpers.assert_eq(#journal.ops, 4)
		end)
	end)

	helpers.it("lists every modifier key and every held code, sorted", function()
		with_channel({ held = { 58, 29 } }, function(emitter)
			helpers.assert_eq(emitter.modifier_codes(), { 29, 42, 54, 56, 58, 97, 100, 125, 126 })
		end)
	end)
end)

--- An admission answering from a script of values, in order, then true.
local function admission(current, cached)
	local calls = { current = 0, cached = 0 }
	local function scripted(name, script)
		return function()
			calls[name] = calls[name] + 1
			local value = script and script[calls[name]]
			if value == "raise" then error("controlled admission failure") end
			if value == nil then return true end
			return value
		end
	end
	return { current = scripted("current", current), cached = scripted("cached", cached) }, calls
end

helpers.describe("chord custody: the caller's admission (combo-custody)", function()
	helpers.it("refuses before writing when the admission is not true", function()
		for _, value in ipairs({ false, "yes", "raise" }) do
			for _, method in ipairs({ "press", "press_codes" }) do
				with_channel(nil, function(emitter, journal)
					local publication = admission({ value })
					local ok, result
					if method == "press" then ok, result = emitter.press("ctrl+a", publication)
					else ok, result = emitter.press_codes({ 29 }, { 30 }, "a", publication) end
					helpers.assert_eq(result_of(ok, result), { false, "refused" }, method)
					helpers.assert_eq(journal.ops, {})
				end)
			end
		end
	end)

	helpers.it("admits a full chord that stays current", function()
		with_channel(nil, function(emitter, journal)
			helpers.assert_eq(emitter.press("ctrl+a", admission()), true)
			helpers.assert_eq(journal.ops, FULL)
		end)
	end)

	helpers.it("presses nothing once admission ends while modifiers are lifted", function()
		with_channel({ borrow = { [56] = true } }, function(emitter, journal)
			local publication = admission({ true, false })
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 }, "a", publication)),
				{ false, "native_failed" })
			helpers.assert_eq(journal.ops, { "neutralize 56", "restore 56", "finish" })
		end)
	end)

	helpers.it("checks the cached admission before each press", function()
		with_channel(nil, function(emitter, journal)
			local publication = admission(nil, { true, false })
			helpers.assert_eq(result_of(emitter.press_codes({ 29 }, { 30 }, "a", publication)),
				{ false, "native_failed" })
			helpers.assert_eq(journal.ops, { "emit 29 1", "emit 29 0", "finish" })
		end)
	end)

end)

helpers.describe("chord custody: what a refusal tells (combo-custody)", function()
	helpers.it("says nothing about a combo it was not admitted to read", function()
		with_channel(nil, function(emitter, journal)
			helpers.assert_eq(emitter.press("ctrl+Pause", admission({ false })), false)
			helpers.assert_eq(journal.logs, {})
		end)
	end)

	helpers.it("logs a malformed request and a closed device under its module", function()
		with_channel(nil, function(emitter, journal)
			local tags = {}
			package.loaded[LOGGER].error = function(tag, pattern, ...)
				tags[#tags + 1] = tag
				journal.logs[#journal.logs + 1] = string.format(pattern, ...)
			end
			package.loaded[WRITER].is_open = function() return false end
			helpers.assert_eq(emitter.press_codes({}, {}), false)
			helpers.assert_eq(result_of(emitter.press_codes({}, { 30 }, "shut")), { false, "refused" })
			helpers.assert_eq(journal.logs, { "press_codes() needs a modifier list and at least one key.",
				"The uinput device is not open — 'shut' was not emitted." })
			helpers.assert_eq(tags, { "gestures.combo_emitter", "gestures.combo_emitter" })
		end)
	end)

	helpers.it("says why an unknown combo is not emitted", function()
		with_channel(nil, function(emitter, journal)
			helpers.assert_eq(result_of(emitter.press("ctrl+Pause")), { false, "refused" })
			helpers.assert_eq(journal.logs, { "error: Cannot emit 'ctrl+Pause': Pause." })
			helpers.assert_eq(journal.ops, {})
		end)
	end)

	helpers.it("refuses and says so without a usable writer", function()
		for index, writer in ipairs({ { emit = "no" }, {}, 7, false }) do
			with_channel(nil, function(emitter, journal)
				local saved_preload = package.preload[WRITER]
				package.loaded[WRITER] = writer or nil
				if not writer then package.preload[WRITER] = function() error("no writer") end end
				local called, ok, result = pcall(emitter.press_codes, { 29 }, { 30 }, "lost")
				package.preload[WRITER] = saved_preload
				helpers.assert_eq({ called, ok, result.kind }, { true, false, "refused" }, "writer " .. index)
				helpers.assert_eq(journal.logs, { "error: No uinput writer — 'lost' cannot be emitted." })
			end)
		end
	end)
end)
