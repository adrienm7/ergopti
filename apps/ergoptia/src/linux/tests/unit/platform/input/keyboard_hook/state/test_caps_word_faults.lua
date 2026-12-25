--- tests/unit/platform/input/keyboard_hook/state/test_caps_word_faults.lua

--- ==============================================================================
--- MODULE: Faults Around The CapsLock Of A CapsWord Session
--- DESCRIPTION:
--- Each step of the lock can be refused: the capture may not take the key, the
--- keymap may not lock on it, the desktop may not get it, and putting the capture
--- back may fail too. The caller learns the first cause, the desktop never gets a
--- key that was not decided, and a lock state that cannot be read is said so.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local REFUSED = "the capture state refused CapsLock"

--- Runs a case over a layout whose CapsLock key locks, unless told otherwise.
--- `caps.refuse_at` makes the nth CapsLock edge from then on fail.
local function with_caps(options, body)
	local caps = { locked = false, locks = options.locks ~= false, edges = 0 }
	Dispatch.session({ before = function(s)
		s.on.layout.caps_locked = function() return caps.locked end
		s.on.layout.process = function(base, code, value)
			if code ~= 58 then return base(code, value) end
			caps.edges = caps.edges + 1
			if caps.edges == caps.refuse_at then return nil, nil, "XKB is gone" end
			if value == 1 and caps.locks then caps.locked = not caps.locked end
			return nil, nil, nil
		end
	end }, function(s)
		caps.edges = 0
		body(s, caps)
	end)
end

--- An emitter that counts its calls and answers as told.
local function emitter(...)
	local answers, calls = { ... }, { count = 0 }
	return function()
		calls.count = calls.count + 1
		local answer = answers[math.min(calls.count, #answers)]
		if type(answer) == "table" then return false, answer end
		return answer
	end, calls
end

local function nothing() end

helpers.describe("keyboard hook: reading the lock state of a keyboard", function()
	helpers.it("feeds the three locks it knows and no other light", function()
		with_caps({}, function(s)
			local asked
			s.on.reader.active_leds = function(_, slot, last) asked = { slot, last }; return { [0] = true, [2] = true, [3] = true } end
			assert_eq(s.hook._seed_caps_lock_for_test(Dispatch.KEYBOARD), true)
			assert_eq(asked, { Dispatch.KEYBOARD_SLOT, 2 })
			assert_eq(s.captures, { "69:1", "69:0", "70:1", "70:0" }, "NumLock then ScrollLock")
		end)
	end)

	helpers.it("says why it could not be read", function()
		with_caps({}, function(s)
			local ok, reason = s.hook._seed_caps_lock_for_test(nil)
			assert_eq({ ok, reason }, { false, "keyboard source is unavailable" })
			s.on.reader.active_leds = function() return nil, "ioctl failed" end
			ok, reason = s.hook._seed_caps_lock_for_test(Dispatch.KEYBOARD)
			assert_eq({ ok, reason, s.logged("warn") }, { false, "ioctl failed", 1 })
		end)
	end)

	helpers.it("fails when the lock of the running session cannot be put back", function()
		with_caps({}, function(s, caps)
			assert_eq(s.hook.lock_caps_for_word(emitter(true), nothing), true)
			caps.locked, caps.edges, caps.refuse_at = false, 0, 1
			local ok, reason = s.hook._seed_caps_lock_for_test(Dispatch.KEYBOARD)
			assert_eq(ok, false)
			helpers.assert_contains(reason, REFUSED)
		end)
	end)
end)

helpers.describe("keyboard hook: a CapsWord lock that cannot be taken", function()
	helpers.it("sends nothing when the capture refuses either edge of the key", function()
		for edge = 1, 2 do
			with_caps({}, function(s, caps)
				local emit, calls = emitter(true)
				caps.refuse_at = edge
				local ok, reason = s.hook.lock_caps_for_word(emit, nothing)
				assert_eq({ ok, calls.count, s.hook.caps_word_lock_held() }, { false, 0, false }, "edge " .. edge)
				helpers.assert_contains(reason, REFUSED .. ": XKB is gone")
			end)
		end
	end)

	helpers.it("sends nothing when a key that locks nothing cannot be undone either", function()
		with_caps({ locks = false }, function(s, caps)
			local emit, calls = emitter(true)
			caps.refuse_at = 3
			local ok, reason = s.hook.lock_caps_for_word(emit, nothing)
			assert_eq({ ok, calls.count, s.hook.caps_word_lock_held() }, { false, 0, false })
			helpers.assert_contains(reason, REFUSED)
		end)
	end)

	helpers.it("keeps the debt of a refused key whose capture could not be put back", function()
		with_caps({}, function(s, caps)
			local emit = emitter({ kind = "refused" })
			caps.refuse_at = 3
			local ok, reason = s.hook.lock_caps_for_word(emit, nothing)
			assert_eq({ ok, s.hook.caps_word_lock_held() }, { false, true })
			helpers.assert_contains(reason, REFUSED)
		end)
	end)
end)

helpers.describe("keyboard hook: a CapsWord lock that cannot be released", function()
	helpers.it("asks nothing of the capture when it no longer shows the lock", function()
		with_caps({}, function(s, caps)
			local emit, calls = emitter(true)
			s.hook.lock_caps_for_word(emit, nothing)
			caps.locked, caps.edges = false, 0
			assert_eq(s.hook.release_caps_word_lock(), false)
			assert_eq({ caps.edges, calls.count, s.logged("error") }, { 0, 1, 1 }, "nothing was toggled, and it was said once")
		end)
	end)

	helpers.it("asks nothing of the capture from inside its own release", function()
		with_caps({}, function(s, caps)
			local edges
			local calls = 0
			s.hook.lock_caps_for_word(function()
				calls = calls + 1
				if calls == 2 then
					local before = caps.edges
					assert_eq(s.hook.release_caps_word_lock(), false)
					edges = caps.edges - before
				end
				return true
			end, nothing)
			assert_eq(s.hook.release_caps_word_lock(), true)
			assert_eq({ edges, s.logged("error") }, { 0, 0 }, "a release under way is not started again")
		end)
	end)

	helpers.it("reports a session that failed to hear of its loss", function()
		for _, case in ipairs({ { function() error("session gone") end, 1 }, { nothing, 0 } }) do
			with_caps({}, function(s)
				s.hook.lock_caps_for_word(emitter(true), case[1])
				s.type({ 58, 1 })
				assert_eq({ s.hook.caps_word_lock_held(), s.logged("error") }, { false, case[2] })
			end)
		end
	end)
end)

helpers.describe("keyboard hook: XKB answers that fail", function()
	helpers.it("are said once, and once again when XKB answers", function()
		Dispatch.session({ before = function(s)
			s.on.layout.modifier_role = function(base, code)
				if s.failing then return nil, "no keymap" end
				return base(code)
			end
		end }, function(s)
			s.failing = true
			s.type({ 42, 1 }, { 30, 1 }, { 30, 0 }, { 42, 0 })
			assert_eq({ s.logged("error"), s.wire }, { 1, { "42:1", "30:1", "30:0", "42:0" } })
			assert_eq(s.hook.held_shift_side(), nil, "the usual role was taken back with its key")
			s.failing = false
			s.logs = {}
			s.type({ 30, 1 }, { 30, 0 }, { 31, 1 })
			assert_eq({ s.logged("info"), s.logged("error") }, { 1, 0 })
		end)
	end)
end)

helpers.describe("keyboard hook: a word locked while the hand holds CapsLock", function()
	helpers.it("outlives the release of that key and ends on its next press", function()
		with_caps({}, function(s, caps)
			local lost = {}
			s.type({ 58, 1 })
			caps.locked = false
			assert_eq(s.hook.lock_caps_for_word(emitter(true), function(reason) lost[#lost + 1] = reason end), true)
			s.type({ 58, 0 })
			assert_eq({ s.hook.caps_word_lock_held(), lost }, { true, {} })
			s.type({ 58, 1 })
			assert_eq({ s.hook.caps_word_lock_held(), lost }, { false, { "CapsLock pressed" } })
		end)
	end)
end)
