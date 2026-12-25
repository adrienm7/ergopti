--- _shared/tests/lua/platform/modifier_custody_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Modifier Custody Ownership Behaviour
--- DESCRIPTION:
--- Pins which edge of which owner reaches the wire, the exact receipt of each
--- settlement, the queue of a release arriving inside a write, and the refusal of
--- everything after a write that was not acknowledged. No native capability here:
--- the forwarding callback is the wire.
--- ==============================================================================

local SHIFT, ALT = 42, 56

--- Which edge of which owner reaches the wire.
local function owner_cases(helpers, controlled, receipt_is)
	helpers.describe("modifier custody: owners of one key", function()
		helpers.it("writes the first down and the last up only", function()
			local broker, rows, wire = controlled()
			local left, right = {}, {}
			receipt_is(broker.edge(left, SHIFT, 1, wire), true, 1, "ownership")
			receipt_is(broker.edge(right, SHIFT, 1, wire), true, 0, "ownership")
			receipt_is(broker.edge(left, SHIFT, 1, wire), true, 0, "duplicate")
			helpers.assert_eq(broker.view(), { down = { SHIFT }, busy = false, debt = false, owners = {
				[left] = { code = SHIFT, state = "held" }, [right] = { code = SHIFT, state = "held" } } })
			receipt_is(broker.edge(left, SHIFT, 0, wire), true, 0, "ownership")
			receipt_is(broker.edge(right, SHIFT, 0, wire), true, 1, "ownership")
			helpers.assert_eq(rows, { { SHIFT, 1 }, { SHIFT, 0 } })
			helpers.assert_eq(broker.view(), { down = {}, busy = false, debt = false, owners = {} })
		end)

		helpers.it("a holder of another key keeps no key down", function()
			local broker, rows, wire = controlled()
			local shift, alt = {}, {}
			broker.edge(shift, SHIFT, 1, wire)
			broker.edge(alt, ALT, 1, wire)
			helpers.assert_eq(broker.view().down, { SHIFT, ALT })
			receipt_is(broker.edge(shift, SHIFT, 0, wire), true, 1, "ownership")
			helpers.assert_eq(broker.view().down, { ALT })
			helpers.assert_eq(rows, { { SHIFT, 1 }, { ALT, 1 }, { SHIFT, 0 } })
		end)

		helpers.it("an unknown release settles without a write, a repeat is forwarded", function()
			local broker, rows, wire = controlled()
			local owner = {}
			receipt_is(broker.edge(owner, SHIFT, 0, wire), true, 0, "unmatched")
			broker.edge(owner, SHIFT, 1, wire)
			receipt_is(broker.edge(owner, SHIFT, 2, wire), true, 1, "ownership")
			helpers.assert_eq(rows, { { SHIFT, 1 }, { SHIFT, 2 } })
			helpers.assert_eq(broker.view().down, { SHIFT }, "a repeat releases nothing")
		end)

		helpers.it("the view is a detached copy", function()
			local broker, _, wire = controlled()
			local owner = {}
			broker.edge(owner, SHIFT, 1, wire)
			local view = broker.view()
			view.owners[owner].state, view.down[1] = "spent", ALT
			helpers.assert_eq(broker.view().owners[owner].state, "held")
			helpers.assert_eq(broker.view().down, { SHIFT })
		end)

		helpers.it("refuses an owner that is no table without any effect", function()
			local broker, rows, wire = controlled()
			receipt_is(broker.edge("left", SHIFT, 1, wire), false, 0, "owner")
			helpers.assert_eq(broker.has_debt(), false)
			helpers.assert_eq(rows, {})
		end)
	end)
end

--- The edges that close the broker.
local function refusal_cases(helpers, controlled, receipt_is)
	helpers.describe("modifier custody: refused edges", function()
		--- Runs one refused edge after Shift is held, then expects a closed broker.
		--- @param disposition string Expected disposition.
		--- @param edge function Receives the broker, the holder and the wire.
		local function closes(disposition, edge)
			local broker, rows, wire = controlled()
			local holder = {}
			broker.edge(holder, SHIFT, 1, wire)
			receipt_is(edge(broker, holder, wire), false, 0, disposition)
			helpers.assert_eq(rows, { { SHIFT, 1 } }, "no write")
			helpers.assert_eq(broker.has_debt(), true)
			receipt_is(broker.edge({}, ALT, 1, wire), false, 0, "busy")
			receipt_is(broker.edge(holder, SHIFT, 0, wire), false, 0, "busy")
			helpers.assert_eq(broker.begin(), nil)
			receipt_is(broker.handoff(SHIFT, "suspended", wire), false, 0, nil)
			helpers.assert_eq(rows, { { SHIFT, 1 } }, "and none after it")
		end

		helpers.it("one owner cannot hold, release or repeat another key", function()
			closes("duplicate", function(broker, holder, wire) return broker.edge(holder, ALT, 1, wire) end)
			closes("refused", function(broker, holder, wire) return broker.edge(holder, ALT, 0, wire) end)
			closes("refused", function(broker, holder, wire) return broker.edge(holder, ALT, 2, wire) end)
		end)

		helpers.it("a repeat without its owner and an unknown value are refused", function()
			closes("refused", function(broker, _, wire) return broker.edge({}, SHIFT, 2, wire) end)
			closes("refused", function(broker, holder, wire) return broker.edge(holder, SHIFT, 3, wire) end)
		end)

		helpers.it("a write without an exact acknowledgement leaves debt", function()
			for _, value in ipairs({ 1, 2, 0 }) do
				for _, answer in ipairs({ function() return false end, function() return 1 end, function() error("lost") end }) do
					local broker, rows, wire, ports = controlled()
					local owner = {}
					if value ~= 1 then broker.edge(owner, SHIFT, 1, wire) end
					local before = broker.view().down
					ports.answer = answer
					receipt_is(broker.edge(owner, SHIFT, value, wire), false, 1, "debt")
					helpers.assert_eq(rows[#rows], { SHIFT, value })
					helpers.assert_eq(broker.has_debt(), true)
					local view = broker.view()
					helpers.assert_eq({ view.busy, view.debt, view.down }, { true, true, before })
					helpers.assert_eq(view.owners[owner], { code = SHIFT, state = "held" }, "the owner is kept")
				end
			end
		end)
	end)
end

--- The queue of a release arriving inside a write.
local function reentry_cases(helpers, controlled, receipt_is)
	helpers.describe("modifier custody: an edge inside a write", function()
		helpers.it("queues the release of an existing holder only", function()
			local broker, rows, wire, ports = controlled()
			local shift, alt = {}, {}
			broker.edge(shift, SHIFT, 1, wire)
			ports.during = function()
				receipt_is(broker.edge(shift, ALT, 0, wire), false, 0, "busy")
				receipt_is(broker.edge(shift, SHIFT, 1, wire), false, 0, "busy")
				receipt_is(broker.edge({}, SHIFT, 0, wire), false, 0, "busy")
				receipt_is(broker.edge(shift, SHIFT, 0, wire), true, 0, "queued-retirement")
				helpers.assert_eq(broker.view().busy, true)
				helpers.assert_eq(broker.view().down, { SHIFT }, "queued, not yet written")
			end
			receipt_is(broker.edge(alt, ALT, 1, wire), true, 1, "ownership")
			helpers.assert_eq(rows, { { SHIFT, 1 }, { ALT, 1 }, { SHIFT, 0 } })
			helpers.assert_eq(broker.view(), { down = { ALT }, busy = false, debt = false,
				owners = { [alt] = { code = ALT, state = "held" } } })
		end)

		helpers.it("settles the queue in arrival order", function()
			local broker, rows, wire, ports = controlled()
			local first, second, third = {}, {}, {}
			broker.edge(first, 30, 1, wire)
			broker.edge(second, 31, 1, wire)
			ports.during = function()
				broker.edge(second, 31, 0, wire)
				broker.edge(first, 30, 0, wire)
			end
			helpers.assert_eq(broker.edge(third, 32, 1, wire).ok, true)
			helpers.assert_eq(rows, { { 30, 1 }, { 31, 1 }, { 32, 1 }, { 31, 0 }, { 30, 0 } })
		end)

		helpers.it("a queued release that fails refuses the edge that carried it", function()
			local broker, rows, wire, ports = controlled()
			local first, second = {}, {}
			broker.edge(first, 30, 1, wire)
			broker.edge(second, 31, 1, wire)
			ports.during = function()
				broker.edge(first, 30, 0, wire)
				broker.edge(second, 31, 0, wire)
			end
			ports.answer = function(_, value) return value == 1 end
			receipt_is(broker.edge({}, 32, 1, wire), false, 1, "ownership")
			helpers.assert_eq(broker.has_debt(), true)
			helpers.assert_eq(rows, { { 30, 1 }, { 31, 1 }, { 32, 1 }, { 30, 0 } }, "the rest of the queue stays unwritten")
		end)
	end)
end

--- The holders lifted and restored.
local function handoff_cases(helpers, controlled, receipt_is)
	helpers.describe("modifier custody: handoff", function()
		helpers.it("lifts every holder of the key and restores them with one write each way", function()
			local broker, rows, wire = controlled()
			local first, second, alt = {}, {}, {}
			broker.edge(first, SHIFT, 1, wire)
			broker.edge(second, SHIFT, 1, wire)
			broker.edge(alt, ALT, 1, wire)
			receipt_is(broker.handoff(SHIFT, "suspended", wire), true, 1, "suspended")
			local view = broker.view()
			helpers.assert_eq(view.down, { ALT })
			helpers.assert_eq({ view.owners[first].state, view.owners[second].state, view.owners[alt].state },
				{ "suspended", "suspended", "held" })
			receipt_is(broker.edge(first, SHIFT, 2, wire), true, 0, "spent-repeat")
			receipt_is(broker.handoff(SHIFT, "restored", wire), true, 1, "restored")
			view = broker.view()
			helpers.assert_eq(view.down, { SHIFT, ALT })
			helpers.assert_eq({ view.owners[first].state, view.owners[second].state, view.owners[alt].state },
				{ "held", "held", "held" })
			helpers.assert_eq(rows, { { SHIFT, 1 }, { ALT, 1 }, { SHIFT, 0 }, { SHIFT, 1 } })
			receipt_is(broker.handoff(SHIFT, "suspended", wire), true, 1, "suspended")
		end)

		helpers.it("the repeat of a lifted holder writes nothing while another holds the key", function()
			local broker, rows, wire = controlled()
			local lifted = {}
			broker.edge(lifted, SHIFT, 1, wire)
			broker.handoff(SHIFT, "suspended", wire)
			broker.edge({}, SHIFT, 1, wire)
			receipt_is(broker.edge(lifted, SHIFT, 2, wire), true, 0, "spent-repeat")
			helpers.assert_eq(rows, { { SHIFT, 1 }, { SHIFT, 0 }, { SHIFT, 1 } })
		end)

		helpers.it("restores nothing for a holder that released meanwhile", function()
			local broker, rows, wire = controlled()
			local first, second = {}, {}
			broker.edge(first, SHIFT, 1, wire)
			broker.edge(second, SHIFT, 1, wire)
			broker.handoff(SHIFT, "suspended", wire)
			receipt_is(broker.edge(first, SHIFT, 0, wire), true, 0, "ownership")
			receipt_is(broker.handoff(SHIFT, "restored", wire), true, 1, "restored")
			helpers.assert_eq(broker.view().owners, { [second] = { code = SHIFT, state = "held" } })
			broker.handoff(SHIFT, "suspended", wire)
			broker.edge(second, SHIFT, 0, wire)
			receipt_is(broker.handoff(SHIFT, "restored", wire), true, 0, "restored")
			helpers.assert_eq(rows, { { SHIFT, 1 }, { SHIFT, 0 }, { SHIFT, 1 }, { SHIFT, 0 } })
			helpers.assert_eq(broker.view(), { down = {}, busy = false, debt = false, owners = {} })
			broker.edge(first, SHIFT, 1, wire)
			receipt_is(broker.handoff(SHIFT, "suspended", wire), true, 1, "suspended")
		end)

		helpers.it("a holder that released and pressed again is no longer the lifted one", function()
			local broker, rows, wire = controlled()
			local owner = {}
			broker.edge(owner, SHIFT, 1, wire)
			broker.handoff(SHIFT, "suspended", wire)
			broker.edge(owner, SHIFT, 0, wire)
			broker.edge(owner, SHIFT, 1, wire)
			broker.edge(owner, SHIFT, 0, wire)
			receipt_is(broker.handoff(SHIFT, "restored", wire), true, 0, "restored")
			helpers.assert_eq(rows, { { SHIFT, 1 }, { SHIFT, 0 }, { SHIFT, 1 }, { SHIFT, 0 } })
		end)
	end)
end

--- The handoffs refused or left unacknowledged.
local function handoff_refusal_cases(helpers, controlled, receipt_is)
	helpers.describe("modifier custody: refused handoff", function()
		helpers.it("refuses a handoff that does not follow the state of the key", function()
			for name, prepare in pairs({
				["suspend a key that is up"] = function(broker, _, wire) return broker.handoff(SHIFT, "suspended", wire) end,
				["restore a key never lifted"] = function(broker, _, wire) return broker.handoff(SHIFT, "restored", wire) end,
				["restore a held key never lifted"] = function(broker, owner, wire)
					broker.edge(owner, SHIFT, 1, wire)
					return broker.handoff(SHIFT, "restored", wire)
				end,
				["suspend twice while another owner holds"] = function(broker, owner, wire)
					broker.edge(owner, SHIFT, 1, wire)
					broker.handoff(SHIFT, "suspended", wire)
					broker.edge({}, SHIFT, 1, wire)
					return broker.handoff(SHIFT, "suspended", wire)
				end,
				["restore under another owner"] = function(broker, owner, wire)
					broker.edge(owner, SHIFT, 1, wire)
					broker.handoff(SHIFT, "suspended", wire)
					broker.edge({}, SHIFT, 1, wire)
					return broker.handoff(SHIFT, "restored", wire)
				end,
			}) do
				local broker, rows, wire = controlled()
				local receipt = prepare(broker, {}, wire)
				helpers.assert_eq({ receipt.ok, receipt.native_writes }, { false, 0 }, name)
				helpers.assert_eq(broker.has_debt(), true, name)
				local count = #rows
				receipt_is(broker.edge({}, ALT, 1, wire), false, 0, "busy")
				helpers.assert_eq(#rows, count, name)
			end
		end)

		helpers.it("refuses an unknown state for a held key", function()
			local broker, rows, wire = controlled()
			broker.edge({}, SHIFT, 1, wire)
			receipt_is(broker.handoff(SHIFT, "lifted", wire), false, 0, "lifted")
			helpers.assert_eq(rows, { { SHIFT, 1 } })
			helpers.assert_eq(broker.has_debt(), true)
		end)

		helpers.it("an unacknowledged handoff changes no owner and leaves debt", function()
			local broker, _, wire, ports = controlled()
			local owner = {}
			broker.edge(owner, SHIFT, 1, wire)
			ports.answer = function() return false end
			receipt_is(broker.handoff(SHIFT, "suspended", wire), false, 0, "suspended")
			helpers.assert_eq(broker.view().owners[owner].state, "held")
			helpers.assert_eq(broker.has_debt(), true)

			broker, _, wire, ports = controlled()
			broker.edge(owner, SHIFT, 1, wire)
			broker.handoff(SHIFT, "suspended", wire)
			ports.answer = function() return false end
			receipt_is(broker.handoff(SHIFT, "restored", wire), false, 0, "restored")
			helpers.assert_eq(broker.view().owners[owner].state, "suspended")
			helpers.assert_eq(broker.has_debt(), true)
		end)

		helpers.it("settles a release queued inside its own write", function()
			local broker, rows, wire, ports = controlled()
			local shift, alt = {}, {}
			broker.edge(shift, SHIFT, 1, wire)
			broker.edge(alt, ALT, 1, wire)
			ports.during = function() broker.edge(alt, ALT, 0, wire) end
			receipt_is(broker.handoff(SHIFT, "suspended", wire), true, 1, "suspended")
			helpers.assert_eq(rows, { { SHIFT, 1 }, { ALT, 1 }, { SHIFT, 0 }, { ALT, 0 } })

			ports.during = function() broker.edge(shift, SHIFT, 0, wire) end
			ports.answer = function(_, value) return value == 1 end
			receipt_is(broker.handoff(SHIFT, "restored", wire), false, 1, "restored")
			helpers.assert_eq(broker.has_debt(), true)
		end)
	end)
end

--- What a broker without capability answers.
local function capability_cases(helpers, controlled)
	helpers.describe("modifier custody: no capability", function()
		helpers.it("proves nothing about the transport", function()
			local broker, _, wire = controlled()
			helpers.assert_eq(broker.output_current(), false)
			helpers.assert_eq(broker.output_retired(), false)
			helpers.assert_eq(broker.retire(), false)
			helpers.assert_eq(broker.edge({}, SHIFT, 1, wire).ok, true, "the recorder seam stays usable")
		end)

		helpers.it("a session reads held keys but has no wire of its own", function()
			local broker, rows, wire = controlled()
			broker.edge({}, SHIFT, 1, wire)
			local session = broker.begin()
			helpers.assert_eq(session.is_open(), true)
			helpers.assert_eq(session.borrow(SHIFT), true)
			helpers.assert_eq(session.borrow(ALT), false)
			helpers.assert_eq(session.finish(), true)
			session = broker.begin()
			helpers.assert_eq(session.emit(ALT, 1), false)
			helpers.assert_eq(broker.has_debt(), true)
			helpers.assert_eq(session.is_open(), false)
			helpers.assert_eq(rows, { { SHIFT, 1 } })
		end)
	end)
end

return function(helpers)
	local Custody = require("platform.input.modifier_custody")

	--- Builds a broker without capability and a wire recording every write.
	--- @return table broker
	--- @return table rows Writes in order, { code, value }.
	--- @return function wire Forwarding callback; wire_ports.during runs inside a write.
	--- @return table ports { during, answer }
	local function controlled()
		local rows, ports = {}, { answer = function() return true end }
		local function wire(code, value)
			rows[#rows + 1] = { code, value }
			if ports.during then
				local during = ports.during
				ports.during = nil
				during()
			end
			return ports.answer(code, value)
		end
		return Custody.new(nil, nil), rows, wire, ports
	end

	--- Asserts one receipt exactly.
	--- @param receipt table Actual receipt.
	--- @param ok boolean
	--- @param writes integer
	--- @param disposition string|nil
	local function receipt_is(receipt, ok, writes, disposition)
		helpers.assert_eq(receipt, { ok = ok, native_writes = writes, disposition = disposition })
	end

	owner_cases(helpers, controlled, receipt_is)
	refusal_cases(helpers, controlled, receipt_is)
	reentry_cases(helpers, controlled, receipt_is)
	handoff_cases(helpers, controlled, receipt_is)
	handoff_refusal_cases(helpers, controlled, receipt_is)
	capability_cases(helpers, controlled)
end
