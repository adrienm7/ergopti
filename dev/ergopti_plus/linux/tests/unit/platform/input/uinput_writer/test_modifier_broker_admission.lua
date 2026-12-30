--- tests/unit/platform/input/uinput_writer/test_modifier_broker_admission.lua

--- ==============================================================================
--- MODULE: Modifier Broker Admission
--- DESCRIPTION:
--- What the broker hands to the shared custody owner, and what it refuses to: a
--- channel is attached once, with the very ports it had when it was captured, and
--- an input proof is passed on only when the channel's own issuer gave it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")

local CUSTODY = "platform.input.modifier_custody"
local PORTS = { "capture_output", "output_view", "acquire_transaction", "transaction_view", "transaction_current",
	"transaction_emit", "dispatch_transaction", "commit_transaction", "retire_transaction", "close_owned" }
local BROKER_PORTS = { "view", "has_debt", "output_current", "output_retired", "retire" }

--- A replacement for any port.
local function impostor() end

--- Loads a private Broker over a custody owner that records what it is given.
--- @return table broker_module, table given
local function recorded_broker()
	local given = { count = 0 }
	local custody = { new = function(...)
		given.count, given.arguments = given.count + 1, { ... }
		if given.during then given.during() end
		if given.refuse then return nil end
		local broker = {}
		for _, name in ipairs(BROKER_PORTS) do broker[name] = function() end end
		return broker
	end }
	return Channel.with_modules({ [CUSTODY] = custody }, function()
		return helpers.fresh_module("platform.input.modifier_broker")
	end), given
end

--- A scripted channel that accepts everything and names what it is called with.
local function scripted_writer()
	local writer, capability = {}, {}
	for _, name in ipairs(PORTS) do writer[name] = function() return name end end
	function writer.capture_output() return capability, writer.capture_output_observer end
	function writer.output_view() return { down = {} } end
	return writer, capability
end

--- Attaches a channel that nothing else references.
--- @return table kept The channel, weakly held.
local function attach_and_drop(Broker, given)
	local writer = scripted_writer()
	writer.capture_output = function() return {} end
	helpers.assert_type(Broker.attach(writer), "table")
	given.arguments = nil
	return setmetatable({ writer }, { __mode = "v" })
end

--- Checks that a channel is refused without an error and stays unattached.
local function assert_refused(writer, message, prepare)
	local Broker, given = recorded_broker()
	if prepare then prepare(given) end
	helpers.assert_eq(Broker.attach(writer), nil, message)
	helpers.assert_eq({ Broker.for_channel(writer) }, {}, message)
	return given
end

helpers.describe("modifier broker: attaching a channel", function()
	helpers.it("hands over the channel's own ports, once", function()
		local Broker, given = recorded_broker()
		local writer, capability = scripted_writer()
		local broker = Broker.attach(writer)
		helpers.assert_type(broker, "table")
		local expected = {}
		for _, name in ipairs(PORTS) do expected[name] = writer[name] end
		helpers.assert_eq(given.arguments, { expected, capability, false, false })
		helpers.assert_true(rawequal(Broker.attach(writer), broker), "a second attach answers the same owner")
		helpers.assert_eq(given.count, 1)
		helpers.assert_true(rawequal((Broker.for_channel(writer)), broker))
		Broker.detach(writer)
		helpers.assert_eq({ Broker.for_channel(writer) }, {})
		helpers.assert_type(Broker.attach(writer), "table", "a detached channel can be attached again")
		helpers.assert_eq(given.count, 2)
	end)

	helpers.it("attaches the real channel to the real custody owner", function()
		local Broker = helpers.fresh_module("platform.input.modifier_broker")
		local session = Channel.new()
		local _, keyboard = session.own()
		local broker = Broker.attach(session.writer)
		local _, binding = Broker.for_channel(session.writer)
		helpers.assert_eq(broker.output_current(), true)
		helpers.assert_eq(binding(broker), true)
		helpers.assert_eq(broker.retire(), true)
		helpers.assert_eq(keyboard.closed, 1)
		helpers.assert_eq(broker.output_retired(), true, "the original retirement proof was kept")
	end)

	helpers.it("builds a controlled owner without any channel", function()
		local Broker, given = recorded_broker()
		helpers.assert_type(Broker.controlled(), "table")
		helpers.assert_eq(given.arguments, {})
	end)

	helpers.it("does not keep a dropped channel alive", function()
		local Broker, given = recorded_broker()
		local kept = attach_and_drop(Broker, given)
		collectgarbage()
		collectgarbage()
		helpers.assert_eq(kept[1], nil)
	end)
end)

helpers.describe("modifier broker: refusing a channel", function()
	helpers.it("refuses what is no channel, or lacks a port", function()
		for _, value in ipairs({ "uinput", 5, false }) do
			local Broker = recorded_broker()
			helpers.assert_eq(Broker.attach(value), nil, tostring(value))
		end
		for _, name in ipairs(PORTS) do
			local writer, captures = scripted_writer(), 0
			writer.capture_output = function() captures = captures + 1; return {} end
			writer[name] = nil
			helpers.assert_eq(assert_refused(writer, name .. " is missing").count, 0)
			helpers.assert_eq(captures, 0, name .. ": nothing is captured first")
			setmetatable(writer, { __index = function() return impostor end })
			assert_refused(writer, name .. " is only inherited")
		end
	end)

	helpers.it("refuses a capture that fails or gives nothing", function()
		local writer = scripted_writer()
		writer.capture_output = function() error("capture failed") end
		assert_refused(writer, "it raised")
		writer.capture_output = function() return nil end
		assert_refused(writer, "it gave nothing")
	end)

	helpers.it("refuses a view that is not an empty roster", function()
		local views = {
			{ "a raised view", function() error("view failed") end }, { "no view", function() end },
			{ "a number", function() return 5 end }, { "no roster", function() return {} end },
			{ "a roster that is no table", function() return { down = "" } end },
			{ "a key already down", function() return { down = { 42 } } end },
		}
		for _, case in ipairs(views) do
			local writer = scripted_writer()
			writer.output_view = case[2]
			helpers.assert_eq(assert_refused(writer, case[1]).count, 0, case[1])
		end
	end)

	helpers.it("refuses when the custody owner does", function()
		assert_refused(scripted_writer(), "a refused custody", function(given) given.refuse = true end)
	end)

	helpers.it("refuses a channel whose ports change while it attaches", function()
		local moments = {
			capturing = function(writer, change)
				local capture = writer.capture_output
				writer.capture_output = function() change(); return capture() end
			end,
			proving = function(writer, change) writer.capture_output_observer = function() change() end end,
			viewing = function(writer, change) writer.output_view = function() change(); return { down = {} } end end,
		}
		for moment, install in pairs(moments) do
			for _, name in ipairs({ "close_owned", "transaction_emit", "capture_output_observer" }) do
				local writer = scripted_writer()
				writer.capture_output_observer = impostor
				install(writer, function() writer[name] = function() end end)
				local given = assert_refused(writer, name .. " changed while " .. moment)
				helpers.assert_eq(given.count, 0, moment)
			end
		end
		local writer = scripted_writer()
		assert_refused(writer, "a port changed while custody was built", function(given)
			given.during = function() writer.close_owned = impostor end
		end)
	end)

	helpers.it("stops at the first change", function()
		local writer, views = scripted_writer(), 0
		writer.capture_output_observer = function() writer.close_owned = impostor end
		writer.output_view = function() views = views + 1; return { down = {} } end
		assert_refused(writer, "changed while proving")
		helpers.assert_eq(views, 0, "a changed channel is not even viewed")
	end)
end)

helpers.describe("modifier broker: the input proof", function()
	--- The two proofs custody receives when the channel's factory answers them.
	local function proofs(factory, issued)
		local Broker, given = recorded_broker()
		local writer, capability = scripted_writer()
		writer.capture_output_observer = factory
		if issued then writer.capture_output = function() return capability, issued end end
		helpers.assert_type(Broker.attach(writer), "table", "the output itself stays usable")
		helpers.assert_eq(given.arguments[1].capture_output_observer, factory)
		return given.arguments[3], given.arguments[4], writer, capability
	end

	helpers.it("passes on both observers of the issuing factory", function()
		local observer, retired, asked = function() end, function() end, nil
		local first, second, writer, capability = proofs(function(...) asked = { ... }; return observer, retired end)
		helpers.assert_true(rawequal(first, observer) and rawequal(second, retired))
		helpers.assert_true(rawequal(asked[1], capability) and rawequal(asked[2], writer.capture_output))
	end)

	helpers.it("passes on nothing it cannot trust", function()
		local function both() return impostor, impostor end
		local cases = {
			{ "another factory than the issuer's", both, function() end, false, false },
			{ "an issuer that is no function", both, {}, false, false },
			{ "a factory that raises", function() error("factory failed") end, nil, false, false },
			{ "observers that are no functions", function() return {}, {} end, nil, false, false },
			{ "a missing retirement observer", function() return impostor end, nil, impostor, false },
			{ "a missing roster observer", function() return nil, impostor end, nil, false, impostor },
		}
		for _, case in ipairs(cases) do
			local first, second = proofs(case[2], case[3])
			helpers.assert_eq({ first, second }, { case[4], case[5] }, case[1])
		end
	end)
end)

helpers.describe("modifier broker: the binding observer", function()
	helpers.it("recognises its own broker while every port is in place", function()
		local Broker = recorded_broker()
		local writer = scripted_writer()
		local broker = Broker.attach(writer)
		local _, binding = Broker.for_channel(writer)
		helpers.assert_eq(binding(broker), true)
		helpers.assert_eq(binding({}), false)
		for _, name in ipairs(BROKER_PORTS) do
			local original = broker[name]
			broker[name] = impostor
			helpers.assert_eq(binding(broker), false, name .. " was replaced")
			broker[name] = nil
			helpers.assert_eq(binding(broker), false, name .. " is gone")
			broker[name] = original
		end
		helpers.assert_eq(binding(broker), true)
	end)
end)
