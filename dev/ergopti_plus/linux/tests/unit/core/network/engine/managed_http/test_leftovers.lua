--- tests/unit/core/network/engine/managed_http/test_leftovers.lua

--- ==============================================================================
--- MODULE: Managed HTTP Leftovers of an Ended Stage
--- DESCRIPTION:
--- What stays behind when a stage, a start or a request is over: a late word of
--- its child, a timer still closing, a source that changed its mind, a request
--- that was replaced. None of it reaches the caller, a later stage or the
--- memory of the process.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.managed_http_coordinator_ports")

--- A coordinator whose first transfer moves to another URL, looked up by the desktop.
--- @return table coordinator
--- @return table state
local function moving()
	local loader = Ports.redirects(function(input)
		return input.hops == 0 and Ports.follow(input, "https://next.invalid/") or { action = "terminal" }
	end)
	local coordinator, state = Ports.new({ redirect = loader })
	return coordinator, state
end

helpers.describe("managed HTTP: a lookup that is over speaks no more", function()
	helpers.it("neither its late answer nor its late timeout reaches the transfer after it", function()
		local _, state = Ports.new()
		state.route = { mode = "system" }
		local operation, results = state.start()
		state.proxies[1].finish({ ok = true })
		state.proxies[1].options.on_native_terminal({ ok = false, error = "proxy-lookup-timeout" })
		helpers.assert_eq({ #results, state.curls[1].cancels }, { 0, 0 }, "a late timeout")
		state.proxies[1].done({ ok = true })
		state.curls[1].settle()
		helpers.assert_eq({ results[1].error, operation:is_settled() }, { "managed-http-completion-missing", true }, "a late answer")
	end)

	helpers.it("a second lookup that answers nothing is not answered by the transfer before it", function()
		local _, state = moving()
		local _, results = state.start({ follow_redirects = true })
		state.route = { mode = "system" }
		state.curls[1].finish(Ports.failure({ status = 302 }))
		state.proxies[1].settle()
		helpers.assert_eq({ #results, results[1].error, #state.curls }, { 1, "managed-http-completion-missing", 1 })
	end)

	helpers.it("a cancellation between two hops leaves the retired transfer alone", function()
		local _, state = moving()
		local operation, results = state.start({ follow_redirects = true })
		state.on_environment = function() operation:cancel() end
		state.curls[1].finish(Ports.failure({ status = 302 }))
		helpers.assert_eq({ state.curls[1].cancels, #results, operation:is_settled() }, { 0, 0, true })
	end)

	helpers.it("a source withdrawn during the lookup starts no transfer", function()
		local _, state = Ports.new()
		state.route = { mode = "system" }
		local allowed = true
		local operation, results = state.admit({ authorized = function() return allowed end })
		allowed = false
		state.proxies[1].finish({ ok = true })
		helpers.assert_eq({ #state.curls, #results, operation:is_settled() }, { 0, 0, true })
	end)
end)

helpers.describe("managed HTTP: the first word of a boolean request", function()
	helpers.it("names the route it took, for an answer and for a timeout", function()
		for _, ending in ipairs({ "answer", "timeout" }) do
			local _, state = Ports.new()
			state.route = { mode = "system" }
			local route
			state.start({ owned_api = false }, { done = function(result) route = result.proxy_selection_receipt end })
			state.proxies[1].finish({ ok = true, backend = "desktop" })
			if ending == "answer" then state.curls[1].logical(Ports.success())
			else state.now = 1000; state.deadlines[1].expire() end
			helpers.assert_eq({ route.proxy_resolution_status, route.native_backend, #state.reports }, { "direct", "desktop", 0 }, ending)
		end
	end)

	helpers.it("is said once, and to nobody after a cancellation, when the timer ends as it is made", function()
		for _, case in ipairs({ { "expire", 1 }, { "cancel", 0 } }) do
			local coordinator, state = Ports.new()
			state.on_deadline = function(item)
				item.child.started = false
				if case[1] == "expire" then item.expire() else coordinator.shutdown() end
			end
			local operation, results = state.start({ owned_api = false })
			helpers.assert_eq({ #results, operation:is_settled(), #state.curls }, { case[2], true, 0 }, case[1])
		end
	end)

	helpers.it("a piece it was given is no failure to report", function()
		local _, state = Ports.new()
		state.start({ buffered = false }, { chunk = function() end })
		state.curls[1].chunk("piece")
		helpers.assert_eq(#state.reports, 0)
	end)
end)

helpers.describe("managed HTTP: a timer it cannot watch", function()
	helpers.it("is owed for good: no cancellation settles it and nothing follows it", function()
		for _, fault in ipairs({ "refuse_observer", "observer_error" }) do
			local coordinator, state = Ports.new()
			state.on_deadline = function(item) item[fault] = true end
			local operation = state.start()
			helpers.assert_eq({ operation:request_cancel(), operation:is_settled(), coordinator.shutdown(), #state.curls },
				{ false, false, false, 0 }, fault)
		end
	end)

	helpers.it("a transfer that cannot be stopped is not believed when it says it is over", function()
		local over = { is_settled = function() return true end, on_settled = function(_, listener) listener(); return true end }
		local lookup = { is_settled = function() return true end, on_settled = function(listener) listener(); return true end }
		for name, ports in pairs({ curl = { curl = function() return over end }, proxy = { proxy = { lookup_owned = function() return lookup end } } }) do
			local coordinator, state = Ports.new(ports)
			if name == "proxy" then state.route = { mode = "system" } end
			local operation, results = state.start()
			helpers.assert_eq({ #state.reports, #results, operation:is_settled(), coordinator.shutdown() }, { 1, 0, false, false }, name)
		end
	end)
end)

helpers.describe("managed HTTP: what an output's lease is told", function()
	--- Runs one moved archive; the lease asks whether the request may go on.
	--- @param now number The clock when the first transfer ends.
	--- @param ask function Called with the lease's question and the source.
	local function leased(now, ask)
		local source, answer = { allowed = true }, nil
		local loader = Ports.redirects(function(input)
			return input.hops == 0 and Ports.follow(input, "https://next.invalid/") or { action = "terminal" }
		end)
		local _, state = Ports.new({ redirect = loader, output = { next = function(target, _, _, _, may_go_on)
			answer = ask(may_go_on, source)
			return target
		end } })
		state.admit({ authorized = function() return source.allowed end },
			{ output_target = {}, buffered = false, archive_redirects = true })
		state.now = now
		state.curls[1].finish(Ports.failure({ status = 302 }))
		return answer
	end

	helpers.it("yes until the last millisecond, no once the source says no", function()
		helpers.assert_eq(leased(999, function(may_go_on) return may_go_on() end), true)
		helpers.assert_eq(leased(0, function(may_go_on, source) source.allowed = false; return may_go_on() end), false)
	end)
end)

helpers.describe("managed HTTP: a replacement that ends as its timer is made", function()
	for _, ending in ipairs({ "cancelled by a third request", "expired" }) do
		helpers.it("leaves the running request alone: " .. ending, function()
			local coordinator, state = Ports.new()
			local _, results = state.start({ owned_api = false })
			local third
			state.on_deadline = function(item)
				if ending == "expired" then item.expire() else _, third = state.start({ owned_api = false }) end
			end
			local successor = state.admit({}, { owned_api = false })
			helpers.assert_eq({ successor.started, state.curls[1].cancels, #state.curls }, { false, 0, 1 })
			if third then helpers.assert_eq(third[1].error, "previous request cleanup pending") end
			state.curls[1].finish(Ports.success())
			helpers.assert_eq({ #results, results[1].ok, coordinator.shutdown() }, { 1, true, true })
		end)
	end
end)

helpers.describe("managed HTTP: a replacement that is refused", function()
	helpers.it("leaves the running request active while its own timer still closes", function()
		for _, method in ipairs({ "start", "admit" }) do
			local coordinator, state = Ports.new()
			state.start({ owned_api = false })
			state.curls[1].refuse, state.hold_deadlines = true, true
			local refused, results
			if method == "start" then refused, results = state.start({ owned_api = false })
			else refused, results = state.admit({}, { owned_api = false }) end
			helpers.assert_eq({ refused.started, coordinator.is_active(Ports.OWNER) }, { false, true }, method)
			for _, item in ipairs(state.deadlines) do if item ~= state.deadlines[1] then item.settle() end end
			helpers.assert_eq({ #results, results[1].error, refused:is_settled(), #state.curls },
				{ 1, "previous request cancellation failed", true, 1 }, method)
		end
	end)
end)

helpers.describe("managed HTTP: the memory a finished request keeps", function()
	--- Whether something is still held once nothing else holds it.
	--- @param make function Returns the kept handle, the thing to watch and the ports' own notes.
	--- @return boolean
	local function held(make)
		local watched = setmetatable({}, { __mode = "k" })
		local kept, thing, state = make()
		watched[thing] = true
		for name in pairs(state) do state[name] = nil end
		thing = nil
		collectgarbage(); collectgarbage()
		return next(watched) ~= nil, kept
	end

	helpers.it("is not the request that replaced it, nor the one it waited behind, nor its listeners", function()
		helpers.assert_eq((held(function()
			local _, state = Ports.new()
			local first = state.start({ owned_api = false })
			local body = {}
			state.start({ owned_api = false }, { done = function() return body end })
			for index = 1, 2 do state.curls[index].finish(Ports.success()) end
			return first, body, state
		end)), false, "its replacement")
		helpers.assert_eq((held(function()
			local _, state = Ports.new()
			local body = {}
			state.start({ owned_api = false }, { done = function() return body end })
			local queued = state.start({ owned_api = false })
			queued:cancel()
			state.curls[1].finish(Ports.success())
			return queued, body, state
		end)), false, "the request before it")
		helpers.assert_eq((held(function()
			local _, state = Ports.new()
			local operation, body = state.start(), {}
			operation:on_settled(function() return body end)
			state.curls[1].finish(Ports.success())
			return operation, body, state
		end)), false, "its listeners")
	end)
end)

helpers.describe("managed HTTP: a file taken up again", function()
	helpers.it("is not taken up once the timer has fired, even before the clock agrees", function()
		local resume, seen = Ports.resumption()
		seen.bytes = 30
		local _, state = Ports.new({ resume = resume })
		seen.state = state
		function resume.held() return 0, 30 end
		local operation, results = state.start({ output_path = "/tmp/never-written", max_download_bytes = 100 })
		state.deadlines[1].expire()
		state.curls[1].finish(Ports.broken())
		helpers.assert_eq({ #seen.waits, #results, results[1].error, operation:is_settled() }, { 0, 1, "timeout", true })
	end)

	helpers.it("is completed once, by the attempt that ends it", function()
		local resume, seen = Ports.resumption()
		seen.bytes = 30
		local completed, complete = 0, resume.complete
		function resume:complete(...) completed = completed + 1; return complete(self, ...) end
		local _, state = Ports.new({ resume = resume, output = {
			next = function(target) return target end, complete = function() return {} end } })
		seen.state = state
		local _, results = state.start({ output_target = {}, max_download_bytes = 100, buffered = false })
		state.curls[1].finish(Ports.broken())
		helpers.assert_eq({ completed, #seen.waits }, { 0, 1 })
		seen.waits[1].elapse()
		state.curls[2].finish(Ports.success())
		helpers.assert_eq({ completed, #results, results[1].ok }, { 1, 1, true })
	end)
end)

return helpers
