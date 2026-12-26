--- tests/unit/layouts/adapters/xkb_capture/test_xkb_receiving_commits.lua

--- ==============================================================================
--- MODULE: XKB Receiving Number Row Commit Tests
--- DESCRIPTION:
--- What the capture records once the driver has typed a planned number-row key: the
--- key transition, the Compose sequence it joins, and the text it produced.
---
--- FEATURES & RATIONALE:
--- 1. A planned dead key joins Compose like a typed one: the next digit composes.
--- 2. A press the driver did not emit changes neither Compose nor the key state.
--- 3. An owner lost inside any native call ends the commit as a refusal.
--- ==============================================================================

-- LuaJIT alone has ffi, which this file needs to reach libxkbcommon.
if not pcall(require, "ffi") then return true end

package.loaded["tests.support.layouts.adapters.xkb_receiving_fixture"] = nil
local Receiving = require("tests.support.layouts.adapters.xkb_receiving_fixture")
local Native, helpers, codes = Receiving.Native, Receiving.helpers, Receiving.codes

local Keysym = require("platform.input.keysym")

--- Plans one key and returns its token and observed action.
local function planned(ports, mode, position)
	local plan = assert(ports.prepare(codes(), mode, position, false))
	return plan, assert(ports.observe(plan, false))
end

--- Plans and commits one emitted press.
local function commit(ports, mode, position)
	local plan, action = planned(ports, mode, position)
	return ports.commit(plan, action, action.code, 1, true)
end

--- A chord receipt: it ends with the physical moment it was read at.
local function moment(capture)
	local receipt = assert(capture.chord_sources({ { code = 36, mods = {} } }))
	return function() return capture.chord_source_current(receipt) end
end





-- =========================================
-- =========================================
-- ======= 1/ Committing a press ===========
-- =========================================
-- =========================================

local function committing()
	helpers.it("records an emitted press and returns its text and identity", function()
		Receiving.with_ports(function(ports, state, capture)
			local plan, action = planned(ports, "digits", 1)
			local still = moment(capture)
			helpers.assert_eq({ ports.commit(plan, action, 2, 1, true) }, { true, "1", "1" })
			helpers.assert_eq(state.updates, { { 10, 1 } })
			helpers.assert_eq(still(), false, "a press is a new physical moment")
			helpers.assert_eq({ ports.commit(plan, action, 2, 2, true) }, { true, "1", "1" })
			helpers.assert_eq(state.updates, { { 10, 1 } }, "a repeat presses nothing again")
		end)
	end)

	helpers.it("returns the identity alone for a press that was not emitted", function()
		Receiving.with_ports(function(ports, state)
			local plan, action = planned(ports, "digits", 1)
			local ok, text, identity = ports.commit(plan, action, 2, 1, false)
			helpers.assert_eq(ok, true)
			helpers.assert_nil(text)
			helpers.assert_eq(identity, "1")
			helpers.assert_eq(state.updates, {})
		end)
	end)

	helpers.it("composes a planned dead key with the digit after it, once", function()
		Receiving.with_ports(function(ports, _, capture)
			local ok, text, identity = commit(ports, "symbols", 6)
			helpers.assert_eq(ok, true)
			helpers.assert_nil(text)
			helpers.assert_nil(identity)
			local _, _, _, _, mark = capture.process(42, 1)
			helpers.assert_eq(mark.pending, { 0xfe52 }, "a withdrawn press restores the dead key")
			helpers.assert_eq({ commit(ports, "digits", 1) }, { true, "¹", "1" })
			helpers.assert_eq({ commit(ports, "digits", 1) }, { true, "1", "1" })
		end)
	end)
end

helpers.describe("xkb_capture receiving: committing", committing)

local function composing()
	helpers.it("types nothing for a digit inside a longer sequence", function()
		Receiving.with_ports(function(ports, _, capture)
			capture.process(Native.CODE.latch, 1)
			local ok, text, identity = commit(ports, "digits", 1)
			helpers.assert_eq(ok, true)
			helpers.assert_nil(text)
			helpers.assert_eq(identity, "1")
			helpers.assert_eq({ commit(ports, "digits", 2) }, { true, "½", "2" })
		end, { extra = " replace key <FK02> {[Multi_key]};" })
	end)

	helpers.it("types no text for a dead key whose sequence is cancelled", function()
		Receiving.with_ports(function(ports, state)
			local plan, action = planned(ports, "symbols", 6)
			local resets = 0
			state.override.xkb_compose_state_get_status = function() return 3 end
			state.override.xkb_compose_state_reset = function(real, native)
				resets = resets + 1
				return real.xkb_compose_state_reset(native)
			end
			local ok, text = ports.commit(plan, action, 7, 1, true)
			helpers.assert_eq(ok, true)
			helpers.assert_nil(text)
			helpers.assert_eq(resets, 1, "the sequence is forgotten")
		end)
	end)

	helpers.it("never returns to an earlier physical moment", function()
		for _, step in ipairs({
			function(ports) commit(ports, "digits", 1) end,
			function(ports) ports.release(2) end,
			function(ports) ports.suppress(planned(ports, "digits", 1), 2) end,
		}) do
			Receiving.with_ports(function(ports, _, capture)
				local still = moment(capture)
				step(ports)
				capture.process(42, 0)
				helpers.assert_eq(still(), false)
			end)
		end
	end)

	helpers.it("types the symbol that cannot compose and forgets the dead key", function()
		Receiving.with_ports(function(ports)
			commit(ports, "symbols", 6)
			helpers.assert_eq({ commit(ports, "symbols", 1) }, { true, "!", "!" })
			helpers.assert_eq({ commit(ports, "digits", 1) }, { true, "1", "1" })
		end)
	end)

	helpers.it("releases a committed key", function()
		Receiving.with_ports(function(ports, state, capture)
			local still = moment(capture)
			helpers.assert_eq(ports.release(2), true)
			helpers.assert_eq(state.updates, { { 10, 0 } })
			helpers.assert_eq(still(), false)
			package.loaded[Native.PROBE] = {}
			helpers.assert_eq(ports.release(2), false)
			helpers.assert_eq(#state.updates, 1)
		end)
	end)
end

helpers.describe("xkb_capture receiving: composing", composing)





-- =========================================
-- =========================================
-- ======= 2/ Refused commits ==============
-- =========================================
-- =========================================

local REFUSED = {
	["a foreign plan"] = function(c) c.plan = {} end,
	["no action"] = function(c) c.action = nil end,
	["an action without a symbol"] = function(c) c.action = { code = 2 } end,
	["another symbol"] = function(c) c.action.native_action.keysym = 0x32 end,
	["another dead flag"] = function(c) c.action.native_action.dead = true end,
	["another key"] = function(c) c.code = 3 end,
	["a release"] = function(c) c.value = 0 end,
	["an unknown value"] = function(c) c.value = 3 end,
	["an unknown emission"] = function(c) c.emitted = nil end,
	["a device that moved"] = function(_, state) state.scope.device = 8 end,
	["an ended device"] = function() package.loaded[Native.PROBE] = {} end,
}

-- The native calls of a commit after which the owner may be gone.
local NATIVE_CALLS = { "xkb_compose_state_feed", "xkb_compose_state_get_status", "xkb_compose_state_get_utf8",
	"xkb_compose_state_reset", "xkb_state_update_key", "from_id" }

--- Counts the native calls of a commit, losing the probe inside one of them.
local function lose_and_count(state, lost)
	local order = {}
	local function reached(name)
		order[#order + 1] = name
		if name == lost then package.loaded[Native.PROBE] = {} end
	end
	for index = 1, 4 do
		local name = NATIVE_CALLS[index]
		state.override[name] = function(real, ...)
			if order[#order] ~= name then reached(name) end
			return real[name](...)
		end
	end
	state.on_update = function() reached("xkb_state_update_key") end
	return order, function() reached("from_id") end
end

--- Loses the probe inside the next call of one native function.
local function lose_inside(state, name)
	local function lose() package.loaded[Native.PROBE] = {} end
	if name == "xkb_state_update_key" then
		state.on_update = lose -- Detached states are updated earlier, to read the row.
		return
	end
	state.override[name] = function(real, ...)
		lose()
		return real[name](...)
	end
end

local function refusing()
	for what, spoil in pairs(REFUSED) do
		helpers.it("records nothing for " .. what, function()
			Receiving.with_ports(function(ports, state, capture)
				local call = { value = 1, emitted = true, code = 2 }
				call.plan, call.action = planned(ports, "digits", 1)
				local fed = 0
				state.override.xkb_compose_state_feed = function(real, ...)
					fed = fed + 1
					return real.xkb_compose_state_feed(...)
				end
				local still = moment(capture)
				spoil(call, state)
				local answer = { ports.commit(call.plan, call.action, call.code, call.value, call.emitted) }
				helpers.assert_eq(answer, { false })
				helpers.assert_eq({ fed, #state.updates }, { 0, 0 })
				helpers.assert_eq(still(), true, "no physical moment passed")
			end)
		end)
	end

	for index, name in ipairs(NATIVE_CALLS) do
		helpers.it("calls nothing after its owner is lost inside " .. name, function()
			Receiving.with_ports(function(ports, state)
				commit(ports, "symbols", 6)
				local plan, action = planned(ports, "digits", 1)
				local order, identified = lose_and_count(state, name)
				local from_id = Keysym.from_id
				Keysym.from_id = function(...)
					-- Reading the row asks for texts too, before Compose is fed.
					if #order > 0 then identified() end
					return from_id(...)
				end
				local called, committed = pcall(ports.commit, plan, action, 2, 1, true)
				Keysym.from_id = from_id
				helpers.assert_eq({ called, committed }, { true, false })
				local expected = {}
				for step = 1, index do expected[step] = NATIVE_CALLS[step] end
				helpers.assert_eq(order, expected)
			end)
		end)
	end

	helpers.it("refuses a Compose status the library does not define", function()
		Receiving.with_ports(function(ports, state)
			local plan, action = planned(ports, "digits", 1)
			state.override.xkb_compose_state_get_status = function() return 4 end
			helpers.assert_eq({ ports.commit(plan, action, 2, 1, true) }, { false })
			helpers.assert_eq(state.updates, {})
		end)
	end)
end

helpers.describe("xkb_capture receiving: refused commits", refusing)





-- =========================================
-- =========================================
-- ======= 3/ Previews and skips ===========
-- =========================================
-- =========================================

local function previewing()
	helpers.it("previews the text of a plan without feeding Compose", function()
		Receiving.with_ports(function(ports, state)
			local digit = planned(ports, "digits", 1)
			local dead = planned(ports, "symbols", 6)
			helpers.assert_eq(ports.preview(digit), { text = "1", identity = "1" })
			helpers.assert_eq(ports.preview(dead), {}, "a dead key has no text of its own")
			helpers.assert_eq({ commit(ports, "digits", 1) }, { true, "1", "1" }, "the preview armed nothing")
			commit(ports, "symbols", 6)
			helpers.assert_eq(ports.preview(digit), { identity = "1" }, "no guess inside a sequence")
			state.scope.device = 8
			helpers.assert_nil(ports.preview(digit))
			helpers.assert_nil(ports.preview({}))
		end)
	end)

	helpers.it("previews no text for a symbol that types none", function()
		Receiving.with_ports(function(ports, state)
			state.scope.depressed = 1
			local plan = ports.prepare(Receiving.codes(), "digits", 8, true)
			helpers.assert_true(plan ~= nil)
			helpers.assert_nil(assert(ports.preview(plan)).text)
		end, { extra = " replace key <AE08> {[8, F13], [8, F13]};" })
	end)

	helpers.it("previews nothing once its owner is lost", function()
		Receiving.with_ports(function(ports, state)
			local plan = planned(ports, "digits", 1)
			lose_inside(state, "xkb_compose_state_get_status")
			helpers.assert_nil(ports.preview(plan))
			helpers.assert_nil(ports.preview(plan))
		end)
	end)

	helpers.it("does not ask Compose for a preview whose owner is lost", function()
		Receiving.with_ports(function(ports, state)
			local plan = planned(ports, "digits", 1)
			local asked, looked_up = 0, 0
			state.override.xkb_compose_state_get_status = function(real, native)
				asked = asked + 1
				return real.xkb_compose_state_get_status(native)
			end
			local from_id = Keysym.from_id
			Keysym.from_id = function(...)
				looked_up = looked_up + 1
				-- Forty texts read the row; the next one identifies the key.
				if looked_up == 41 then package.loaded[Native.PROBE] = {} end
				return from_id(...)
			end
			local called, preview = pcall(ports.preview, plan)
			Keysym.from_id = from_id
			helpers.assert_eq({ called, looked_up, asked }, { true, 41, 0 })
			helpers.assert_nil(preview)
		end)
	end)

	helpers.it("records a suppressed press and ends its plan", function()
		Receiving.with_ports(function(ports, state, capture)
			local plan = planned(ports, "digits", 1)
			local still = moment(capture)
			helpers.assert_eq(ports.suppress(plan, 2), true)
			helpers.assert_eq(state.updates, { { 10, 1 } })
			helpers.assert_eq(still(), false)
			helpers.assert_nil(ports.desired(plan))
			helpers.assert_eq(ports.suppress(plan, 2), false)
			helpers.assert_eq(#state.updates, 1)
			local lost = planned(ports, "digits", 2)
			state.on_update = function() package.loaded[Native.PROBE] = {} end
			helpers.assert_eq(ports.suppress(lost, 3), false)
		end)
	end)
end

helpers.describe("xkb_capture receiving: preview and suppression", previewing)
