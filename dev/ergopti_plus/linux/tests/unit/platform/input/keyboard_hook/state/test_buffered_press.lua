--- tests/unit/platform/input/keyboard_hook/state/test_buffered_press.lua

--- ==============================================================================
--- MODULE: A Press That Waits For Its Second Key
--- DESCRIPTION:
--- The first key of a chord is kept back until the second one comes or the delay
--- ends. The token the hook issues for it stands for that one press: it is
--- issued only to the engine asking during that press, it dies with any owner it
--- names, and giving it up swallows the release nothing went down for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Lease = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_lease")

local CAPS, TAB, A = 58, 15, 30
local DOWN, UP = 1, 0
local ISSUER, READER = "keyboard.engine.keys.combination_engine", "platform.input.evdev_reader"
local WRITER, FINDER = "platform.input.uinput_writer", "hotstrings.engine.device_finder"

--- What reached the desktop so far.
local function wire(s)
	local words = {}
	for index, row in ipairs(s.rows) do words[index] = row[1] .. ":" .. row[2] end
	return table.concat(words, " ")
end

--- Presses the first key of the chord and hands its token to `body`.
local function waiting(body)
	local token
	Lease.with_chord(function(capture, ...)
		local issued = capture(...)
		token = token or issued
		return issued
	end, function(s)
		s.edge("a", CAPS, DOWN, 1000)
		helpers.assert_true(token ~= nil, "the waiting press has its token")
		helpers.assert_eq(wire(s), "", "and nothing reached the desktop")
		body(s, token)
	end)
end

helpers.describe("keyboard hook: the token of a waiting press", function()

	helpers.it("tells the press it stands for", function()
		waiting(function(s, token)
			local view = assert(s.hook.buffered_input_view(token))
			helpers.assert_eq({ view.source, view.code, view.at_ms }, { s.paths.a, CAPS, 1000 })
			helpers.assert_eq(view.physical_generation, s.hook.physical_source_receipt().generation)
			helpers.assert_eq({ view.origin_view.source, view.origin_view.code, view.origin_view.value }, { s.paths.a, CAPS, DOWN })
			helpers.assert_true(type(view.generation) == "number" and view.origin ~= nil)
			view.origin_view.code = A
			helpers.assert_eq(s.hook.buffered_input_view(token).origin_view.code, CAPS, "the view is a copy")
		end)
	end)

	helpers.it("is current as held only until its key goes up", function()
		waiting(function(s, token)
			local current = s.hook.buffered_input_current
			helpers.assert_eq({ current(token, true), current(token, false) }, { true, true })
			s.edge("a", CAPS, UP, 1020)
			helpers.assert_eq(current(token, true), false, "the finger left the key")
		end)
	end)

	helpers.it("is only what the hook issued", function()
		waiting(function(s, token)
			helpers.assert_eq(s.hook.buffered_input_current({}, false), false)
			helpers.assert_eq(s.hook.buffered_input_view({}), nil)
			helpers.assert_eq(s.hook.retire_buffered_input({}, s.engine), false)
			helpers.assert_eq(s.hook.buffered_input_current(token, false), true)
		end)
	end)

	helpers.it("dies with any function or module it was issued under", function()
		waiting(function(s, token)
			local ask, view = s.hook.buffered_input_current, s.hook.buffered_input_view
			local cases = { { package.loaded, FINDER, {} }, { package.loaded, WRITER, {} }, { package.loaded, READER, {} } }
			for name, names in pairs({
				[ISSUER] = { "input_owner_current", "buffered_request_current" }, [READER] = { "event_view", "source_current" },
				[WRITER] = { "transaction_emit", "output_view" }, [FINDER] = { "physical_sources" },
			}) do
				for _, field in ipairs(names) do cases[#cases + 1] = { package.loaded[name], field, false } end
			end
			for _, name in ipairs({ "stop", "key_text", "refresh_capture" }) do cases[#cases + 1] = { s.hook, name, false } end
			for _, name in ipairs({ "view", "has_debt", "output_current", "output_retired", "retire" }) do
				cases[#cases + 1] = { s.broker, name, false }
			end
			for _, case in ipairs(cases) do
				helpers.assert_true(ask(token, true), "current before " .. case[2])
				local value = case[3] or Lease.lookalike(rawget(case[1], case[2]))
				Lease.with_field(case[1], case[2], value, function()
					helpers.assert_eq({ ask(token, true), view(token) == nil }, { false, true }, "refused while " .. case[2] .. " is replaced")
				end)
			end
			helpers.assert_true(ask(token, true), "current again with every original back")
		end)
	end)

	helpers.it("dies when the engine is installed again", function()
		waiting(function(s, token)
			helpers.assert_eq(s.hook.set_remapper(s.engine, function() end), true)
			helpers.assert_eq(s.hook.buffered_input_current(token, false), false)
			s.edge("a", CAPS, UP, 1020)
			helpers.assert_eq(wire(s), "", "its release has no press to end")
		end)
	end)

end)

helpers.describe("keyboard hook: a waiting press given up", function()

	helpers.it("swallows its release for its own engine alone", function()
		waiting(function(s, token)
			helpers.assert_eq(s.hook.retire_buffered_input(token, {}), false, "another engine gives nothing up")
			helpers.assert_eq(s.hook.retire_buffered_input(token, s.engine), true)
			s.edge("a", CAPS, UP, 1020)
			helpers.assert_eq(wire(s), "", "no key-up for a key that never went down")
			s.edge("a", A, DOWN, 1300)
			helpers.assert_contains(wire(s), "30:1")
		end)
	end)

	helpers.it("leaves the next press of that key alone once it went up", function()
		waiting(function(s, token)
			s.edge("a", CAPS, UP, 1020)
			local before = wire(s)
			helpers.assert_eq(s.hook.retire_buffered_input(token, s.engine), true)
			s.edge("a", CAPS, DOWN, 2000)
			s.edge("a", CAPS, UP, 3500)
			helpers.assert_true(#wire(s) > #before, "the second press is the engine's, not swallowed")
		end)
	end)

end)

helpers.describe("keyboard hook: who may take a waiting press", function()

	helpers.it("is the installed engine, for the key and the time of this very press, once", function()
		local answers, asked = nil, false
		Lease.with_chord(function(capture, engine, code, at_ms)
			if asked then return capture(engine, code, at_ms) end
			asked = true
			answers = {
				other_engine = capture({}, code, at_ms) == nil,
				other_key = capture(engine, TAB, at_ms) == nil,
				other_time = capture(engine, code, at_ms + 1) == nil,
			}
			local token = capture(engine, code, at_ms)
			answers.taken = token ~= nil
			answers.once = capture(engine, code, at_ms) == nil
			return token
		end, function(s)
			s.edge("a", CAPS, DOWN, 1000)
			helpers.assert_eq(s.hook.capture_buffered_input(s.engine, CAPS, 1000), nil, "the press is over")
		end)
		helpers.assert_eq(answers, { other_engine = true, other_key = true, other_time = true, taken = true, once = true })
	end)

	helpers.it("types the key at once when the press cannot be kept", function()
		Lease.with_chord(function() return nil end, function(s)
			s.edge("a", CAPS, DOWN, 1000)
			helpers.assert_eq(wire(s), "29:1", "CapsLock is Ctrl again, with no delay")
			s.edge("a", CAPS, UP, 2500)
			helpers.assert_eq(wire(s), "29:1 29:0")
		end)
	end)

	helpers.it("refuses while an owner is replaced", function()
		for _, name in ipairs({ "event_view", "source_owner_current" }) do
			local refused
			Lease.with_chord(function(capture, ...)
				local arguments = { ... }
				Lease.with_field(package.loaded[READER], name, Lease.lookalike(package.loaded[READER][name]), function()
					refused = capture(unpack(arguments)) == nil
				end)
				return nil
			end, function(s) s.edge("a", CAPS, DOWN, 1000) end)
			helpers.assert_eq(refused, true, name)
		end
	end)

end)
