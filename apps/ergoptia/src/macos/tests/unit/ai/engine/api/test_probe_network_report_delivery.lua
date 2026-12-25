--- tests/unit/ai/engine/api/test_probe_network_report_delivery.lua

--- ==============================================================================
--- MODULE: Test-API Probe Report Delivery
--- DESCRIPTION:
--- Which probe failures ask the launcher worker, with what request and budget,
--- and that the failure detail is delivered exactly once whatever the worker
--- answers. The worker is the external port; the classifier is the real one.
--- ==============================================================================

local helpers = require("tests.helpers")

local WORKER = "core.network.adapters.managed_http_worker"
local LOGGER = "core.logger.engine.logger"
local MODULE = "ai.engine.api.probe_network_report"
local OFFLINE = { stage = "connect", backend = "urlsession", failure_provenance = "verified",
	network_status = "disconnected" }

--- Loads the module over a recording worker and logger.
--- @param behaviour function fn(callback) -> sent; may raise.
--- @param callback function fn(Report, record)
local function with_worker(behaviour, callback)
	local saved = { package.loaded[WORKER], package.loaded[LOGGER], package.loaded[MODULE] }
	local record = { created = {}, asked = {}, errors = {} }
	package.loaded[WORKER] = { new = function(options)
		record.created[#record.created + 1] = options
		return { get = function(url, headers, done)
			record.asked[#record.asked + 1] = { url = url, headers = headers }
			return behaviour(done)
		end }
	end }
	package.loaded[LOGGER] = setmetatable({ error = function(_, message, ...)
		record.errors[#record.errors + 1] = string.format(message, ...)
	end }, { __index = function() return function() end end })
	package.loaded[MODULE] = nil
	local ok, err = pcall(function() callback(require(MODULE), record) end)
	package.loaded[WORKER], package.loaded[LOGGER], package.loaded[MODULE] = saved[1], saved[2], saved[3]
	if not ok then error(err, 0) end
end

--- A step plus the list of details it delivered.
local function probe(Report, detail, base, timeout)
	local delivered = {}
	local step = Report.new(timeout or 8000)
	local returned = step(base or "https://api.fixture.invalid/v1", detail, function(value)
		delivered[#delivered + 1] = { value = value, report = type(value) == "table" and value.network_report }
		return "delivered"
	end)
	return delivered, returned, step
end

helpers.describe("probe report admission", function()
	helpers.it("needs a positive numeric timeout", function()
		with_worker(function() return true end, function(Report)
			for _, bad in ipairs({ 0, -1, "8000" }) do
				local ok, err = pcall(Report.new, bad)
				helpers.assert_true(not ok, tostring(bad))
				helpers.assert_true(tostring(err):find("needs a positive timeout", 1, true) ~= nil, tostring(err))
			end
			helpers.assert_true(not pcall(Report.new, nil))
			helpers.assert_eq(type(Report.new(1)), "function")
		end)
	end)

	helpers.it("delivers an answered or unaddressable probe without a worker", function()
		with_worker(function() return true end, function(Report, record)
			local cases = {
				{ detail = { status = 1 } }, { detail = { status = "404" } }, { detail = "raw" },
				{ detail = { status = 0 }, base = "http://api.fixture.invalid" },
				{ detail = { status = 0 }, base = "https://" }, { detail = { status = 0 }, base = 7 },
				{ detail = { status = 0 }, base = "see https://api.fixture.invalid" },
			}
			for _, case in ipairs(cases) do
				local delivered, returned = probe(Report, case.detail, case.base)
				helpers.assert_eq(#delivered, 1)
				helpers.assert_eq(delivered[1].value, case.detail)
				helpers.assert_eq(returned, "delivered")
			end
			helpers.assert_eq(#record.created, 0)
		end)
	end)

	helpers.it("asks only the origin, without headers, for a probe with no status", function()
		with_worker(function() return true end, function(Report, record)
			for _, base in ipairs({ "https://h.invalid:8443/v1/x", "https://h.invalid:8443?key=1",
				"https://h.invalid:8443#f", "https://h.invalid:8443" }) do
				probe(Report, {}, base)
				helpers.assert_eq(record.asked[#record.asked].url, "https://h.invalid:8443/", base)
				helpers.assert_nil(next(record.asked[#record.asked].headers))
			end
			probe(Report, { status = -1 })
			helpers.assert_eq(#record.asked, 5)
		end)
	end)

	helpers.it("creates one worker per client, lazily, with a whole-second budget", function()
		with_worker(function() return true end, function(Report, record)
			local step = Report.new(8000)
			helpers.assert_eq(#record.created, 0)
			step("https://a.invalid", {}, function() end)
			step("https://a.invalid", {}, function() end)
			helpers.assert_eq(#record.created, 1)
			helpers.assert_eq(record.created[1].timeout_sec, 8)
			probe(Report, {}, nil, 500)
			probe(Report, {}, nil, 2500)
			helpers.assert_eq(record.created[2].timeout_sec, 1)
			helpers.assert_eq(record.created[3].timeout_sec, 2)
			helpers.assert_eq(record.created[1].classify(OFFLINE).kind, "offline")
		end)
	end)
end)

helpers.describe("probe report delivery", function()
	helpers.it("waits for the worker, then delivers once with its report", function()
		local done
		with_worker(function(callback) done = callback; return true end, function(Report, record)
			local detail = { status = 0 }
			local delivered = probe(Report, detail)
			helpers.assert_eq(#delivered, 0)
			done({ status = 0, failure_receipt = OFFLINE })
			done({ status = 0, failure_receipt = OFFLINE })
			helpers.assert_eq(#delivered, 1)
			helpers.assert_eq(delivered[1].value, detail)
			helpers.assert_eq(delivered[1].report.cause, "offline")
			helpers.assert_eq(#record.errors, 0)
		end)
	end)

	helpers.it("reads a result without a status as unanswered", function()
		with_worker(function(done) done({ failure_receipt = OFFLINE }); return true end, function(Report)
			helpers.assert_eq(probe(Report, {})[1].report.cause, "offline")
		end)
	end)

	helpers.it("adds no report without a receipt of an unanswered transfer", function()
		for label, result in pairs({
			answered = { status = 404, failure_receipt = OFFLINE },
			empty = { status = 0, failure_receipt = {} },
			scalar = { status = 0, failure_receipt = "offline" },
			missing = { status = 0 },
			not_a_table = "offline",
		}) do
			with_worker(function(done) done(result); return true end, function(Report, record)
				local delivered = probe(Report, {})
				helpers.assert_eq(#delivered, 1, label)
				helpers.assert_nil(delivered[1].value.network_report, label)
				helpers.assert_eq(#record.errors, 0, label)
			end)
		end
	end)

	helpers.it("logs a receipt the contract refuses and still delivers", function()
		local Failure = require("core.network.engine.failure")
		local loader = Failure.canonical_loader
		Failure.canonical_loader = function()
			return function() return { classify = function() error("refused receipt") end } end
		end
		local ok, err = pcall(with_worker, function(done) done({ status = 0, failure_receipt = OFFLINE }); return true end,
			function(Report, record)
				local delivered = probe(Report, {})
				helpers.assert_eq(#delivered, 1)
				helpers.assert_nil(delivered[1].value.network_report)
				helpers.assert_eq(#record.errors, 1)
				helpers.assert_true(record.errors[1]:find("could not be classified", 1, true) ~= nil, record.errors[1])
				helpers.assert_true(record.errors[1]:find("refused receipt", 1, true) ~= nil, record.errors[1])
			end)
		Failure.canonical_loader = loader
		assert(ok, err)
	end)

	helpers.it("delivers at once when the check is not dispatched or raises", function()
		for _, case in ipairs({
			{ behaviour = function() return false end, why = "not dispatched" },
			{ behaviour = function() return "yes" end, why = "not dispatched" },
			{ behaviour = function() error("worker broke") end, why = "worker broke" },
		}) do
			with_worker(case.behaviour, function(Report, record)
				local delivered = probe(Report, {})
				helpers.assert_eq(#delivered, 1, case.why)
				helpers.assert_eq(#record.errors, 1, case.why)
				helpers.assert_true(record.errors[1]:find("was refused", 1, true) ~= nil, record.errors[1])
				helpers.assert_true(record.errors[1]:find(case.why, 1, true) ~= nil, record.errors[1])
			end)
		end
	end)
end)

return true
