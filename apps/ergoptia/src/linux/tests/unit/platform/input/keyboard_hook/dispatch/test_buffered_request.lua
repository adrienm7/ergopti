--- tests/unit/platform/input/keyboard_hook/dispatch/test_buffered_request.lua

--- ==============================================================================
--- MODULE: Asking The Hook To Keep A Press Waiting
--- DESCRIPTION:
--- An engine may keep the press it is being given, once, from inside its own
--- decision. Everything it names must be that press, the press must be the
--- keyboard's own, and nothing may change while the hook looks. What was kept is
--- forgotten with its token.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A = 30

--- Presses A and lets the engine ask from inside its decision.
--- @param ask function (session, engine, at_ms, value) -> answer
--- @param options table|nil { before?, start?, value?, after?(session, answer) }
--- @return any answer
local function asking(ask, options)
	options = options or {}
	local session, answer
	local engine = Engines.new({ process = function(engine, code, value, at_ms)
		if code == A and value == (options.value or 1) then answer = ask(session, engine, at_ms, value) end
		return {}
	end })
	Dispatch.session({ engine = engine, start = options.start, before = function(s)
		session = s
		if options.before then options.before(s) end
	end }, function(s)
		s.type({ A, 1, 5000 })
		if options.value then s.type({ A, options.value, 6000 }) end
		if options.after then options.after(s, answer) end
	end)
	return answer
end

--- Whether the hook keeps the press it is asked for.
local function kept(s, engine, at_ms) return s.hook.capture_buffered_input(engine, A, at_ms) ~= nil end

helpers.describe("buffered press: the request", function()
	helpers.it("is accepted for the press being decided, and once", function()
		assert_eq(asking(function(s, engine, at_ms) return { kept(s, engine, at_ms), kept(s, engine, at_ms) } end), { true, false })
	end)

	helpers.it("is refused for another engine, key or time", function()
		assert_eq(asking(function(s, engine, at_ms)
			return { kept(s, Engines.new(), at_ms), s.hook.capture_buffered_input(engine, A + 1, at_ms), kept(s, engine, at_ms + 1),
				kept(s, engine, at_ms) }
		end), { false, nil, false, true })
	end)

	helpers.it("is refused for a repeat or a release", function()
		for _, value in ipairs({ 2, 0 }) do
			assert_eq(asking(kept, { value = value }), false, "edge " .. value)
		end
	end)

	helpers.it("is refused when the engine's issuer does not know it", function()
		assert_eq(asking(kept, { before = function(s) s.on.issuer.buffered_request_current = function() return false end end }), false)
		assert_eq(asking(kept, { before = function(s) s.on.issuer.capture_input_owner = function() return nil end end }), false, "no owner")
	end)

	helpers.it("is refused when the issuer forgets it while the hook looks", function()
		local asked = 0
		assert_eq(asking(kept, { before = function(s)
			s.on.issuer.buffered_request_current = function() asked = asked + 1; return asked == 1 end
		end }), false)
		assert_eq(asked, 2)
	end)
end)

helpers.describe("buffered press: the event", function()
	helpers.it("must be the keyboard's own", function()
		for field, value in pairs({ origin = "replay", source = "/dev/x", code = A + 1, value = 2 }) do
			assert_eq(asking(function(s, engine, at_ms)
				s.on.reader.event_view = function(base, receipt) local view = base(receipt); view[field] = value; return view end
				return kept(s, engine, at_ms)
			end), false, field)
		end
		assert_eq(asking(function(s, engine, at_ms)
			s.on.reader.event_view = function() return nil end
			return kept(s, engine, at_ms)
		end), false, "no receipt")
	end)

	helpers.it("may be asked for again after a look that failed, but not from inside one", function()
		local inside
		assert_eq(asking(function(s, engine, at_ms)
			s.on.reader.source_current = function(base, ...)
				s.on.reader.source_current = nil
				inside = kept(s, engine, at_ms)
				return false
			end
			return { kept(s, engine, at_ms), kept(s, engine, at_ms) }
		end), { false, true })
		assert_eq(inside, false)
		assert_eq(asking(function(s, engine, at_ms)
			s.on.reader.source_current = function() s.on.reader.source_current = nil; error("the reader failed") end
			return { kept(s, engine, at_ms), kept(s, engine, at_ms) }
		end), { false, true })
	end)
end)

helpers.describe("buffered press: once kept", function()
	helpers.it("is held until the key is up, and current after that", function()
		asking(function(s, engine, at_ms) return s.hook.capture_buffered_input(engine, A, at_ms) end, { after = function(s, token)
			local ask = s.hook.buffered_input_current
			assert_eq({ ask(token, true), ask(token, false), ask(token) }, { true, true, true })
			s.type({ A, 0, 6000 })
			assert_eq({ ask(token, true), ask(token, false), ask(token) }, { false, true, true })
		end })
	end)

	helpers.it("does not keep any device grabbed after the capture", function()
		asking(function(s, engine, at_ms) return kept(s, engine, at_ms) end, { before = function(s)
			s.keyboards, s.pointers = { Dispatch.KEYBOARD, Dispatch.SECOND }, { Dispatch.MOUSE }
		end, start = { onClick = true }, after = function(s, answer)
			assert_eq({ answer, s.slots[Dispatch.MOUSE_SLOT] ~= nil }, { true, true })
			s.hook.stop()
			assert_eq(next(s.slots), nil)
		end })
	end)

	helpers.it("is forgotten with its token", function()
		-- Counted from `held`: a collection may empty the weak table at any press.
		local tokens, held = setmetatable({}, { __mode = "v" }), {}
		local engine = Engines.new({ process = function(engine, code, value, at_ms)
			if value == 1 then
				held[#held + 1] = package.loaded["platform.input.keyboard_hook"].capture_buffered_input(engine, code, at_ms)
				tokens[#held] = held[#held]
			end
			return {}
		end })
		Dispatch.session({ engine = engine }, function(s)
			for at = 1, 5 do s.type({ A, 1, at * 10000 }, { A, 0, at * 10000 + 5000 }) end
			assert_eq(#held, 5, "each press was kept")
			held = nil
			if type(jit) == "table" then jit.flush() end
			collectgarbage(); collectgarbage()
			assert_eq(next(tokens), nil)
		end)
	end)
end)
