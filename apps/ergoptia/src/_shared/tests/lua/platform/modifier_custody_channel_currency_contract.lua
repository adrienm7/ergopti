--- _shared/tests/lua/platform/modifier_custody_channel_currency_contract.lua

--- ==============================================================================
--- MODULE: Modifier Custody Channel Output Proofs
--- DESCRIPTION:
--- Every condition under which the output of a custody channel is no longer
--- proven current, and the acknowledgement of its retirement. Run by the custody
--- channel behaviour contract.
--- ==============================================================================





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- Asserts the output is unproven without the issuer being consulted.
--- @param helpers table Test helpers.
--- @param broker table
--- @param channel table
--- @param message string
local function unproven(helpers, broker, channel, message)
	local consulted = #channel.observations
	helpers.assert_eq(broker.output_current(), false, message)
	helpers.assert_eq(#channel.observations, consulted, message .. ": the issuer is not consulted")
end





-- =================================
-- =================================
-- ======= 2/ Current Output =======
-- =================================
-- =================================

--- The states of custody and the ports a proof requires.
local function currency_conditions(helpers, fixture)
	local Custody = require("platform.input.modifier_custody")
	local SHIFT, ALT, new_channel, open, accept = fixture.SHIFT, fixture.ALT, fixture.new_channel, fixture.open, fixture.accept

	helpers.describe("modifier custody channel: current output", function()
		helpers.it("hands the original observer the exact epoch and sorted roster", function()
			local broker, channel = open()
			helpers.assert_eq(broker.output_current(), true)
			broker.edge({}, ALT, 1, accept)
			broker.edge({}, SHIFT, 1, accept)
			helpers.assert_eq(broker.output_current(), true)
			helpers.assert_eq(channel.observations, { { 0, {} }, { 2, { SHIFT, ALT } } })
		end)

		helpers.it("is unproven while busy, lifted, in debt or retired", function()
			local broker, channel = open()
			local session = broker.begin()
			unproven(helpers, broker, channel, "reserved")
			session.finish()
			helpers.assert_eq(broker.output_current(), true)
			local owner = {}
			broker.edge(owner, SHIFT, 1, accept)
			broker.handoff(SHIFT, "suspended", accept)
			unproven(helpers, broker, channel, "a holder is lifted")
			broker.handoff(SHIFT, "restored", accept)
			helpers.assert_eq(broker.output_current(), true)
			broker.retire()
			unproven(helpers, broker, channel, "retired")

			broker, channel = open()
			channel.epoch = 1
			broker.edge({}, SHIFT, 1, accept)
			channel.epoch = 0
			helpers.assert_eq(broker.has_debt(), true)
			unproven(helpers, broker, channel, "in debt")
		end)

		helpers.it("needs the writer's own original ports", function()
			local broker, channel = open()
			local view, factory = channel.writer.output_view, channel.writer.capture_output_observer
			channel.writer.output_view = function(...) return view(...) end
			unproven(helpers, broker, channel, "another view")
			channel.writer.output_view = view
			channel.writer.capture_output_observer = function(...) return factory(...) end
			unproven(helpers, broker, channel, "another factory")
			channel.writer.capture_output_observer = factory
			helpers.assert_eq(broker.output_current(), true)

			channel = new_channel()
			local inherited = channel.writer.output_view
			channel.writer.output_view = nil
			setmetatable(channel.writer, { __index = { output_view = inherited } })
			unproven(helpers, Custody.new(channel.writer, channel.capability), channel, "an inherited view")
		end)
	end)
end

--- The observers and factories a proof accepts.
local function captured_observers(helpers, fixture)
	local Custody = require("platform.input.modifier_custody")
	local new_channel, accept = fixture.new_channel, fixture.accept

	helpers.describe("modifier custody channel: captured observers", function()
		helpers.it("accepts only the observers the caller captured itself", function()
			local channel = new_channel()
			channel.retired = true
			--- @param observer any
			--- @param retirement any
			--- @return table { output_current, output_retired }
			local function proofs(observer, retirement)
				local broker = Custody.new(channel.writer, channel.capability, observer, retirement)
				return { broker.output_current(), broker.output_retired() }
			end
			helpers.assert_eq(proofs(channel.observer, channel.retirement), { true, true })
			helpers.assert_eq(proofs(nil, nil), { true, true })
			helpers.assert_eq(proofs(accept, channel.retirement), { false, false })
			helpers.assert_eq(proofs(channel.observer, accept), { true, false })
			helpers.assert_eq(proofs(false, false), { false, false })
		end)

		helpers.it("has no proof from a factory that raises, issues nothing or replaces itself", function()
			for name, factory in pairs({
				raises = function() return function() error("refused") end end,
				nothing = function() return function() end end,
				replaced = function(channel)
					return function()
						channel.writer.capture_output_observer = nil
						return channel.observer, channel.retirement
					end
				end,
				absent = function() return "factory" end,
			}) do
				local channel = new_channel()
				channel.retired = true
				local made = factory(channel)
				channel.writer.capture_output_observer = made
				local broker = Custody.new(channel.writer, channel.capability)
				channel.writer.capture_output_observer = made
				helpers.assert_eq({ broker.output_current(), broker.output_retired() }, { false, false }, name)
			end
		end)
	end)
end

--- The output views that prove nothing.
local function refused_views(helpers, fixture)
	local Custody = require("platform.input.modifier_custody")
	local SHIFT, ALT, KEY, new_channel, accept = fixture.SHIFT, fixture.ALT, fixture.KEY, fixture.new_channel, fixture.accept

	helpers.describe("modifier custody channel: refused views", function()
		helpers.it("refuses every view that is not the exact plain roster", function()
			local guarded = setmetatable({ write_epoch = 2, down = { SHIFT, ALT } }, {})
			for name, view in pairs({
				none = false, text = "view", guarded = guarded,
				epoch = { write_epoch = 3, down = { SHIFT, ALT } },
				roster = { write_epoch = 2, down = "none" },
				["guarded roster"] = { write_epoch = 2, down = setmetatable({ SHIFT, ALT }, {}) },
				short = { write_epoch = 2, down = { SHIFT } },
				empty = { write_epoch = 2, down = {} },
				long = { write_epoch = 2, down = { SHIFT, ALT, KEY } },
				order = { write_epoch = 2, down = { ALT, SHIFT } },
				named = { write_epoch = 2, down = { SHIFT, ALT, extra = KEY } },
			}) do
				local channel = new_channel()
				local original, shown = channel.writer.output_view, nil
				channel.writer.output_view = function(capability)
					if shown ~= nil then return shown end
					return original(capability)
				end
				local broker = Custody.new(channel.writer, channel.capability)
				broker.edge({}, ALT, 1, accept)
				broker.edge({}, SHIFT, 1, accept)
				helpers.assert_eq(broker.output_current(), true, name .. ": the control view")
				shown = view
				helpers.assert_eq(broker.output_current(), false, name)
				shown = nil
				helpers.assert_eq(broker.output_current(), true, name .. ": a refusal is not remembered")
			end
		end)

		helpers.it("refuses a view that raises, even with a valid-looking value", function()
			local channel = new_channel()
			local original, raise = channel.writer.output_view, false
			channel.writer.output_view = function(capability)
				local view = original(capability)
				if raise then error(view, 0) end
				return view
			end
			local broker = Custody.new(channel.writer, channel.capability)
			helpers.assert_eq(broker.output_current(), true)
			raise = true
			helpers.assert_eq(broker.output_current(), false)
		end)
	end)
end

--- The observer answers and reentries that prove nothing.
local function refused_observations(helpers, fixture)
	local SHIFT, KEY, open, accept = fixture.SHIFT, fixture.KEY, fixture.open, fixture.accept

	helpers.describe("modifier custody channel: refused observations", function()
		helpers.it("needs an exact true from the observer", function()
			for _, answer in ipairs({ function() return false end, function() return 1 end, function() error(true, 0) end }) do
				local broker, channel = open()
				channel.refuse.observer = answer
				helpers.assert_eq(broker.output_current(), false)
				channel.refuse.observer = nil
				helpers.assert_eq(broker.output_current(), true)
			end
		end)

		helpers.it("refuses an observation during which custody was used", function()
			local owner = {}
			for name, reenter in pairs({
				edge = function(broker) broker.edge(owner, KEY, 0, accept) end,
				refused = function(broker) broker.edge("owner", KEY, 0, accept) end,
				handoff = function(broker, channel)
					channel.refuse.acquire = true
					broker.handoff(SHIFT, "suspended", accept)
				end,
				session = function(broker) broker.begin().finish() end,
				reservation = function(broker) broker.begin() end,
				retire = function(broker) broker.retire() end,
				view = function(_, channel) channel.writer.output_view = accept end,
				factory = function(_, channel) channel.writer.capture_output_observer = accept end,
			}) do
				local broker, channel = open()
				channel.refuse.observer = accept
				channel.on_observe = function()
					channel.on_observe = nil
					reenter(broker, channel)
				end
				helpers.assert_eq(broker.output_current(), false, name)
			end
		end)

		helpers.it("does not observe within its own observation", function()
			local broker, channel = open()
			channel.retired = true
			local inner = {}
			channel.on_observe = function()
				channel.on_observe = nil
				inner = { broker.output_current(), broker.output_retired() }
			end
			helpers.assert_eq(broker.output_current(), true)
			helpers.assert_eq(inner, { false, false })
			channel.on_observe = function()
				channel.on_observe = nil
				inner = { broker.output_current(), broker.output_retired() }
			end
			inner = {}
			helpers.assert_eq(broker.output_retired(), true)
			helpers.assert_eq(inner, { false, false })
			helpers.assert_eq(broker.output_current(), true)
		end)
	end)
end





-- =================================
-- =================================
-- ======= 3/ Retired Output =======
-- =================================
-- =================================

--- The acknowledgement of the retired transport.
local function retired_output(helpers, fixture)
	local KEY, open, accept = fixture.KEY, fixture.open, fixture.accept

	helpers.describe("modifier custody channel: retired output", function()
		helpers.it("repeats the exact acknowledgement of the original issuer", function()
			local broker, channel = open()
			helpers.assert_eq(broker.output_retired(), false)
			broker.retire()
			channel.retired = true
			helpers.assert_eq(broker.output_retired(), true, "still answered after the retirement")
			for _, answer in ipairs({ function() return 1 end, function() return false end, function() error(true, 0) end }) do
				channel.refuse.retirement = answer
				helpers.assert_eq(broker.output_retired(), false)
			end
			channel.refuse.retirement = nil
			helpers.assert_eq(broker.output_retired(), true)
		end)

		helpers.it("refuses an acknowledgement during which custody was used", function()
			local broker, channel = open()
			channel.retired = true
			for _, use in ipairs({ function() broker.edge({}, KEY, 0, accept) end, broker.retire }) do
				channel.on_observe = function()
					channel.on_observe = nil
					use()
				end
				helpers.assert_eq(broker.output_retired(), false)
				helpers.assert_eq(broker.output_retired(), true)
			end
		end)
	end)
end





-- ========================
-- ========================
-- ======= 4/ Entry =======
-- ========================
-- ========================

--- @param helpers table Test helpers.
--- @param fixture table Channel fixture.
return function(helpers, fixture)
	currency_conditions(helpers, fixture)
	captured_observers(helpers, fixture)
	refused_views(helpers, fixture)
	refused_observations(helpers, fixture)
	retired_output(helpers, fixture)
end
