--- tests/unit/core/network/engine/managed_http/test_admission.lua

--- ==============================================================================
--- MODULE: Managed HTTP Prepared Admission
--- DESCRIPTION:
--- An owned request reserves its owner first and prepares its options after. A
--- preparation that fails, headers that must be bound again for each transfer,
--- and an owner already taken each end in words and leave nothing behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")

--- The options an admission prepares.
--- @param fields table|nil
--- @return table options
local function prepared(fields)
	local options = { owner = Ports.OWNER, timeout_ms = 1000, owned_api = true, buffered = true, method = "GET" }
	for name, value in pairs(fields or {}) do options[name] = value end
	return options
end

helpers.describe("managed HTTP: an admission's preparation", function()
	helpers.it("uses the options and the headers it prepared", function()
		local _, state = Ports.new()
		local headers = { Authorization = "bound" }
		local operation, results = state.admit({ prepare = function() return prepared({ custom = "prepared" }), nil, headers end },
			{ custom = "asked" }, { headers = { Authorization = "asked" } })
		local curl = state.curls[1]
		helpers.assert_eq({ curl.options.custom, operation.started }, { "prepared", true })
		helpers.assert_true(rawequal(curl.headers, headers))
		curl.finish(Ports.success())
		helpers.assert_eq(#results, 1)
		_, state = Ports.new()
		local asked = { Accept = "asked" }
		state.admit({ prepare = function() return prepared() end }, nil, { headers = asked })
		helpers.assert_true(rawequal(state.curls[1].headers, asked), "headers it does not prepare stay the caller's")
	end)

	helpers.it("ends in words when the preparation fails, and frees the owner", function()
		for index, case in ipairs({
			{ function() error("prepare") end, "owned request admission failed" },
			{ function() return nil, "HTTP request body unavailable" end, "HTTP request body unavailable" },
			{ function() return nil end, "owned request admission failed" },
			{ function() return "text" end, "owned request admission failed" },
			{ function() return prepared(), nil, "text" end, "HTTP prepared headers unavailable" },
			{ function() return prepared(), nil, false end, "HTTP prepared headers unavailable" },
			{ function() return prepared({ prepared_headers = {} }) end, "HTTP prepared headers unavailable" },
		}) do
			local coordinator, state = Ports.new({ prepare_headers = function(token) return token end })
			local operation, results = state.admit({ prepare = case[1] })
			helpers.assert_eq({ #results, results[1].error, operation.started, operation:is_settled(), #state.curls, #state.deadlines },
				{ 1, case[2], false, true, 0, 0 }, "case " .. index)
			local _, next_results = state.admit()
			state.curls[1].finish(Ports.success())
			helpers.assert_eq({ next_results[1].ok, coordinator.shutdown() }, { true, true }, "case " .. index)
		end
	end)

	helpers.it("refuses an owner that is taken before it asks for anything", function()
		local _, state = Ports.new()
		local first, first_results = state.admit()
		local function never() error("nothing may be asked") end
		local second, results = state.admit({ prepare = never })
		helpers.assert_eq({ #results, results[1].error, second.started, second:is_settled() }, { 1, "previous request cleanup pending", false, true })
		local source_bound, silent = state.admit({ prepare = never, authorized = never })
		helpers.assert_eq({ #silent, source_bound.started, source_bound:is_settled() }, { 0, false, true }, "a source that was not asked is told nothing")
		state.curls[1].finish(Ports.success())
		helpers.assert_eq({ #first_results, first:is_settled(), #state.curls }, { 1, true, 1 })
	end)

	helpers.it("hands the redirect policy the headers it prepared", function()
		local loader, seen = Ports.redirects()
		local _, state = Ports.new({ redirect = loader })
		local headers = { Authorization = "bound" }
		state.admit({ prepare = function() return prepared({ follow_redirects = true }), nil, headers end }, nil, { headers = { Authorization = "asked" } })
		state.curls[1].finish(Ports.success())
		helpers.assert_eq({ state.curls[1].headers, seen[1].headers }, { headers, headers })
	end)
end)

helpers.describe("managed HTTP: an admission behind another request", function()
	local function never() error("nothing may be asked") end

	helpers.it("is refused behind a queue, which goes on", function()
		local _, state = Ports.new()
		state.start({ owned_api = false })
		local _, queued_results = state.start({ owned_api = false })
		local operation, results = state.admit({ prepare = never })
		helpers.assert_eq({ operation.started, results[1].error }, { false, "previous request cleanup pending" })
		state.curls[1].settle()
		state.curls[2].finish(Ports.success("queued"))
		helpers.assert_eq({ #queued_results, queued_results[1].body }, { 1, "queued" })
	end)

	helpers.it("is refused behind a transfer of unknown state", function()
		local _, state = Ports.new({ curl = function() error("spawn") end })
		state.start({ owned_api = false })
		local operation, results = state.admit({ prepare = never })
		helpers.assert_eq({ operation.started, results[1].error }, { false, "previous request cleanup pending" })
	end)

	helpers.it("is refused in silence, when it names a source, behind a cancelled request whose time is over", function()
		for _, late in ipairs({ 999, 1000 }) do
			local _, state = Ports.new()
			local cancelled = state.start({ owned_api = false })
			helpers.assert_eq(cancelled:request_cancel(), true)
			state.now = late
			local operation, results = state.admit({ authorized = function() return true end })
			helpers.assert_eq({ operation.started, operation:is_settled(), #results }, { late == 999, late == 1000, 0 })
			state.curls[1].settle()
			helpers.assert_eq(#state.curls, late == 999 and 2 or 1)
		end
	end)
end)

helpers.describe("managed HTTP: headers bound to each transfer", function()
	local HEADERS = { Accept = "text/plain" }

	--- Admits a request whose headers are bound by a port.
	--- @param bind function|nil The port; none when absent.
	--- @param before function|nil Called with the state before the start.
	--- @return table state
	--- @return table operation
	--- @return table results
	--- @return table token The token the admission prepared.
	local function bound(bind, before)
		local token = {}
		local _, state = Ports.new({ prepare_headers = bind and function(...) return bind(...) end or nil })
		if before then before(state) end
		local operation, results = state.admit({ prepare = function() return prepared({ prepared_headers = token }), nil, HEADERS end })
		return state, operation, results, token
	end

	helpers.it("hands curl the token bound to this transfer's own headers", function()
		local asked, answer = {}, {}
		local state, _, _, token = bound(function(...) asked = { n = select("#", ...), ... }; return answer end)
		helpers.assert_true(rawequal(state.curls[1].options.prepared_headers, answer))
		helpers.assert_true(asked.n == 2 and rawequal(asked[1], token) and rawequal(asked[2], HEADERS))
	end)

	helpers.it("starts nothing when they cannot be bound", function()
		for index, case in ipairs({
			{ false, "HTTP prepared headers unavailable" },
			{ function() error("bind") end, "HTTP prepared headers refused" },
			{ function() return nil end, "HTTP prepared headers refused" },
			{ function() return "text" end, "HTTP prepared headers refused" },
		}) do
			local state, operation, results = bound(case[1])
			helpers.assert_eq({ #state.curls, #results, results[1].error, operation:is_settled() }, { 0, 1, case[2], true }, "case " .. index)
		end
	end)

	helpers.it("takes the time the binding used off the budget", function()
		for _, case in ipairs({ { 400, 600 }, { 999, 1 }, { 1000, false } }) do
			local state
			local operation, results
			state, operation, results = bound(function(token) state.now = case[1]; return token end, function(built) state = built end)
			if case[2] then helpers.assert_eq(state.curls[1].options.timeout_ms, case[2])
			else helpers.assert_eq({ #state.curls, #results, results[1].error, operation:is_settled() }, { 0, 1, "timeout", true }) end
		end
	end)
end)

helpers.describe("managed HTTP: what one transfer leaves to the next", function()
	helpers.it("forgets the first hop's route, executable and receipt", function()
		local loader = Ports.redirects(function(input)
			return input.hops == 0 and Ports.follow(input, "https://next.invalid/") or { action = "terminal" }
		end)
		local _, state = Ports.new({ redirect = loader })
		state.route = { mode = "system" }
		local _, results = state.start({ follow_redirects = true })
		state.proxies[1].finish({ ok = true, curl_capabilities = { executable = "/usr/bin/curl", executable_observation = "owned-child",
			executable_identity = { size = 1 }, proxy_used = true, proxy_negotiate = true } })
		helpers.assert_eq(state.curls[1].options.curl_executable, "/usr/bin/curl")
		state.route = { mode = "direct" }
		state.curls[1].finish(Ports.failure({ status = 302 }))
		local options = state.curls[2].options
		helpers.assert_eq({ options.curl_executable or false, options.proxy_metrics_available, options.proxy_negotiate_available }, { false, false, false })
		helpers.assert_true(rawequal(options.proxy_selection, state.route))
		state.curls[2].finish(Ports.success())
		helpers.assert_nil(results[1].proxy_selection_receipt)
	end)

	helpers.it("cancels each transfer once when a stop is asked again from inside it", function()
		local coordinator, state = Ports.new()
		state.start({ owner = "first" }); state.start({ owner = "second" })
		local nested = {}
		for _, curl in ipairs(state.curls) do curl.on_cancel = function() nested[#nested + 1] = coordinator.shutdown() end end
		helpers.assert_eq(coordinator.shutdown(), false)
		helpers.assert_eq({ nested, state.curls[1].cancels, state.curls[2].cancels }, { { false, false }, 1, 1 })
	end)
end)

return helpers
