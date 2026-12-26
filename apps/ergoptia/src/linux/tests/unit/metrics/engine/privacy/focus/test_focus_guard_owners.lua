--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_owners.lua

--- ==============================================================================
--- MODULE: A Destination Retained Across An Injection
--- DESCRIPTION:
--- The owner captured before an expansion is asked again at every step. These
--- cases change one thing under it at a time, with the desktop in each mode.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.privacy.guard_world")
local Timings = require("core.timing.engine.timings")

local TARGET = "atspi::1.7:/a"

--- A joined field over a watcher that answers its cached receipt, as the worker does.
local function joined(options)
	local guard, state = World.new(options)
	state.join()
	return guard, state
end

local function captured(claim)
	local guard, state = joined()
	if claim then guard.blocks_text() end
	local owner = assert(guard.capture_text_owner(nil, claim))
	return guard, state, owner
end

local changes = {
	{ "another field", function(state) state.field.path = "/b" end },
	{ "another bus", function(state) state.field.bus = ":1.9" end },
	{ "another role", function(state) state.field.role = 62 end },
	{ "no field", function(state) state.field = nil end },
	{ "a navigation", function(_, guard) guard.invalidate() end },
	{ "a navigation joined again", function(state, guard) guard.invalidate(); state.join() end },
	{ "a new epoch", function(state) state.epoch = state.epoch + 1 end },
	{ "a stop", function(_, guard) guard.stop() end },
	{ "rules that now protect it", function(state) state.protected = true end },
	{ "rules that fail", function(state) state.judge = function() error("no") end end },
}

helpers.describe("An owner of the joined field", function()
	it("is current with a fresh answer at the output budget, and cached from memory", function()
		local _, state, owner = captured()
		state.barriers = {}
		local pumps = state.pumps
		helpers.assert_eq(owner.cached(), true)
		helpers.assert_eq(#state.barriers, 0)
		helpers.assert_eq(state.pumps, pumps)
		helpers.assert_eq(owner.current(), true)
		helpers.assert_eq(state.barriers[1], Timings.ms("privacy", "atspi_probe_timeout_ms"))
	end)

	it("claims the admitted key's receipt without asking the worker again", function()
		local guard, state = joined()
		guard.blocks_text()
		state.barriers = {}
		helpers.assert_true(guard.capture_text_owner(nil, true) ~= nil)
		helpers.assert_eq(#state.barriers, 0)
		local other, two = joined()
		helpers.assert_nil(other.capture_text_owner(nil, true), "no key was admitted")
		helpers.assert_eq(#two.barriers, 2)
	end)

	it("is given only for the expected target", function()
		local guard = joined()
		helpers.assert_true(guard.capture_text_owner(TARGET) ~= nil)
		helpers.assert_nil(guard.capture_text_owner(TARGET .. "x"))
	end)

	for _, change in ipairs(changes) do
		it("lapses after " .. change[1], function()
			local guard, state, owner = captured()
			change[2](state, guard)
			helpers.assert_eq(owner.cached(), false)
			helpers.assert_eq(owner.current(), false)
		end)
	end

	it("is not current from memory once the detector says secure", function()
		local _, state, owner = captured()
		state.verdict = "secure"
		helpers.assert_eq(owner.cached(), false)
	end)

	for _, port in ipairs({ { "guard", "focused_text_identity" }, { "watch", "barrier" }, { "watch", "pump" },
		{ "watch", "snapshot" }, { "detector", "currentEpoch" }, { "detector", "getVerdict" },
		{ "keystats", "is_context_protected" } }) do
		it("lapses once " .. port[1] .. "." .. port[2] .. " is replaced, and is not given afterwards", function()
			local guard, state, owner = captured()
			local holder = port[1] == "guard" and guard or state[port[1]]
			local original = holder[port[2]]
			holder[port[2]] = function(...) return original(...) end
			helpers.assert_eq(owner.cached(), false)
			helpers.assert_eq(owner.current(), false)
			helpers.assert_nil(guard.capture_field_owner())
		end)
	end

	it("is not given when a port was never there", function()
		for _, name in ipairs({ "getVerdict" }) do
			local guard, state = World.new({ without = { name } })
			state.join()
			helpers.assert_nil(guard.capture_field_owner(), name)
		end
		helpers.assert_nil(World.new({ mode = "watch" }).capture_field_owner())
		helpers.assert_nil(World.new({ mode = "probe" }).capture_field_owner())
		helpers.assert_nil(World.new({ no_detector = true }).capture_field_owner())
	end)
end)

helpers.describe("An owner of the joined field, continued", function()
	it("refuses a receipt that is not the worker's own plain table", function()
		for _, forged in ipairs({
			function(field) return setmetatable({ bus = field.bus, path = field.path, role = field.role }, {}) end,
			function() return "receipt" end,
			function() return nil end,
		}) do
			local guard, state = World.new()
			local current = state.watch.snapshot
			local answer
			state.watch.snapshot = function()
				if answer then return answer(state.field) end
				return current()
			end
			-- The guard captured its ports before the replacement above, so build one over it.
			local rebuilt = require("metrics.engine.focus_guard").new(state.opts)
			guard = rebuilt
			guard.refresh(true)
			state.answer(nil)
			guard.refresh(true)
			local owner = assert(guard.capture_text_owner())
			answer = forged
			helpers.assert_eq(owner.cached(), false)
		end
	end)

	it("lapses when the joined record is rewritten under it", function()
		for _, rewrite in ipairs({
			function(state) return state.requests[1].field end,
		}) do
			local _, state, owner = captured()
			rewrite(state)
			helpers.assert_eq(owner.cached(), true, "the helper's copy is not the guard's record")
		end
	end)

	it("keeps the field while its title changes harmlessly, and judges the title of now", function()
		local _, state, owner = captured()
		state.judge = function(_, title) return title == "Private" end
		state.listener(World.field(), "Notes *")
		helpers.assert_eq(owner.cached(), true)
		state.judge = function(_, title) return title == "Notes *" end
		helpers.assert_eq(owner.cached(), false)
	end)
end)

helpers.describe("An owner in the window mode", function()
	local function window(options)
		options = options or {}
		local policy = { allows = true }
		options.opts = { window_policy = function() return policy.allows end }
		local guard, state = World.new(options)
		state.field, state.authority = nil, "unavailable"
		helpers.assert_eq(select(2, guard.text_automation()), "window")
		return guard, state, policy
	end

	it("is current from the last receipt, waiting on no barrier", function()
		local guard, state = window()
		local owner = assert(guard.capture_text_owner())
		state.barriers = {}
		helpers.assert_eq(owner.cached(), true)
		helpers.assert_eq(owner.current(), true)
		helpers.assert_eq(#state.barriers, 0)
	end)

	it("is not given for an expected field, out of the window mode or once stopped", function()
		local guard = window()
		helpers.assert_nil(guard.capture_text_owner(TARGET))
		guard.stop()
		helpers.assert_nil(guard.capture_text_owner())
		local closed = World.new()
		helpers.assert_nil(closed.capture_text_owner(), "no verdict was asked for yet")
	end)

	local changes = {
		{ "a navigation", function(state, guard) guard.invalidate(); state.now = state.now + 250; guard.text_automation() end },
		{ "a navigation and a lost field", function(state, guard)
			guard.invalidate(); state.listener(nil); state.now = state.now + 250; guard.text_automation()
		end },
		{ "a password field announced", function(state) state.listener(World.field("/pw", World.PASSWORD)) end },
		{ "a field announced", function(state) state.listener(World.field()) end },
		{ "a stop", function(_, guard) guard.stop() end },
		{ "a policy that closes", function(_, _, policy) policy.allows = false end },
		{ "a policy that answers nothing", function(_, _, policy) policy.allows = nil end },
	}
	for _, change in ipairs(changes) do
		it("lapses after " .. change[1], function()
			local guard, state, policy = window()
			local owner = assert(guard.capture_text_owner())
			change[2](state, guard, policy)
			helpers.assert_eq(owner.cached(), false)
			helpers.assert_eq(owner.current(), false)
		end)
	end

	it("is not current once the desktop gives a field verdict", function()
		local guard, state = window()
		local owner = assert(guard.capture_text_owner())
		state.field = World.field()
		state.join()
		helpers.assert_eq(owner.current(), false)
	end)

	it("lapses when the helper is asked again about the field", function()
		local guard, state = World.new({ opts = { window_policy = function() return true end } })
		guard.refresh(true)
		state.answer(1, false)
		guard.refresh(true)
		guard.text_automation()
		local owner = assert(guard.capture_text_owner())
		state.now = state.now + 1000
		guard.refresh(true)
		helpers.assert_eq(#state.requests, 2)
		helpers.assert_eq(owner.cached(), false)
	end)
end)
