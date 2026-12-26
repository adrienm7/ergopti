--- _shared/tests/lua/metrics/typing/physical_context_contract.lua

--- ==============================================================================
--- MODULE: Physical Context Writer Contract
--- DESCRIPTION:
--- Every native writer that changes the active application, window or secure
--- field first denies capture, and allows it again only with evidence from that
--- same writer. These cases pin what completes a context and what does not.
--- ==============================================================================

local M = {}

local Channel = require("metrics.engine.capture.physical_context_observation")

--- One channel with its consumer.
local function fresh(correlated)
	local w = { now = 0, records = {}, refusals = {}, allowed = true }
	w.channel = Channel.new(64, function() w.now = w.now + 1; return w.now end,
		function(record) w.records[#w.records + 1] = record; return true end,
		function(reason) w.refusals[#w.refusals + 1] = reason end, correlated)
	function w.persist() return w.allowed end
	return w
end

local function state(overrides)
	local s = { active_app_name = "Kate", active_app_bundle = "org.kde.kate", active_app_path = "/Apps/Kate.app",
		active_app_pid = 42, is_private_window = false, is_secure_field = false }
	for key, value in pairs(overrides or {}) do s[key] = value end
	return s
end

local ALL = { "app", "window", "secure" }

--- One writer: begins, marks, finishes; the last receipt.
--- @param options table { source, marks, state, paused, app_pid, window_pid }
local function write(w, options)
	options = options or {}
	local ticket = w.channel.begin(options.source or "activation")
	for _, component in ipairs(options.marks or ALL) do w.channel.mark(ticket, component, true) end
	if options.app_pid then w.channel.mark_app_pid(ticket, options.app_pid) end
	if options.window_pid then w.channel.mark_window_pid(ticket, options.window_pid) end
	local accepted = w.channel.finish(ticket, options.state or state(), options.paused == true, w.persist)
	return w.records[#w.records], accepted
end

--- Boundaries, evidence and completion.
local function transaction_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_context_observation: a writer's transaction", function()
		helpers.it("denies first, then completes with the application it wrote", function()
			local w = fresh()
			local record, accepted = write(w)
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(w.records[1], { kind = "physical_context", revision = 1, at = 1, source = "activation",
				stage = "boundary", complete = false, allowed = false })
			helpers.assert_eq(record, { kind = "physical_context", revision = 2, at = 2, source = "activation",
				stage = "complete", complete = true, allowed = true, private = false, secure = false,
				app = { name = "Kate", bundle_id = "org.kde.kate", path = "/Apps/Kate.app", pid = 42 } })
			w.allowed = false
			helpers.assert_eq(write(w).allowed, false)
		end)

		helpers.it("seeds a denied binding, and says when correlation was not yet seen", function()
			local w = fresh()
			w.channel.seed()
			helpers.assert_eq(w.records[1], { kind = "physical_context", revision = 1, at = 1, source = "binding",
				stage = "boundary", complete = false, allowed = false })
			local c = fresh(true)
			c.channel.seed()
			helpers.assert_eq({ c.records[1].fields_complete, c.records[1].correlated }, { false, false })
		end)

		helpers.it("stays incomplete without every piece of evidence", function()
			for _, missing in ipairs(ALL) do
				local marks = {}
				for _, component in ipairs(ALL) do if component ~= missing then marks[#marks + 1] = component end end
				local record = write(fresh(), { marks = marks })
				helpers.assert_eq({ record.stage, record.complete, record.allowed }, { "incomplete", false, false }, missing)
				helpers.assert_nil(record.app, missing)
			end
			local w = fresh()
			local ticket = w.channel.begin("activation")
			for _, component in ipairs(ALL) do w.channel.mark(ticket, component, "yes") end
			w.channel.finish(ticket, state(), false, w.persist)
			helpers.assert_eq(w.records[#w.records].complete, false, "only true is evidence")
		end)

		helpers.it("takes no evidence from another writer's ticket", function()
			local w = fresh()
			local ticket = w.channel.begin("activation")
			for _, component in ipairs(ALL) do
				w.channel.mark({}, component, true)
				w.channel.mark(nil, component, true)
			end
			helpers.assert_eq(w.channel.finish({}, state(), false, w.persist), false)
			helpers.assert_eq(w.channel.finish(nil, state(), false, w.persist), false)
			helpers.assert_eq(w.channel.finish(ticket, state(), false, w.persist), true)
			helpers.assert_eq(w.records[#w.records].complete, false)
			helpers.assert_eq(w.channel.finish(ticket, state(), false, w.persist), false, "a writer finishes once")
		end)

		helpers.it("keeps only the evidence the next writer cannot have changed", function()
			local w = fresh()
			write(w)
			helpers.assert_eq(write(w, { source = "private", marks = { "window" } }).complete, true)
			helpers.assert_eq(write(w, { source = "private", marks = {} }).complete, false, "the window is read again")
			write(w)
			helpers.assert_eq(write(w, { source = "secure_field", marks = { "secure" } }).complete, true)
			helpers.assert_eq(write(w, { source = "secure_field", marks = {} }).complete, false)
			for _, source in ipairs({ "activation", "resync", "capture", "closure" }) do
				for _, only in ipairs(ALL) do
					write(w)
					helpers.assert_eq(write(w, { source = source, marks = { only } }).complete, false, source .. " " .. only)
				end
			end
		end)
	end)
end

--- What keeps a context incomplete or retires the channel.
local function refusal_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_context_observation: refusals", function()
		helpers.it("stays incomplete while paused or on a state it cannot read whole", function()
			local broken = { active_app_name = { "", 3 }, active_app_bundle = { "", 3 }, active_app_path = { "", 3 },
				active_app_pid = { 0, -1, 1.5, "42" }, is_private_window = { "no" }, is_secure_field = { "no" } }
			for field, values in pairs(broken) do
				for _, value in ipairs(values) do
					local record = write(fresh(), { state = state({ [field] = value }) })
					helpers.assert_eq(record.complete, false, field .. " = " .. tostring(value))
				end
			end
			helpers.assert_eq(write(fresh(), { paused = true }).complete, false)
			helpers.assert_eq(write(fresh(), { state = state({ active_app_pid = 1 }) }).complete, true)
		end)

		helpers.it("retires when the persistence predicate cannot answer", function()
			for _, predicate in ipairs({ function() error("broken") end, function() return 1 end }) do
				local w = fresh()
				w.persist = predicate
				local _, accepted = write(w)
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(w.refusals, { "Physical persistence predicate failed" })
			end
			local w = fresh()
			w.persist = function() w.channel.close(); return true end
			local record, accepted = write(w)
			helpers.assert_eq({ accepted, record.stage }, { false, "boundary" })
		end)

		helpers.it("knows nothing before its first activation", function()
			for _, case in ipairs({ { "private", "window" }, { "secure_field", "secure" } }) do
				helpers.assert_eq(write(fresh(), { source = case[1], marks = { case[2] } }).complete, false, case[1])
			end
		end)

		helpers.it("asks and tells nothing once closed", function()
			local w = fresh()
			local ticket = w.channel.begin("activation")
			w.channel.close()
			local asked = 0
			helpers.assert_eq(w.channel.finish(ticket, state(), false, function() asked = asked + 1; return true end), false)
			w.channel.refuse("late")
			helpers.assert_eq({ asked, #w.refusals }, { 0, 0 })
			helpers.assert_nil(w.channel.begin("activation"))
		end)

		helpers.it("refuses a second writer while one is open", function()
			local w = fresh()
			local ticket = w.channel.begin("activation")
			helpers.assert_eq(w.channel.owns(ticket), true)
			helpers.assert_eq(w.channel.owns({}), false)
			helpers.assert_eq(w.channel.owns(nil), false)
			helpers.assert_nil(w.channel.begin("private"))
			helpers.assert_eq(w.refusals, { "Physical context writer reentered" })
			helpers.assert_eq(w.channel.owns(ticket), false)
			helpers.assert_nil(w.channel.begin("activation"))
			helpers.assert_eq(w.channel.finish(ticket, state(), false, w.persist), false)
		end)

		helpers.it("refuses a writer begun from inside a receipt, and gives no ticket unacknowledged", function()
			local inner
			local w = fresh()
			local channel
			channel = Channel.new(8, function() w.now = w.now + 1; return w.now end,
				function() inner = { channel.begin("private"), channel.owns({}) }; return true end,
				function(reason) w.refusals[#w.refusals + 1] = reason end)
			helpers.assert_nil(channel.begin("activation"))
			helpers.assert_eq(inner, { nil, false })
			helpers.assert_eq(w.refusals, { "Physical context writer reentered" })
		end)
	end)
end

--- The window and application identity a correlated channel needs.
local function correlation_cases(helpers)
	helpers.describe("metrics.engine.capture.physical_context_observation: window and application identity", function()
		helpers.it("completes only when window, application and state name one process", function()
			local record = write(fresh(true), { app_pid = 42, window_pid = 42 })
			helpers.assert_eq({ record.complete, record.allowed, record.correlated, record.fields_complete },
				{ true, true, true, true })
			for _, pids in ipairs({ {}, { 42 }, { nil, 42 }, { 42, 7 }, { 7, 7 }, { -1, -1 }, { 1.5, 1.5 } }) do
				local other = write(fresh(true), { app_pid = pids[1], window_pid = pids[2] })
				helpers.assert_eq({ other.stage, other.complete, other.allowed, other.correlated, other.fields_complete },
					{ "incomplete", false, false, false, true }, tostring(pids[1]) .. "/" .. tostring(pids[2]))
			end
		end)

		helpers.it("never reuses the window of an earlier writer, nor the application after an activation", function()
			local w = fresh(true)
			write(w, { app_pid = 42, window_pid = 42 })
			helpers.assert_eq(write(w, { source = "private", marks = { "window" }, window_pid = 42 }).complete, true,
				"the application stays known")
			helpers.assert_eq(write(w, { source = "private", marks = { "window" } }).complete, false)
			helpers.assert_eq(write(w, { window_pid = 42 }).complete, false, "an activation forgets the application")
		end)

		helpers.it("forgets an identity the writer then reports as unusable, and ignores strangers", function()
			for _, method in ipairs({ "mark_app_pid", "mark_window_pid" }) do
				for _, bad in ipairs({ 0, -4, 2.5, "42" }) do
					local w = fresh(true)
					local ticket = w.channel.begin("activation")
					for _, component in ipairs(ALL) do w.channel.mark(ticket, component, true) end
					w.channel.mark_app_pid(ticket, 42)
					w.channel.mark_window_pid(ticket, 42)
					w.channel[method]({}, 7)
					w.channel[method](ticket, bad)
					w.channel.finish(ticket, state(), false, w.persist)
					helpers.assert_eq(w.records[#w.records].correlated, false, method .. " " .. tostring(bad))
				end
			end
		end)

		helpers.it("takes no identity from a stranger's ticket", function()
			local w = fresh(true)
			local ticket = w.channel.begin("activation")
			for _, component in ipairs(ALL) do w.channel.mark(ticket, component, true) end
			w.channel.mark_app_pid(ticket, 42)
			w.channel.mark_window_pid(ticket, 42)
			w.channel.mark_app_pid({}, 7)
			w.channel.mark_window_pid({}, 7)
			w.channel.finish(ticket, state(), false, w.persist)
			helpers.assert_eq(w.records[#w.records].correlated, true)
		end)

		helpers.it("takes one correlation mode", function()
			local ok, why = pcall(fresh, "yes")
			helpers.assert_true(not ok and tostring(why):find("Invalid physical correlation mode", 1, true) ~= nil)
			local record = write(fresh(nil), { app_pid = 1, window_pid = 2 })
			helpers.assert_eq(record.complete, true, "an uncorrelated channel reads no process identity")
			helpers.assert_nil(record.correlated)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	transaction_cases(helpers)
	refusal_cases(helpers)
	correlation_cases(helpers)
end

return M
