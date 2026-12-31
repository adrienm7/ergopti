--- _shared/tests/lua/metrics/typing/physical_history_edge_contract.lua

--- ==============================================================================
--- MODULE: Permission History Edge Contract
--- DESCRIPTION:
--- An ended history asks nothing and allows nothing, authority withdrawn by the
--- very port that is asked about it counts, and a completion a new filter has
--- superseded is dropped unread.
--- ==============================================================================

local M = {}

local History = require("metrics.engine.capture.physical_permission_history")

local COMPONENTS = { "configuration", "context", "lifecycle", "pause", "capture" }
local GRANT = { complete = true, allowed = true }

--- A history over ports that count what they are asked.
--- @param current function|nil Answers for the capture instead of the counting port.
local function world(current)
	local w = { records = {}, refusals = {}, asked = 0, at = 0, revision = {}, ports = {} }
	local d = { capture = {}, clock = {}, observers = {}, retirement = {} }
	for _, component in ipairs(COMPONENTS) do d.observers[component], w.revision[component] = {}, 0 end
	for _, component in ipairs({ "configuration", "context", "lifecycle", "pause", "capture", "clock" }) do
		d.retirement[component] = { token = {}, settled = function() return true end }
	end
	d.current = current or function()
		w.asked = w.asked + 1
		if w.on_current then w.on_current() end
		return true
	end
	d.receive = function(record)
		w.records[#w.records + 1] = record
		if w.on_receive then w.on_receive() end
		return true
	end
	d.on_refused = function(reason) w.refusals[#w.refusals + 1] = reason end
	w.ports, w.history = d, History.new(64, d)

	function w.send(component, record, at)
		w.at = w.at + 10
		local full = { kind = "physical_" .. component, revision = w.revision[component] + 1, at = at or w.at }
		for key, value in pairs(record) do full[key] = value end
		local result = { w.history.observe(d.capture, d.clock, component, d.observers[component], full) }
		if result[1] then w.revision[component] = full.revision end
		return result
	end
	function w.decide(first) return w.history.resolve_interval(d.capture, d.clock, first) end
	function w.stop() w.history.stop(d.capture) end
	return w
end

--- The cases of a capture that went without a word.
local function lost_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: a capture gone", function()
		helpers.it("asks nothing more of a capture it found gone", function()
			for _, call in ipairs({ "send", "decide" }) do
				local asked = 0
				local w = world(function() asked = asked + 1 return false end)
				if call == "send" then w.send("capture", GRANT) else w.decide(10) end
				helpers.assert_eq(asked, 1, call)
				helpers.assert_eq(w.refusals, { "Physical capture authority is unavailable" }, call)
			end
		end)
	end)
end

local function filters()
	return { private_filter_enabled = true, secure_field_filter_enabled = true, system_auth_filter_enabled = true,
		disabled_apps = {} }
end

local BOUNDARY = { source = "activation", stage = "boundary", complete = false, allowed = false }

local function completion(private)
	return { source = "activation", stage = "complete", complete = true, allowed = true, fields_complete = true,
		correlated = true, private = private, secure = false,
		app = { name = "Kate", bundle_id = "org.kde.kate", path = "/Apps/Kate.app", pid = 42 } }
end

local function grant(w)
	w.send("configuration", filters())
	w.send("context", BOUNDARY)
	w.send("context", completion(false))
	for _, component in ipairs({ "lifecycle", "pause", "capture" }) do w.send(component, GRANT) end
end

--- What an ended history does, and authority withdrawn while it is read.
local function ended_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: once ended", function()
		helpers.it("asks its authority nothing and gives no reason of its own", function()
			local w = world()
			w.stop()
			helpers.assert_eq(w.send("pause", GRANT), { false })
			helpers.assert_eq(w.decide(1), { allowed = false })
			helpers.assert_eq({ w.asked, #w.records, w.refusals }, { 0, 0, {} })
			helpers.assert_eq({ w.history.detach(w.ports.capture, "pause", w.ports.observers.pause) }, { false })
		end)

		helpers.it("publishes nothing when the authority port itself stops it", function()
			local w = world()
			w.on_current = w.stop
			helpers.assert_eq(w.send("pause", GRANT), { false })
			helpers.assert_eq(#w.records, 0)
		end)

		helpers.it("allows no held press when the authority port stops it during the question", function()
			local w = world()
			grant(w)
			helpers.assert_eq(w.decide(60).allowed, true)
			w.on_current = w.stop
			helpers.assert_eq(w.decide(60), { allowed = false })
		end)

		helpers.it("gives no reason when its consumer stops it during a publication", function()
			local w = world()
			w.on_receive = w.stop
			helpers.assert_eq(w.send("pause", GRANT), { false })
			helpers.assert_eq(w.history.retained_count(), 0)
		end)

		helpers.it("can still be released after its authority port stopped it", function()
			local w = world()
			w.on_current = w.stop
			w.send("pause", GRANT)
			helpers.assert_eq(w.history.retired(w.ports.capture), true)
		end)
	end)
end

--- Receipts at the edges.
local function receipt_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_permission_history: edge receipts", function()
		helpers.it("drops a superseded completion without reading what it claims", function()
			local w = world()
			w.send("configuration", filters())
			w.send("context", BOUNDARY)
			w.send("configuration", filters())
			helpers.assert_eq(w.send("context", completion("unreadable")), { true })
			helpers.assert_eq(w.refusals, {})
		end)

		helpers.it("takes the instants its runtime holds exactly, from zero", function()
			local integer_type = type(math.type) == "function"
			local w = world()
			helpers.assert_eq(w.send("pause", GRANT, 0), { true })
			helpers.assert_eq(w.send("pause", GRANT, 20.0)[1], not integer_type,
				"a float is no instant where integers are a type")
			local wide = world()
			helpers.assert_eq(wide.send("pause", GRANT, 9007199254740992)[1], integer_type,
				"a double stops being exact past 2^53 - 1")
		end)

		helpers.it("refuses a negative date and takes the largest exact integer", function()
			helpers.assert_eq(world().send("pause", GRANT, -1)[1], false)
			helpers.assert_eq(world().send("pause", GRANT, 9007199254740991)[1], true)
		end)

		helpers.it("can still be retired after losing its authority on a receipt", function()
			local w = world()
			w.on_current = w.stop
			helpers.assert_eq(w.send("pause", GRANT)[1], false)
			helpers.assert_eq(w.history.retired(w.ports.capture), true)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	ended_cases(helpers)
	lost_cases(helpers)
	receipt_cases(helpers)
end

return M
