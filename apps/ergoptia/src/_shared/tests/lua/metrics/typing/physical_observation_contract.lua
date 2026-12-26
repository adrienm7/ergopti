--- _shared/tests/lua/metrics/typing/physical_observation_contract.lua

--- ==============================================================================
--- MODULE: Physical Observation Channel Contract
--- DESCRIPTION:
--- A key press may be attributed only to a configuration and a context that were
--- published whole and acknowledged. These cases drive both receipt channels:
--- what a receipt carries, the denied boundary before every writer, the budget,
--- the order of the native clock and the single terminal refusal.
--- ==============================================================================

local M = {}

local Configuration = require("metrics.engine.capture.physical_configuration_observation")
local ContextChannel = require("metrics.engine.capture.physical_context_observation")

--- A clock, a consumer and a refusal listener, all scripted.
local function ports()
	local w = { now = 100, records = {}, refusals = {}, accept = true }
	function w.clock() w.now = w.now + 1; return w.tick and w.tick() or w.now end
	function w.receive(record)
		w.records[#w.records + 1] = record
		if w.during then w.during() end
		return w.accept
	end
	function w.refuse(reason) w.refusals[#w.refusals + 1] = reason end
	return w
end

--- Fails unless the call raises an error naming `why`.
local function raises(helpers, why, fn, ...)
	local ok, failure = pcall(fn, ...)
	helpers.assert_true(not ok and tostring(failure):find(why, 1, true) ~= nil,
		why .. " expected, got " .. tostring(failure))
end

local function filters()
	return { private_filter_enabled = true, secure_field_filter_enabled = false, system_auth_filter_enabled = true,
		disabled_apps = { { bundleID = "org.vault", name = "My Vault" }, { appPath = "/Applications/Bank.app" } } }
end

--- The values a configuration receipt is copied from.
local function copy_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_configuration_observation: what a receipt holds", function()
		helpers.it("copies the filters and the selectors, never a label", function()
			local configuration = filters()
			local snapshot = Configuration.copy(configuration)
			helpers.assert_eq(snapshot, { private_filter_enabled = true, secure_field_filter_enabled = false,
				system_auth_filter_enabled = true,
				disabled_apps = { { bundleID = "org.vault" }, { appPath = "/Applications/Bank.app" } } })
			configuration.disabled_apps[1].bundleID = "changed"
			helpers.assert_eq(snapshot.disabled_apps[1].bundleID, "org.vault")
		end)

		helpers.it("refuses a filter that is not a plain whole configuration", function()
			raises(helpers, "Invalid physical filter configuration", Configuration.copy, "filters")
			raises(helpers, "Invalid physical filter configuration", Configuration.copy, setmetatable(filters(), {}))
			for _, field in ipairs({ "private_filter_enabled", "secure_field_filter_enabled", "system_auth_filter_enabled" }) do
				local configuration = filters()
				configuration[field] = "yes"
				raises(helpers, "Invalid physical filter: " .. field, Configuration.copy, configuration)
			end
		end)

		helpers.it("refuses an application list that is not a complete ordered array", function()
			local function with(apps)
				local configuration = filters()
				configuration.disabled_apps = apps
				return configuration
			end
			for _, apps in ipairs({ "apps", setmetatable({}, {}) }) do
				raises(helpers, "Invalid physical disabled applications", Configuration.copy, with(apps))
			end
			for _, apps in ipairs({ { one = {} }, { [0] = {} }, { [1.5] = {} }, { [-1] = {} } }) do
				raises(helpers, "Invalid physical application array", Configuration.copy, with(apps))
			end
			for _, apps in ipairs({ { "org.vault" }, { {}, [3] = {} }, { setmetatable({}, {}) } }) do
				raises(helpers, "Invalid physical application selector", Configuration.copy, with(apps))
			end
			for _, field in ipairs({ "bundleID", "appPath" }) do
				raises(helpers, "Invalid physical application selector: " .. field, Configuration.copy, with({ { [field] = 4 } }))
			end
		end)

		helpers.it("takes ownership of plain acyclic data only", function()
			local shared = { a = 1 }
			local candidate = { flags = { true, "x", 2 }, one = shared, two = shared }
			local owned = Configuration.own_data(candidate)
			helpers.assert_eq(owned, candidate)
			candidate.flags[1] = false
			helpers.assert_eq(owned.flags[1], true)
			helpers.assert_eq(Configuration.own_data(nil), nil)
			local cycle = {}
			cycle.self = cycle
			for _, bad in ipairs({ cycle, setmetatable({}, {}) }) do
				raises(helpers, "Physical configuration must be plain and acyclic", Configuration.own_data, bad)
			end
			raises(helpers, "Invalid physical configuration data", Configuration.own_data, { print })
			raises(helpers, "Invalid physical configuration key", Configuration.own_data, { [true] = 1 })
			local apps = { { bundleID = "a", name = "label" } }
			local own = Configuration.own_apps(apps)
			helpers.assert_eq(own, apps)
			helpers.assert_true(own ~= apps and own[1] ~= apps[1])
			raises(helpers, "Invalid physical application selector", Configuration.own_apps, { "a" })
		end)
	end)
end

--- A channel of one kind with its scripted ports.
local function open(kind, capacity)
	local w = ports()
	return kind.new(w, capacity or 8), w
end

--- One refused publication: the reason told once, then nothing more.
local function retired(helpers, kind, channel, w, why)
	local accepted, reason = kind.send(channel)
	helpers.assert_eq(accepted, false)
	helpers.assert_contains(reason, why)
	helpers.assert_eq(#w.refusals, 1, why)
	helpers.assert_contains(w.refusals[1], why)
	local count = #w.records
	local again, retired_reason = kind.send(channel)
	helpers.assert_eq(again, false)
	helpers.assert_contains(retired_reason, "subscription is retired")
	helpers.assert_eq(#w.records, count)
	helpers.assert_eq(#w.refusals, 1)
end

--- The budget, the clock and the refusal, shared by both channels.
--- @param kind table { name, new = function(w, capacity), send = function(channel), words = prefixes }
local function channel_cases(helpers, kind)
	helpers.describe("metrics.engine.capture receipts: " .. kind.name, function()
		helpers.it("numbers and dates each acknowledged receipt", function()
			local channel, w = open(kind)
			helpers.assert_eq(kind.send(channel), true)
			helpers.assert_eq(kind.send(channel), true)
			helpers.assert_eq({ w.records[1].revision, w.records[1].at, w.records[2].revision, w.records[2].at },
				{ 1, 101, 2, 102 })
		end)

		helpers.it("stops at its budget", function()
			local channel, w = open(kind, 1)
			helpers.assert_eq(kind.send(channel), true)
			retired(helpers, kind, channel, w, "budget exhausted")
		end)

		helpers.it("refuses a clock that does not move forward by whole nanoseconds", function()
			for _, tick in ipairs({ 101, 100, 101.5, -1, 0 / 0, math.huge, "102" }) do
				local channel, w = open(kind)
				helpers.assert_eq(kind.send(channel), true)
				w.tick = function() return tick end
				retired(helpers, kind, channel, w, kind.clock_words)
			end
			local channel, w = open(kind)
			w.tick = function() error("no clock") end
			retired(helpers, kind, channel, w, kind.clock_words)
		end)

		helpers.it("retires when the consumer does not acknowledge", function()
			for _, answer in ipairs({ false, "yes" }) do
				local channel, w = open(kind)
				w.accept = answer
				retired(helpers, kind, channel, w, "subscriber refused")
			end
			local channel, w = open(kind)
			w.during = function() error("consumer failed") end
			retired(helpers, kind, channel, w, "subscriber refused")
		end)
	end)
end

--- Reentrancy, closing, detaching and construction.
local function lifecycle_cases(helpers, kind)
	helpers.describe("metrics.engine.capture subscriptions: " .. kind.name, function()
		helpers.it("refuses a publication made from inside the consumer", function()
			local channel, w = open(kind)
			local inner
			w.during = function() w.during = nil; inner = { kind.send(channel) } end
			local accepted, reason = kind.send(channel)
			helpers.assert_eq(accepted, false)
			helpers.assert_contains(reason, "was revoked")
			helpers.assert_eq(inner[1], false)
			helpers.assert_contains(inner[2], "reentered")
			helpers.assert_eq(#w.refusals, 1)
		end)

		helpers.it("publishes nothing once closed, during a receipt or before it", function()
			local channel, w = open(kind)
			w.during = function() channel.close() end
			local accepted, reason = kind.send(channel)
			helpers.assert_eq(accepted, false)
			helpers.assert_contains(reason, "was revoked")
			helpers.assert_eq(kind.send(channel), false)
			helpers.assert_eq({ #w.records, #w.refusals }, { 1, 0 })
		end)
	end)
end

--- Who detaches a channel, and what construction demands.
local function detach_cases(helpers, kind)
	helpers.describe("metrics.engine.capture detach: " .. kind.name, function()
		helpers.it("lets its exact subscriber detach it once every writer returned", function()
			local identity = { owner = {}, token = {} }
			local w = ports()
			local channel = kind.new(w, 8, identity)
			local subscription = channel.subscription()
			local during = channel.run_writer(function(a, b)
				helpers.assert_eq(subscription.detach(identity.owner, identity.token), true)
				return { a, b, subscription.retired(identity.owner, identity.token) }
			end, 1, 2)
			helpers.assert_eq(during, { 1, 2, false })
			helpers.assert_eq(subscription.retired(identity.owner, identity.token), true)
			helpers.assert_eq(kind.send(channel), false)
		end)

		helpers.it("tells a channel closed while it reads the clock nothing more", function()
			for _, clock_fails in ipairs({ false, true }) do
				local channel, w = open(kind)
				w.tick = function()
					channel.close()
					if clock_fails then error("no clock") end
					return 101
				end
				local accepted, why = kind.send(channel)
				helpers.assert_eq(accepted, false)
				helpers.assert_eq({ #w.records, #w.refusals }, { 0, 0 })
				if not clock_fails then helpers.assert_contains(why, "subscription was revoked") end
			end
		end)

		helpers.it("is no longer current once it has refused", function()
			local identity = { owner = {}, token = {} }
			local w = ports()
			local channel = kind.new(w, 8, identity)
			w.accept = false
			kind.send(channel)
			helpers.assert_eq(channel.subscription().current(identity.owner, identity.token), false)
		end)

		helpers.it("uses the caller's detach, when it has one", function()
			local asked = 0
			local identity = { owner = {}, token = {} }
			identity.detach = function() asked = asked + 1; return false end
			local channel = kind.new(ports(), 8, identity)
			helpers.assert_eq(channel.subscription().detach(identity.owner, identity.token), false)
			helpers.assert_eq(asked, 1)
		end)

		helpers.it("needs a whole positive budget and its three ports", function()
			local w = ports()
			for _, capacity in ipairs({ 0, -1, 1.5, math.huge, "8" }) do
				raises(helpers, kind.budget_words, kind.build, capacity, w.clock, w.receive, w.refuse)
			end
			raises(helpers, kind.port_words, kind.build, 8, nil, w.receive, w.refuse)
			raises(helpers, kind.port_words, kind.build, 8, w.clock, "receive", w.refuse)
			raises(helpers, kind.port_words, kind.build, 8, w.clock, w.receive, nil)
		end)
	end)
end

local CONFIGURATION = {
	name = "configuration",
	clock_words = "",
	budget_words = "Invalid physical observation budget",
	port_words = "Missing physical configuration observation ports",
	build = Configuration.new,
	new = function(w, capacity, identity)
		return Configuration.new(capacity, w.clock, w.receive, w.refuse, identity)
	end,
	send = function(channel) return channel.publish(filters()) end,
}

local CONTEXT = {
	name = "context",
	clock_words = "Invalid or unordered native context clock",
	budget_words = "Invalid physical context receipt budget",
	port_words = "Missing physical context observation ports",
	build = ContextChannel.new,
	new = function(w, capacity, identity)
		return ContextChannel.new(capacity, w.clock, w.receive, w.refuse, nil, identity)
	end,
	send = function(channel) return channel.seed() end,
}

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	copy_cases(helpers)
	channel_cases(helpers, CONFIGURATION)
	lifecycle_cases(helpers, CONFIGURATION)
	detach_cases(helpers, CONFIGURATION)
	channel_cases(helpers, CONTEXT)
	lifecycle_cases(helpers, CONTEXT)
	detach_cases(helpers, CONTEXT)
	helpers.describe("metrics.engine.capture.physical_configuration_observation: its receipt", function()
		helpers.it("is the copied filters with their place and time", function()
			local w = ports()
			local channel = CONFIGURATION.new(w, 8)
			channel.publish(filters())
			local expected = Configuration.copy(filters())
			expected.kind, expected.revision, expected.at = "physical_configuration", 1, 101
			helpers.assert_eq(w.records[1], expected)
		end)

		helpers.it("says a clock reading is not a whole number of nanoseconds", function()
			local w = ports()
			w.tick = function() return 1.5 end
			local _, why = CONFIGURATION.new(w, 8).publish(filters())
			helpers.assert_contains(why, "Invalid native observation clock representation")
		end)

		helpers.it("accepts a clock starting at zero", function()
			local w = ports()
			w.tick = function() return 0 end
			helpers.assert_eq(CONFIGURATION.new(w, 8).publish(filters()), true)
			helpers.assert_eq(CONTEXT.new(w, 8).seed(), true)
		end)
	end)
end

return M
