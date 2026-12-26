--- tests/unit/platform/input/synthetic_input/test_one_shot_shift_edges.lua

--- ==============================================================================
--- MODULE: One-shot Shift Edge Tests
--- DESCRIPTION:
--- Which keys spend, keep or outlive an armed one-shot Shift, and what the owner
--- refuses. The keyboard translation is an explicit double.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"keyboard.adapters.one_shot_shift", "keyboard.engine.capsword_output", "core.logger.engine.keystroke_integrity",
	"core.fs.adapters.file_system", "core.fs.adapters.json_codec", "core.events.timer_scheduler",
	"platform.input.synthetic_input", "core.fs.engine.paths",
}
local SHIFT, COMMAND, CONTROL_FLAG = 2, 4, 8
local CATALOGUE = { results = { { char = ".", result = " :" } }, magic_key_result = "!" }
-- Key code -> its text alone, and with Shift.
local LAYOUT = { [0] = { "a", "A" }, [47] = { ".", ":" }, [1] = { "é", "2" } }

--- A physical key-down double. It refuses a read asked with AppKit's modifiers dropped.
--- @param text any What the key types; the layout's text when nil.
local function key_event(code, text, flags, repeated)
	local raw, unicode = flags or 0, text
	if unicode == nil then unicode = (LAYOUT[code] or { "" })[1] end
	local event = { code_reads = 0, unicode_writes = 0 }
	function event.getKeyCode() event.code_reads = event.code_reads + 1; return code end
	function event.getFlags() return { cmd = (raw & COMMAND) ~= 0, ctrl = (raw & CONTROL_FLAG) ~= 0 } end
	function event.rawFlags(_, value) if value ~= nil then raw = value end; return raw end
	function event.getCharacters(_, without_modifiers)
		helpers.assert_eq(without_modifiers, false, "the text is read with the held modifiers")
		return unicode
	end
	function event.setUnicodeString(_, value) event.unicode_writes = event.unicode_writes + 1; unicode = value end
	function event.getProperty(_, property)
		helpers.assert_eq(property, 8)
		return repeated and 1 or 0
	end
	return event
end

local function translate(code, flags)
	local texts = LAYOUT[code]
	return texts and texts[(flags & SHIFT) ~= 0 and 2 or 1]
end

--- Runs `body` over one adapter; `overrides` replace its dependencies, false removes one.
local function with_adapter(overrides, body)
	helpers.with_stub_scope(MODULES, function()
		local world = { emitted = {}, reported = {}, clock = 10 }
		package.loaded["platform.input.synthetic_input"] = {
			emit_key_strokes = function(text) world.emitted[#world.emitted + 1] = "default " .. text; return true end,
			keyboard_characters = translate,
		}
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return world.clock_ns end }
		package.loaded["keyboard.engine.capsword_output"] = {
			report = function(...) world.reported[#world.reported + 1] = table.pack(...) end,
		}
		local deps = {
			data = CATALOGUE, magic = function() return "★" end, now = function() return world.clock end,
			event = { rawFlagMasks = { shift = SHIFT }, properties = { keyboardEventAutorepeat = 8 } },
			translate = translate,
			emit = function(text) world.emitted[#world.emitted + 1] = text; return true end,
		}
		for name, value in pairs(overrides) do deps[name] = value or nil end
		world.build = function()
			return helpers.load_with_stubs("keyboard.adapters.one_shot_shift", { eventtap = { event = {
				rawFlagMasks = { shift = SHIFT }, properties = { keyboardEventAutorepeat = 8 },
			} } }).new(deps)
		end
		body(world)
	end)
end

--- Presses one key, hands it off and reports what the application gets.
local function press(adapter, code, text, flags, repeated)
	local event = key_event(code, text, flags, repeated)
	local consumed = adapter.key_down(event, code)
	adapter.finish(true)
	return consumed and "consumed" or event:getCharacters(false), event
end

helpers.describe("one-shot Shift: which key spends it (one-shot-edges)", function()
	helpers.it("ends at a key that deletes, confirms, tabulates or cancels, unchanged", function()
		for _, code in ipairs({ 51, 117, 36, 76, 48, 53 }) do
			with_adapter({}, function(world)
				local adapter = world.build()
				adapter.arm(2)
				local got, event = press(adapter, code, "x")
				helpers.assert_eq(got, "x", "key " .. code .. " is typed as it is")
				helpers.assert_eq(event:rawFlags(), 0)
				helpers.assert_eq(press(adapter, 0), "a", "key " .. code .. " spent the Shift")
			end)
		end
	end)

	helpers.it("waits through shortcuts and keys that type no text", function()
		local rows = {
			{ "Cmd+A", "a", COMMAND }, { "Ctrl+A", "a", CONTROL_FLAG }, { "a dead key", "" },
			{ "an unreadable text", false }, { "a control character", "\31" }, { "DEL", "\127" },
			{ "the first private-use code", utf8.char(0xF700) }, { "the last private-use code", utf8.char(0xF8FF) },
		}
		for _, row in ipairs(rows) do
			with_adapter({}, function(world)
				local adapter = world.build()
				adapter.arm(2)
				local got, event = press(adapter, 5, row[2], row[3])
				helpers.assert_eq(got, row[2], row[1] .. " is left alone")
				helpers.assert_eq(event:rawFlags(), row[3] or 0)
				helpers.assert_eq(press(adapter, 0), "A", row[1] .. " leaves the Shift armed")
			end)
		end
	end)

	helpers.it("is spent by any character next to those ranges, even one without a capital", function()
		for _, codepoint in ipairs({ 32, 126, 128, 0xF6FF, 0xF900 }) do
			with_adapter({}, function(world)
				local adapter = world.build()
				adapter.arm(2)
				local text = utf8.char(codepoint)
				helpers.assert_eq(press(adapter, 5, text), text)
				helpers.assert_eq(press(adapter, 0), "a", string.format("U+%04X spent the Shift", codepoint))
			end)
		end
	end)

	helpers.it("ends when it is canceled or reset", function()
		with_adapter({}, function(world)
			local adapter = world.build()
			adapter.arm(2)
			adapter.disarm()
			helpers.assert_eq(press(adapter, 0), "a")
			adapter.arm(2)
			adapter.reset()
			helpers.assert_eq(press(adapter, 0), "a")
		end)
	end)
end)

helpers.describe("one-shot Shift: what a press owns (one-shot-edges)", function()
	helpers.it("types the capital with the native Shift only when the layout gives text for it", function()
		for _, case in ipairs({ { nil, 0, "a" }, { "", 0, "a" }, { 7, 0, "a" }, { "Q", 1, "Q" } }) do
			with_adapter({}, function(world)
				local released = false
				local adapter = world.build()
				adapter.arm(2)
				adapter.key_down(key_event(0), 0)
				adapter.finish(true)
				-- The layout changes before the release, which asks it again.
				released, LAYOUT[0] = LAYOUT[0], { "a", case[1] }
				local event = key_event(0)
				local ok, consumed = pcall(adapter.key_up, event, 0)
				LAYOUT[0] = released
				helpers.assert_eq({ ok, consumed }, { true, false })
				helpers.assert_eq(event:rawFlags(), SHIFT)
				helpers.assert_eq(event.unicode_writes, case[2])
				helpers.assert_eq(event:getCharacters(false), case[3])
			end)
		end
	end)

	helpers.it("refuses a second press before the first is settled, until a reset", function()
		with_adapter({}, function(world)
			local adapter = world.build()
			adapter.arm(2)
			adapter.key_down(key_event(0), 0)
			local ok, detail = pcall(adapter.key_down, key_event(0), 0)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "one-shot callback ownership was not settled")
			adapter.reset()
			helpers.assert_eq(adapter.key_down(key_event(0), 0), false, "a reset settles it")
		end)
	end)

	helpers.it("reports only a serialized text to CapsWord", function()
		with_adapter({}, function(world)
			local adapter = world.build()
			adapter.arm(2)
			helpers.assert_eq(press(adapter, 0), "A")
			helpers.assert_eq(#world.reported, 0, "a natively shifted key crosses the watcher's own tap")
			adapter.arm(2)
			helpers.assert_eq(press(adapter, 47), "consumed")
			helpers.assert_eq(world.emitted, { " :" })
			helpers.assert_eq(world.reported, { { " :", n = 1 } })
		end)
	end)
end)

helpers.describe("one-shot Shift: the keys it does not own (one-shot-edges)", function()
	helpers.it("reads no key code for a repeat while no press is owned", function()
		with_adapter({}, function(world)
			local adapter = world.build()
			local idle = key_event(47, nil, 0, true)
			helpers.assert_eq(adapter.claim_repeat(idle), false)
			helpers.assert_eq(idle.code_reads, 0, "every key of a paused driver crosses this")
			adapter.arm(2)
			press(adapter, 47)
			helpers.assert_eq(adapter.claim_repeat(key_event(47, nil, 0, true)), true)
			helpers.assert_eq(adapter.claim_repeat(key_event(0, nil, 0, true)), false, "another key repeats")
		end)
	end)

	helpers.it("leaves a key alone while nothing is armed or owned", function()
		with_adapter({}, function(world)
			local adapter = world.build()
			-- An event no field of which may be read: ordinary typing crosses this.
			local unread = setmetatable({}, { __index = function(_, name) error("the key's " .. name .. " was read") end })
			helpers.assert_eq(adapter.key_down(unread, 0), false)
			adapter.arm(2)
			press(adapter, 47)
			for _, code in ipairs({ 0, 47 }) do
				local released = key_event(code)
				helpers.assert_eq(adapter.key_up(released, code), code == 47)
				helpers.assert_eq({ released:rawFlags(), released.unicode_writes }, { 0, 0 }, "no Shift on release " .. code)
			end
		end)
	end)

	helpers.it("forgets only the key that reached the application", function()
		with_adapter({}, function(world)
			local adapter = world.build()
			adapter.arm(2)
			press(adapter, 47)
			adapter.forget_passed_key(nil)
			adapter.forget_passed_key(0)
			helpers.assert_eq(adapter.claim_repeat(key_event(47, nil, 0, true)), true)
			adapter.forget_passed_key(47)
			helpers.assert_eq(adapter.claim_repeat(key_event(47, nil, 0, true)), false)
			helpers.assert_eq(adapter.key_up(key_event(47), 47), false, "its release reaches the application")
		end)
	end)
end)

helpers.describe("one-shot Shift: its default ports (one-shot-edges)", function()
	helpers.it("counts the timeout in seconds of the driver's clock, to the nanosecond", function()
		for _, case in ipairs({ { 2000000000, "A" }, { 2000000001, "a" } }) do
			with_adapter({ now = false }, function(world)
				local adapter = world.build()
				world.clock_ns = 0
				adapter.arm(2)
				world.clock_ns = case[1]
				helpers.assert_eq(press(adapter, 0), case[2], case[1] .. " ns after the tap")
			end)
		end
	end)

	helpers.it("uses the native events, the layout and the serializer of the driver", function()
		with_adapter({ event = false, translate = false, emit = false }, function(world)
			local adapter = world.build()
			adapter.arm(2)
			helpers.assert_eq(press(adapter, 47), "consumed")
			helpers.assert_eq(world.emitted, { "default  :" })
			helpers.assert_eq(adapter.claim_repeat(key_event(47, nil, 0, true)), true, "a native auto-repeat")
			helpers.assert_eq(adapter.claim_repeat(key_event(47, nil, 0, false)), false, "a fresh press")
			adapter.arm(2)
			helpers.assert_eq(press(adapter, 0), "A")
		end)
	end)

	helpers.it("requires the live magic key", function()
		with_adapter({ magic = false }, function(world)
			local ok, detail = pcall(world.build)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "one-shot Shift requires the live magic-key reader")
		end)
	end)
end)

helpers.describe("one-shot Shift: its result catalogue (one-shot-edges)", function()
	--- Builds over a file system answering `raw` and a codec answering `decoded`.
	local function build_from(raw, decoded, body)
		with_adapter({ data = false }, function(world)
			package.loaded["core.fs.adapters.file_system"] = { read = function(path) world.read = path; return raw end }
			package.loaded["core.fs.adapters.json_codec"] = {
				decode = function(text) helpers.assert_eq(text, raw); return decoded end,
			}
			body(world, pcall(world.build))
		end)
	end

	helpers.it("reads the shared results once, before the taps start", function()
		build_from("{}", CATALOGUE, function(world, ok, adapter)
			helpers.assert_eq(ok, true)
			helpers.assert_eq(world.read, helpers.shared("tap_hold/data/one_shot_shift.json"))
			adapter.arm(2)
			press(adapter, 47)
			helpers.assert_eq(world.emitted, { " :" })
		end)
	end)

	helpers.it("reads no file when the results are given", function()
		with_adapter({}, function(world)
			package.loaded["core.fs.adapters.file_system"] = { read = function(path) world.read = path end }
			local adapter = world.build()
			adapter.arm(2)
			press(adapter, 47)
			helpers.assert_eq(world.emitted, { " :" })
			helpers.assert_nil(world.read)
		end)
	end)

	helpers.it("names an unreadable and a malformed file apart", function()
		build_from(nil, nil, function(_, ok, detail)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "one-shot Shift results are unreadable")
		end)
		build_from("{", nil, function(_, ok, detail)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "one-shot Shift results are malformed")
		end)
	end)
end)
