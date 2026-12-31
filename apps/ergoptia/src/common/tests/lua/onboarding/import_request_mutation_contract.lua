--- common/tests/lua/onboarding/import_request_mutation_contract.lua

--- ==============================================================================
--- MODULE: Onboarding Import Request and Locale Strings Contract
--- DESCRIPTION:
--- The exact Storage calls, refusals and log records of the one-shot import
--- request, and the locale reader the wizard page resolves its labels with.
--- ==============================================================================

local LOGGER = "core.logger.engine.shim"
-- What every request is made of: it holds the logger too.
local PENDING = "onboarding.engine.pending_window"
local NAMES = require("core.text.engine.identifiers").product_names

--- Loads a module bound to a recording logger, then restores the registry.
local function with_logger(name, body)
	local records = {}
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error", "evidence" }) do
		logger[level] = function(...) records[#records + 1] = { level, ... } end
	end
	local saved_logger, saved_module, saved_pending = package.loaded[LOGGER], package.loaded[name], package.loaded[PENDING]
	package.loaded[LOGGER], package.loaded[name], package.loaded[PENDING] = logger, nil, nil
	local ok, failure = xpcall(function() body(require(name), records) end, debug.traceback)
	package.loaded[LOGGER], package.loaded[name], package.loaded[PENDING] = saved_logger, saved_module, saved_pending
	if not ok then error(failure, 0) end
end

local function storage(values, replies)
	local calls, port = {}, {}
	function port.set(...) calls[#calls + 1] = { "set", ... }; return replies.set end
	function port.has(...) calls[#calls + 1] = { "has", ... }; return values.has end
	function port.delete(...) calls[#calls + 1] = { "delete", ... }; return replies.delete end
	function port.get(...) calls[#calls + 1] = { "get", ... }; return values.get end
	return port, calls
end

local KEY = "onboarding_import_request"
local STORE_FAILURE = { "error", "onboarding.import_request",
	"The import answer could not be stored; the import stays available from the menu." }
local CLEAR_FAILURE = { "error", "onboarding.import_request",
	"The pending import could not be cleared, so it is not opened." }

--- Reading the answer and storing the request.
local function record_cases(helpers)
	helpers.it("accepts a boolean answer alone and names the refusal", function()
		with_logger("onboarding.engine.import_request", function(Request)
			helpers.assert_eq(Request.STORAGE_KEY, KEY)
			helpers.assert_eq({ Request.wanted({ import_now = false }) }, { false })
			helpers.assert_eq({ Request.wanted({ import_now = true }) }, { true })
			for _, answers in ipairs({ {}, { import_now = 0 }, false }) do
				local wanted, refusal = Request.wanted(answers)
				helpers.assert_nil(wanted)
				helpers.assert_eq(refusal, "the import answer is not true or false")
			end
		end)
	end)

	helpers.it("stores a Yes only on a literal receipt", function()
		with_logger("onboarding.engine.import_request", function(Request, records)
			for _, case in ipairs({ { true, true }, { "yes", false }, { false, false } }) do
				local port, calls = storage({}, { set = case[1] })
				local before = #records
				helpers.assert_eq(Request.record(port, true), case[2])
				helpers.assert_eq(calls, { { "set", KEY, true } })
				helpers.assert_eq(records[before + 1], (not case[2]) and STORE_FAILURE or nil)
			end
			local err = tostring(helpers.assert_throws(function()
				Request.record(storage({}, {}), "yes")
			end))
			helpers.assert_true(err:find("the import answer is a boolean$") ~= nil, err)
		end)
	end)

	helpers.it("drops an earlier request on a No, deleting only one that exists", function()
		with_logger("onboarding.engine.import_request", function(Request, records)
			local port, calls = storage({ has = false }, { delete = false })
			helpers.assert_eq(Request.record(port, false), true)
			helpers.assert_eq(calls, { { "has", KEY } })
			port, calls = storage({ has = true }, { delete = true })
			helpers.assert_eq(Request.record(port, false), true)
			helpers.assert_eq(calls, { { "has", KEY }, { "delete", KEY } })
			helpers.assert_eq(#records, 0)
			port = storage({ has = true }, { delete = "yes" })
			helpers.assert_eq(Request.record(port, false), false)
			helpers.assert_eq(records, { STORE_FAILURE })
		end)
	end)
end

--- Taking and opening a pending request.
local function take_cases(helpers)
	helpers.it("takes a literal pending request after it deleted it", function()
		with_logger("onboarding.engine.import_request", function(Request, records)
			for _, value in ipairs({ false, "true", 1 }) do
				local port, calls = storage({ get = value }, { delete = true })
				helpers.assert_eq(Request.take(port), false)
				helpers.assert_eq(calls, { { "get", KEY, false } })
			end
			local port, calls = storage({ get = true }, { delete = true })
			helpers.assert_eq(Request.take(port), true)
			helpers.assert_eq(calls, { { "get", KEY, false }, { "delete", KEY } })
			helpers.assert_eq(#records, 0)
			port = storage({ get = true }, { delete = "yes" })
			helpers.assert_eq(Request.take(port), false)
			helpers.assert_eq(records, { CLEAR_FAILURE })
		end)
	end)

	helpers.it("logs the opening and its outcome, and tells the user only of a failure", function()
		with_logger("onboarding.engine.import_request", function(Request, records)
			local LOG = "onboarding.import_request"
			local start = { "start", LOG, "Opening the import asked for in the setup wizard…" }
			local function run(open)
				for index = #records, 1, -1 do records[index] = nil end
				local failed = 0
				local port = storage({ get = true }, { delete = true })
				return Request.open_pending(port, open, function() failed = failed + 1 end), failed
			end
			helpers.assert_eq({ run(function() return true end) }, { true, 0 })
			helpers.assert_eq(records, { start, { "success", LOG, "The import dialog opened." } })
			helpers.assert_eq({ run(function() return "yes" end) }, { false, 1 })
			helpers.assert_eq(records, { start,
				{ "error", LOG, "The import dialog could not be opened: %s.", "yes" } })
			helpers.assert_eq({ run(function() error("no window", 0) end) }, { false, 1 })
			helpers.assert_eq(records, { start,
				{ "error", LOG, "The import dialog could not be opened: %s.", "no window" } })
			local port = storage({ get = false }, {})
			for index = #records, 1, -1 do records[index] = nil end
			helpers.assert_eq(Request.open_pending(port, function() error("never") end,
				function() error("never") end), false)
			helpers.assert_eq(records, {})
		end)
	end)
end

--- The locale reader of the wizard page.
local function locale_cases(helpers)
	local function reader(body, text, detail)
		with_logger("onboarding.engine.locale_strings", function(Strings, records)
			local reads = {}
			local strings = Strings.reader(function(...)
				reads[#reads + 1] = { ... }
				return text, detail
			end, "owner.name")
			body(strings, records, reads)
		end)
	end

	helpers.it("reads the locale file and fills the product names", function()
		reader(function(strings, records, reads)
			helpers.assert_eq(strings("fr"), { title = NAMES.app .. " and " .. NAMES.layout_plus, count = 2 })
			helpers.assert_eq(reads, { { "core/i18n/data/locales/fr.json" } })
			helpers.assert_eq(records, {})
		end, '{"title":"{@app} and {@layout_plus}","count":2}')
	end)

	helpers.it("logs an unreadable locale under the caller's owner", function()
		local format = "Onboarding locale '%s' is unreadable (%s)."
		reader(function(strings, records)
			helpers.assert_nil(strings("de"))
			helpers.assert_eq(records, { { "error", "owner.name", format, "de", "gone" } })
		end, nil, "gone")
		reader(function(strings, records)
			helpers.assert_nil(strings("de"))
			helpers.assert_eq(records, { { "error", "owner.name", format, "de", "no detail" } })
		end, false)
	end)

	helpers.it("logs a locale that is no table", function()
		for _, text in ipairs({ "{broken", "5" }) do
			reader(function(strings, records)
				helpers.assert_nil(strings("es"))
				helpers.assert_eq(records, { { "error", "owner.name", "Onboarding locale '%s' is invalid.", "es" } })
			end, text)
		end
	end)

	helpers.it("requires a reader and a log owner", function()
		with_logger("onboarding.engine.locale_strings", function(Strings)
			local function read() end
			for _, case in ipairs({
				{ "read", "owner", "onboarding locale strings need the driver's shared reader" },
				{ read, 3, "onboarding locale strings need a log owner" },
				{ read, "", "onboarding locale strings need a log owner" },
			}) do
				local err = tostring(helpers.assert_throws(function()
					Strings.reader(case[1], case[2])
				end))
				helpers.assert_eq(err:sub(-#case[3]), case[3])
			end
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("onboarding import request effects", function()
		record_cases(helpers)
		take_cases(helpers)
	end)

	helpers.describe("onboarding locale strings", function()
		locale_cases(helpers)
	end)
end
