--- tests/unit/platform/input/keyboard_hook/dispatch/test_consumed_press_ends.lua

--- ==============================================================================
--- MODULE: How A Consumed Press Goes On And Ends
--- DESCRIPTION:
--- A consumer may take a key press, hold another key in its place, hear its
--- repeats and its release. These tests read what it hears when the capture ends
--- meanwhile, when the wire or the layout refuses, and on the next press of the
--- same key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local A, E = 30, 18

--- Runs `body(session, heard)` with A consumed; `heard` lists what the consumer
--- was told, `receipt(heard)` builds its answer to one press.
local function consuming(receipt, body)
	local heard = {}
	Dispatch.session({ start = { onConsume = function(detail)
		if detail.code ~= A then return nil end
		return receipt(heard)
	end } }, function(s) body(s, heard) end)
	return heard
end

--- A consumer's complete answer; `hold` is the key it holds in the press's place.
local function answer(heard, hold)
	return { consume = true, hold_code = hold,
		repeat_callback = function() heard[#heard + 1] = "repeat"; return true end,
		release_callback = function() heard[#heard + 1] = "release" end,
		after_hold = hold and function() heard[#heard + 1] = "held" end or nil }
end

helpers.describe("consumed press: with a key held in its place", function()
	helpers.it("tells the hold, each repeat and one release", function()
		local heard = consuming(function(heard) return answer(heard, E) end, function(s)
			s.type({ A, 1 }, { A, 2 }, { A, 0 })
			assert_eq(s.wire, { "18:1", "18:2", "18:0" })
		end)
		assert_eq(heard, { "held", "repeat", "release" })
	end)

	helpers.it("tells nothing more once the capture ended or restarted while the held key was written", function()
		for _, restarted in ipairs({ false, true }) do
			for value, told in pairs({ [1] = {}, [2] = { "held" }, [0] = { "held" } }) do
				local heard = consuming(function(heard) return answer(heard, E) end, function(s)
					if value ~= 1 then s.type({ A, 1 }) end
					s.on.emit = function(base, code, edge)
						local written = base(code, edge)
						if code == E and edge == value then
							s.on.emit = nil
							s.hook.stop()
							if restarted then s.hook.start(s.start) end
						end
						return written
					end
					s.type({ A, value })
					assert_eq(s.hook.isRunning(), restarted)
				end)
				assert_eq(heard, told, "edge " .. value .. ", restarted " .. tostring(restarted))
			end
		end
	end)

	helpers.it("tells no repeat of a held key that another key's release lifted", function()
		local heard = consuming(function(heard) return answer(heard, E) end, function(s)
			s.type({ A, 1 }, { E, 1 }, { E, 0 }, { A, 2 }, { A, 0 })
			assert_eq(s.wire, { "18:1", "18:0" })
		end)
		assert_eq(heard, { "held", "release" })
	end)

	helpers.it("tells the repeats of the next press that holds nothing", function()
		local hold = E
		local heard = consuming(function(heard) return answer(heard, hold) end, function(s)
			s.type({ A, 1 }, { A, 0 })
			hold = nil
			s.type({ A, 1 }, { A, 2 }, { A, 0 })
			assert_eq(s.wire, { "18:1", "18:0" })
		end)
		assert_eq(heard, { "held", "release", "repeat", "release" })
	end)
end)

helpers.describe("consumed press: a layout that keeps the key in its Compose sequence", function()
	helpers.it("tells no repeat of the press, and keeps the whole press from the application", function()
		for _, refused in ipairs({ 1, 2 }) do
			local heard = consuming(function(heard) return answer(heard) end, function(s)
				s.on.layout.process = function(base, code, value)
					local text, identity = base(code, value)
					return text, identity, nil, nil, { code = code }
				end
				if refused == 2 then s.type({ A, 1 }) end
				s.on.layout.restore_compose = function() return false end
				s.type({ A, refused })
				s.on.layout.restore_compose = nil
				s.type({ A, 2 }, { A, 0 })
				assert_eq({ s.wire, s.first(s.chars), s.hook.isRunning() }, { {}, {}, true }, "refused at edge " .. refused)
			end)
			assert_eq(heard, { "release" }, "refused at edge " .. refused)
		end
	end)
end)

helpers.describe("consumed press: a capture that ends while its release is measured", function()
	helpers.it("tells the consumer no release", function()
		local heard = {}
		local session
		Dispatch.session({ start = { onConsume = function() return answer(heard) end, onHold = function() session.hook.stop() end } }, function(s)
			session = s
			s.type({ A, 1 }, { A, 0 })
			assert_eq({ s.wire, s.hook.isRunning() }, { {}, false })
		end)
		assert_eq(heard, {})
	end)
end)

helpers.describe("control key held on two keyboards", function()
	helpers.it("is told once, as the application sees it", function()
		for code, told in pairs({ [14] = "keys", [28] = "chars" }) do
			Dispatch.session({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
				s.type({ code, 1 })
				s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, code, 1 })
				s.hook.pump()
				assert_eq({ s.wire, #s[told] }, { { code .. ":1" }, 1 }, "key " .. code)
			end)
		end
	end)
end)
