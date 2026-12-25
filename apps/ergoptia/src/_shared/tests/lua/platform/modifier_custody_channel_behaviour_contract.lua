--- _shared/tests/lua/platform/modifier_custody_channel_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Modifier Custody Channel Behaviour
--- DESCRIPTION:
--- Drives custody over an in-memory output channel that keeps the reservation,
--- roster and write epoch rules of the Linux uinput writer. Pins the admission
--- of the channel and of each reservation, then runs the contracts of the
--- synthetic session and of the output proofs.
--- ==============================================================================





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

--- The first view and the observers a channel is admitted with.
local function admission(helpers, fixture)
	local Custody = require("platform.input.modifier_custody")
	local SHIFT, new_channel, open = fixture.SHIFT, fixture.new_channel, fixture.open

	helpers.describe("modifier custody channel: admission", function()
		helpers.it("admits an idle channel at any epoch and refuses every other first view", function()
			for _, case in ipairs({
				{ true, { down = {}, write_epoch = 0 } }, { true, { down = {}, write_epoch = 7 } },
				{ false, nil }, { false, "view" }, { false, { write_epoch = 0 } }, { false, { down = "none", write_epoch = 0 } },
				{ false, { down = { SHIFT }, write_epoch = 0 } }, { false, { down = {} } },
				{ false, { down = {}, write_epoch = "0" } }, { false, { down = {}, write_epoch = -1 } },
				{ false, { down = {}, write_epoch = 0.5 } },
			}) do
				local broker = Custody.new({ output_view = function() return case[2] end }, {})
				helpers.assert_eq(broker ~= nil, case[1], helpers.inspect(case[2]))
			end
		end)

		helpers.it("asks the view of the issued capability and refuses one that raises", function()
			local capability, asked = {}, nil
			Custody.new({ output_view = function(given) asked = given; return { down = {}, write_epoch = 0 } end }, capability)
			helpers.assert_eq(rawequal(asked, capability), true)
			-- Even a raised value that looks like an idle view is a failure.
			helpers.assert_eq(Custody.new({ output_view = function() error({ down = {}, write_epoch = 0 }, 0) end }, {}), nil)
		end)

		helpers.it("refuses a capability without a writer that answers views", function()
			helpers.assert_eq(Custody.new(nil, {}), nil)
			helpers.assert_eq(Custody.new("writer", {}), nil)
			helpers.assert_eq(Custody.new({}, {}), nil)
			helpers.assert_eq(Custody.new({ output_view = "view" }, {}), nil)
		end)

		helpers.it("captures its observers for the capability and the output getter", function()
			local _, channel = open()
			helpers.assert_eq(rawequal(channel.captured[1], channel.capability), true)
			helpers.assert_eq(channel.captured[2], channel.writer.capture_output)
			channel = new_channel()
			Custody.new(channel.writer, nil)
			helpers.assert_eq(channel.captured, nil, "nothing is captured without a capability")
		end)
	end)
end





-- ===============================
-- ===============================
-- ======= 2/ Reservations =======
-- ===============================
-- ===============================

--- The reservation each edge takes, and the debt of a disturbed channel.
local function reservation(helpers, fixture)
	local SHIFT, ALT, open, accept, writes = fixture.SHIFT, fixture.ALT, fixture.open, fixture.accept, fixture.writes

	helpers.describe("modifier custody channel: reservation", function()
		helpers.it("each edge reserves, writes through the forwarding callback and commits", function()
			local broker, channel = open()
			local owner, forwarded = {}, {}
			local function forward(code, value) forwarded[#forwarded + 1] = { code, value }; return true end
			helpers.assert_eq(broker.edge(owner, SHIFT, 1, forward), { ok = true, native_writes = 1, disposition = "ownership" })
			helpers.assert_eq(broker.edge(owner, SHIFT, 0, forward).ok, true)
			helpers.assert_eq(forwarded, { { SHIFT, 1 }, { SHIFT, 0 } })
			helpers.assert_eq(writes(channel), { { SHIFT, 1 }, { SHIFT, 0 } })
			helpers.assert_eq(channel.writer.transaction_current(channel.token), false, "the reservation is released")
			helpers.assert_eq(broker.view(), { down = {}, busy = false, debt = false, owners = {} })
		end)

		helpers.it("without a callback the channel writes the edge itself", function()
			local broker, channel = open()
			helpers.assert_eq(broker.edge({}, SHIFT, 1).ok, true)
			helpers.assert_eq(writes(channel), { { SHIFT, 1 } })
		end)

		helpers.it("a refused reservation is no debt: the next edge passes", function()
			local broker, channel = open()
			channel.refuse.acquire = true
			helpers.assert_eq(broker.edge({}, SHIFT, 1, accept), { ok = false, native_writes = 0, disposition = "currency" })
			helpers.assert_eq({ broker.has_debt(), broker.view().busy }, { false, false })
			channel.refuse.acquire = nil
			helpers.assert_eq(broker.edge({}, SHIFT, 1, accept).ok, true)
		end)

		helpers.it("a channel written, changed or closed behind it is debt for good", function()
			for name, disturb in pairs({
				["a foreign key"] = function(channel) channel.foreign(ALT) end,
				["a foreign write that left the roster"] = function(channel) channel.epoch = channel.epoch + 1 end,
				["a roster that lost a key"] = function(channel) channel.down[SHIFT] = nil end,
				["a roster holding another key"] = function(channel) channel.down = { [ALT] = true } end,
				["no view"] = function(channel) channel.refuse.output_view = true end,
			}) do
				local broker, channel = open()
				local owner = {}
				broker.edge(owner, SHIFT, 1, accept)
				local down, epoch = channel.down, channel.epoch
				channel.down = { [SHIFT] = true }
				disturb(channel)
				helpers.assert_eq(broker.edge(owner, SHIFT, 0, accept),
					{ ok = false, native_writes = 0, disposition = "currency" }, name)
				helpers.assert_eq(broker.has_debt(), true, name)
				channel.down, channel.epoch, channel.refuse.output_view = down, epoch, nil
				helpers.assert_eq(broker.edge(owner, SHIFT, 0, accept).ok, false, name .. ": debt is never forgiven")
				helpers.assert_eq(writes(channel), { { SHIFT, 1 } }, name)
			end
		end)
	end)
end

--- The commit that closes an edge and the retirement of the exact transport.
local function commit_and_retirement(helpers, fixture)
	local SHIFT, ALT, open, accept = fixture.SHIFT, fixture.ALT, fixture.open, fixture.accept

	helpers.describe("modifier custody channel: commit and retirement", function()
		helpers.it("an edge the channel does not commit is refused after its write", function()
			for name, prepare in pairs({
				commit = function(channel) channel.refuse.commit = true end,
				view = function(channel) channel.refuse.transaction_view = true end,
				roster = function(channel)
					channel.writer.commit_transaction = accept
					channel.during = function() channel.down[ALT] = true end
				end,
			}) do
				local broker, channel = open()
				prepare(channel)
				helpers.assert_eq(broker.edge({}, SHIFT, 1, accept), { ok = false, native_writes = 1, disposition = "ownership" }, name)
				helpers.assert_eq(broker.has_debt(), true, name)
				helpers.assert_eq(broker.view().busy, true, name)
			end
		end)

		helpers.it("retires the reservation while one is open, else the channel", function()
			local broker, channel = open()
			broker.edge({}, SHIFT, 1, accept)
			helpers.assert_eq(broker.retire(), true)
			helpers.assert_eq(#channel.log, 2)
			helpers.assert_eq(channel.log[2][1], "close")
			helpers.assert_eq(rawequal(channel.log[2][2], channel.capability), true)

			broker, channel = open()
			broker.begin()
			helpers.assert_eq(broker.retire(), true)
			helpers.assert_eq(#channel.log, 1)
			helpers.assert_eq(channel.log[1][1], "retire")
			helpers.assert_eq(rawequal(channel.log[1][2], channel.token), true)
		end)

		helpers.it("only an exact acknowledgement retires", function()
			local broker, channel = open()
			channel.refuse.close, channel.refuse.retire = 1, 1
			helpers.assert_eq(broker.retire(), false)
			broker.begin()
			helpers.assert_eq(broker.retire(), false)
		end)
	end)
end





-- ========================
-- ========================
-- ======= 3/ Entry =======
-- ========================
-- ========================

return function(helpers)
	local fixture = require("tests.lua.platform.modifier_custody_channel_fixture")

	admission(helpers, fixture)
	reservation(helpers, fixture)
	commit_and_retirement(helpers, fixture)
	require("tests.lua.platform.modifier_custody_channel_session_contract")(helpers, fixture)
	require("tests.lua.platform.modifier_custody_channel_currency_contract")(helpers, fixture)
end
