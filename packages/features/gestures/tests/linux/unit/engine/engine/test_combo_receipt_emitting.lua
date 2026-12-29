--- tests/unit/gestures/engine/engine/test_combo_receipt_emitting.lua

--- ==============================================================================
--- MODULE: Who May Authorize Another Producer for a Chord
--- DESCRIPTION:
--- When the uinput device was never acquired, press() answers an unavailable
--- receipt that lets the caller try xdotool. Any doubt about the writer or the
--- broker it was issued against must answer refused instead: a second producer
--- after a partial delivery would repeat the chord.
--- ==============================================================================

local helpers = require("tests.helpers")

local WRITER = "platform.input.uinput_writer"
local BROKER = "platform.input.modifier_broker"
local NAMES = { "core.logger.engine.shim", WRITER, BROKER, "gestures.engine.combo_emitter" }
local COMBO = "ctrl+Right"

--- Runs a body over the real writer and broker modules, never opened.
--- @param prepare function|nil Changes the modules before the emitter captures them.
--- @param body function Receives the emitter, the writer and the broker.
local function with_modules(prepare, body)
	local saved = {}
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	package.loaded["core.logger.engine.shim"] = helpers.make_logger_stub()
	local ok, err = pcall(function()
		local writer = helpers.load_module(WRITER)
		local broker = helpers.load_module(BROKER)
		if prepare then prepare(writer, broker) end
		body(helpers.load_module("gestures.engine.combo_emitter"), writer, broker)
	end)
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- Presses and answers the outcome kind with its receipt.
local function press(emitter)
	local accepted, result = emitter.press(COMBO)
	helpers.assert_eq(accepted, false)
	return result.kind, result
end

local function copy(source)
	local out = {}
	for key, value in pairs(source) do out[key] = value end
	return out
end

helpers.describe("chord receipt: only the untouched issuer (combo-receipt)", function()
	helpers.it("issues an unavailable receipt on an idle, never opened device", function()
		with_modules(nil, function(emitter)
			local kind, result = press(emitter)
			helpers.assert_eq(kind, "unavailable")
			helpers.assert_eq(emitter.can_fallback(result, COMBO), true)
		end)
	end)

	helpers.it("lets a receipt be collected once nobody holds it", function()
		with_modules(nil, function(emitter)
			local seen = setmetatable({}, { __mode = "v" })
			do local _, result = press(emitter); seen[1] = result end
			collectgarbage("collect"); collectgarbage("collect")
			helpers.assert_nil(seen[1], "every refused press would otherwise be retained for good")
		end)
	end)

	-- Each change alone, after the receipt was issued.
	local after = {
		["a metatable on the writer"] = function(writer) setmetatable(writer, {}) end,
		["a metatable on the broker"] = function(_, broker) setmetatable(broker, {}) end,
		["another broker module"] = function(_, broker) package.loaded[BROKER] = copy(broker) end,
		["another writer module"] = function(writer) package.loaded[WRITER] = copy(writer) end,
		["another broker lookup"] = function(_, broker) broker.for_channel = function() return nil end end,
		["a writer export removed"] = function(writer) writer.emit = nil end,
		["a writer export turned into data"] = function(writer) writer.emit = "emit" end,
		["a writer export added"] = function(writer) writer.shortcut = function() end end,
		["a broker now bound"] = function(writer, broker)
			assert(writer._set_backend({ open = function() return 5 end, ioctl = function() return true end,
				close = function() return true end, write = function() return true end }) ~= false)
			assert(writer.open()); assert(broker.attach(writer))
		end,
	}
	for label, change in pairs(after) do
		helpers.it("refuses a receipt after " .. label, function()
			with_modules(nil, function(emitter, writer, broker)
				local kind, result = press(emitter)
				helpers.assert_eq(kind, "unavailable")
				change(writer, broker)
				helpers.assert_eq(emitter.can_fallback(result, COMBO), false)
			end)
		end)
	end

end)

helpers.describe("chord receipt: a press over doubtful modules (combo-receipt)", function()
	-- Each change alone, before the press that would issue it.
	local before = {
		["a copy of the writer"] = function(writer) package.loaded[WRITER] = copy(writer) end,
		["a copy of the broker"] = function(_, broker) package.loaded[BROKER] = copy(broker) end,
		["a broker lookup replaced"] = function(_, broker)
			broker.for_channel = function() return nil end
		end,
		["a writer export removed"] = function(writer) writer.capture_output = nil end,
		["a writer export added"] = function(writer) writer.shortcut = function() end end,
		["a metatable on the writer"] = function(writer) setmetatable(writer, {}) end,
	}
	for label, change in pairs(before) do
		helpers.it("issues none after " .. label, function()
			with_modules(nil, function(emitter, writer, broker)
				change(writer, broker)
				local kind, result = press(emitter)
				helpers.assert_eq(kind, "refused")
				helpers.assert_eq(emitter.can_fallback(result, COMBO), false)
			end)
		end)
	end

end)

helpers.describe("chord receipt: what the writer observes (combo-receipt)", function()
	helpers.it("does not question a writer it cannot vouch for", function()
		local asked = 0
		with_modules(function(writer)
			writer.unavailable_for_output = function() asked = asked + 1; return true, 0 end
		end, function(emitter, writer)
			helpers.assert_eq(press(emitter), "unavailable")
			helpers.assert_eq(asked, 1)
			setmetatable(writer, {})
			helpers.assert_eq(press(emitter), "refused")
			helpers.assert_eq(asked, 1)
		end)
	end)

	helpers.it("accepts no observation but idle with a whole generation from zero", function()
		local cases = { { false, 0 }, { true }, { true, -1 }, { true, 1.5 }, { true, 0 / 0 } }
		for index, case in ipairs(cases) do
			with_modules(function(writer)
				writer.unavailable_for_output = function() return case[1], case[2] end
			end, function(emitter)
				helpers.assert_eq(press(emitter), "refused", "case " .. index)
			end)
		end
	end)

	helpers.it("issues none when the writer changes while it is observed", function()
		local target
		with_modules(function(writer)
			writer.unavailable_for_output = function() setmetatable(target, {}); return true, 0 end
		end, function(emitter, writer)
			target = writer
			helpers.assert_eq(press(emitter), "refused")
		end)
	end)

	helpers.it("answers refused, not an error, on a broker without a lookup", function()
		with_modules(function(_, broker) broker.for_channel = nil end, function(emitter)
			helpers.assert_eq(press(emitter), "refused")
		end)
	end)

	helpers.it("still loads and refuses on a session where the writer cannot load", function()
		for _, broken in ipairs({ "raises", "data" }) do
			local saved, saved_preload = package.loaded[WRITER], package.preload[WRITER]
			package.loaded[WRITER] = broken == "data" and 7 or nil
			package.preload[WRITER] = broken == "raises" and function() error("no writer") end or nil
			local ok, err = pcall(function()
				local emitter = helpers.load_module("gestures.engine.combo_emitter")
				local accepted, result = emitter.press(COMBO)
				helpers.assert_eq({ accepted, result.kind }, { false, "refused" }, broken)
			end)
			package.loaded[WRITER], package.preload[WRITER] = saved, saved_preload
			if not ok then error(err, 0) end
		end
	end)
end)
