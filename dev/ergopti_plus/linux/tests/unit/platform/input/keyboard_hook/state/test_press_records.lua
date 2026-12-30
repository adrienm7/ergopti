--- tests/unit/platform/input/keyboard_hook/state/test_press_records.lua

--- ==============================================================================
--- MODULE: What The Hook Records Of Each Press
--- DESCRIPTION:
--- A hold is told only under the same admission token at both ends of the press,
--- a typing delay is measured from the kernel's own stamp, a role is taken back
--- with its key, and a refused write stops the capture without a stuck key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq

helpers.describe("keyboard hook: admitted holds", function()
	--- Types one key under an admission and counts the holds it reported.
	local function holds(admission)
		local count
		Dispatch.session({ start = { onHoldAdmission = admission } }, function(s)
			s.type({ 30, 1 })
			s.now = s.now + 120
			s.type({ 30, 0 })
			count = #s.holds
			if count > 0 then assert_eq({ s.holds[1][1], s.holds[1][2], s.holds[1][3] }, { 30, 120, Dispatch.KEYBOARD }) end
			assert_eq(s.wire, { "30:1", "30:0" }, "the key is typed whatever the metrics decide")
		end)
		return count
	end

	helpers.it("are told under one unmarked token, the same at both ends", function()
		local token = {}
		assert_eq(holds(function() return token end), 1)
		assert_eq(holds(function() return {} end), 0, "another token at the release")
	end)

	helpers.it("are not told without such a token", function()
		local marked = setmetatable({}, {})
		for name, admission in pairs({ text = function() return "token" end, yes = function() return true end,
			marked = function() return marked end, nothing = function() end,
			failure = function() error(marked, 0) end }) do
			assert_eq(holds(admission), 0, name)
		end
	end)
end)

helpers.describe("keyboard hook: the typing delay", function()
	--- The ages one key edge records.
	local function ages(value, stamp)
		local recorded = {}
		Dispatch.session({}, function(s)
			if value ~= 1 then s.type({ 30, 1, 0 }) end
			s.perf.record_age = function(name, at) recorded[#recorded + 1] = { name, at } end
			s.type({ 30, value, stamp })
		end)
		return recorded
	end

	helpers.it("is measured once per press, from its kernel stamp", function()
		assert_eq(ages(1, 5000), { { "input.latency", 5000 } })
		assert_eq(ages(1, 1), { { "input.latency", 1 } })
		assert_eq(ages(1, 0), {}, "a press the kernel did not stamp")
		assert_eq(ages(2, 6000), {}, "a repeat")
		assert_eq(ages(0, 7000), {}, "a release")
	end)
end)

helpers.describe("keyboard hook: a write the desktop refused", function()
	helpers.it("stops the capture, and names the edge without the key", function()
		Dispatch.session({}, function(s)
			s.refuse = function(code) return code == 30 end
			s.type({ 30, 1 })
			assert_eq(s.hook.isRunning(), false)
			local stop = s.hook.last_stop()
			helpers.assert_contains(stop.detail, "(value=1)")
			helpers.assert_nil(stop.detail:find("code=", 1, true), "a typed key stays out of the diagnostic")
			assert_eq(#s.hook.held_forwarded_keys(), 0, "no key is believed to be down")
		end)
	end)
end)

helpers.describe("keyboard hook: a shortcut key", function()
	helpers.it("keeps its role until its own release", function()
		Dispatch.session({}, function(s)
			s.type({ 29, 1 }, { 29, 1 }, { 97, 1 }, { 29, 0 })
			assert_eq(s.hook.held_modifiers().ctrl, true, "the other Ctrl is still down")
			s.type({ 29, 0 }, { 30, 1 })
			assert_eq(#s.chars, 0, "Ctrl+A types nothing")
			s.type({ 30, 0 }, { 97, 0 }, { 30, 1 })
			assert_eq(s.first(s.chars), { "a" })
		end)
	end)
end)
