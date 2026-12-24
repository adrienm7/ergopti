--- tests/unit/ai/engine/runtime/test_runtime_repair_lifetime_mutation.lua

--- ==============================================================================
--- MODULE: Runtime Repair Lifetime Boundaries
--- DESCRIPTION:
--- Pins policy and port validation, the loopback origin, the busy and terminal
--- request receipts and the application lifetime of the shared runtime repair.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "ai.engine.local_servers.runtime_repair"
local previous = package.loaded[NAME]
local Repair = helpers.load_module(NAME)
package.loaded[NAME] = previous

local ORIGIN = "http://127.0.0.1:11434"
local BINARY = "/opt/ollama/bin/ollama"
local TIMEOUT, POLL = 1000, 100





-- ===================================
-- ===================================
-- ======= 1/ Controlled Ports =======
-- ===================================
-- ===================================

local function ready_receipt()
	return { ok = true, status = 200, body = '{"version":"0.24.0"}' }
end

--- A controller over manual ports. Every native operation stays open until the
--- case closes it, unless `w.hold[kind]` is unset and it is cancelled.
--- @param options table|nil Initial world fields.
--- @return table w
local function world(options)
	local w = { now = 0, source = true, app_source = true, runtime_source = true, installed = true,
		hold = {}, ops = {}, seen = {}, completed = 0 }
	for key, value in pairs(options or {}) do w[key] = value end
	w.snapshot = { origin = ORIGIN }
	w.proof = {}
	w.runtime = {
		current = function() return w.runtime_source end,
		executable = function() return w.binary_path or BINARY end,
	}

	local function op(kind, done)
		local result = { started = true, closed = false, listeners = {}, cancels = 0, done = done, kind = kind }
		function result:is_settled() return self.closed end
		function result:is_current()
			if w.on_is_current then w.on_is_current(self) end
			return not self.closed and self.current_answer ~= false
		end
		function result:is_running()
			if w.on_is_running then w.on_is_running(self) end
			return not self.closed and not self.exited
		end
		function result:on_settled(fn) self.listeners[#self.listeners + 1] = fn return true end
		function result:close()
			self.closed = true
			local listeners = self.listeners
			self.listeners = {}
			for _, fn in ipairs(listeners) do fn() end
		end
		function result:cancel()
			self.cancels = self.cancels + 1
			if not w.hold[kind] then self:close() end
			return self.closed
		end
		function result:answer(value)
			self.done(value)
			self:close()
		end
		if w.shape and w.shape[kind] then result = w.shape[kind](result) end
		w.ops[kind] = w.ops[kind] or {}
		table.insert(w.ops[kind], result)
		return result
	end
	w.op = op

	local ports = {}
	function ports.current(snapshot)
		if w.on_current then w.on_current(snapshot) end
		if w.current_answer ~= nil then return w.current_answer end
		return w.source
	end
	function ports.now_ms() return w.now end
	function ports.after(ms, done)
		local kind = w.ops.master and "retry" or "master"
		local timer = op(kind, done)
		timer.ms = ms
		return timer
	end
	function ports.resolve(snapshot)
		w.seen.resolve = snapshot
		if w.on_resolve then w.on_resolve() end
		if w.answer ~= nil then return w.answer end
		return w.installed and { status = "installed", runtime = w.runtime } or { status = "missing" }
	end
	function ports.install(snapshot, budget, current, done)
		w.seen.install = { snapshot, budget, current }
		return op("install", done)
	end
	function ports.verify(runtime, budget, current, fresh, done)
		w.seen.verify = { runtime, budget, current, fresh }
		local verified = op("verify", done)
		if not w.async_verify then verified:answer({ ok = true }) end
		return verified
	end
	function ports.start_service(binary, args, service_options, done)
		w.seen.service = { binary, args, service_options }
		return op("service", done)
	end
	function ports.probe(url, budget, current, done)
		w.seen.probe = { url, budget, current }
		return op("probe", done)
	end
	if w.with_network then
		function ports.network(budget, authorized, done)
			w.seen.network = { budget, authorized }
			return op("network", done)
		end
	end
	function ports.publish(snapshot, accept)
		w.seen.publish = snapshot
		w.accept = accept
		if w.publish then return w.publish(accept) end
		w.source = false
		return accept(w.proof)
	end
	function ports.app_capture(proof, snapshot, runtime, origin)
		w.seen.capture = { proof, snapshot, runtime, origin }
		if w.on_capture then w.on_capture() end
		if w.capture_answer ~= nil then return w.capture_answer end
		return proof
	end
	function ports.app_current(source, runtime, origin)
		w.seen.app_current = { source, runtime, origin }
		if w.on_app_current then w.on_app_current() end
		return w.app_source
	end
	function ports.compensate(snapshot)
		w.seen.compensate = snapshot
		w.compensations = (w.compensations or 0) + 1
		return w.restored
	end
	w.ports = ports
	w.controller = Repair.new(ports, { bootstrap_timeout_ms = TIMEOUT, poll_ms = POLL })

	function w:start(action, consent)
		if action == nil then action = "start" end
		if consent == nil then consent = true end
		self.request = self.controller:start(self.snapshot, action, consent, function(result)
			self.completed, self.result = self.completed + 1, result
		end)
		return self.request
	end
	function w:last(kind) return self.ops[kind] and self.ops[kind][#self.ops[kind]] end
	function w:count(kind) return self.ops[kind] and #self.ops[kind] or 0 end
	function w:ready() self:last("probe"):answer(ready_receipt()) end
	--- A repair driven all the way to an acknowledged running application.
	function w:running()
		self:start()
		self:ready()
		helpers.assert_eq(self.request.result.ok, true)
		return self.request
	end
	return w
end

local function refused(w, reason)
	helpers.assert_eq(w.request.result.ok, false)
	helpers.assert_eq(w.request.result.error, reason)
end





-- ===============================
-- ===============================
-- ======= 2/ Construction =======
-- ===============================
-- ===============================

helpers.describe("runtime repair — policy, ports and origin", function()
	local function refusal(ports, policy)
		local ok, err = pcall(Repair.new, ports, policy)
		helpers.assert_eq(ok, false, "construction must be refused")
		return tostring(err)
	end

	helpers.it("refuses a policy that is not two positive safe integers", function()
		local ports = world().ports
		for _, bad in ipairs({ 0, -1, 1.5, "10", 9007199254740992 }) do
			for _, policy in ipairs({ { bootstrap_timeout_ms = bad, poll_ms = 1 },
				{ bootstrap_timeout_ms = 1, poll_ms = bad } }) do
				helpers.assert_true(refusal(ports, policy):find("runtime policy invalid", 1, true) ~= nil)
			end
		end
		helpers.assert_true(refusal(ports, nil):find("runtime policy invalid", 1, true) ~= nil)
		helpers.assert_true(refusal(nil, { bootstrap_timeout_ms = 1, poll_ms = 1 })
			:find("runtime policy invalid", 1, true) ~= nil)
		local controller = Repair.new(ports, { bootstrap_timeout_ms = 1, poll_ms = 9007199254740991 })
		helpers.assert_eq(controller:app_status(), "absent")
	end)

	helpers.it("names each missing port, the network port alone being optional", function()
		for _, key in ipairs({ "current", "resolve", "install", "verify", "start_service", "probe", "after",
			"now_ms", "publish", "app_capture", "app_current", "compensate" }) do
			local ports = world().ports
			ports[key] = nil
			local message = refusal(ports, { bootstrap_timeout_ms = 1, poll_ms = 1 })
			helpers.assert_true(message:find("runtime port missing: " .. key, 1, true) ~= nil, message)
		end
	end)

	helpers.it("returns the origin with its host and port", function()
		local origin, host = Repair.loopback_origin("http://127.0.0.1:65535")
		helpers.assert_eq(origin, "http://127.0.0.1:65535")
		helpers.assert_eq(host, "127.0.0.1:65535")
		origin, host = Repair.loopback_origin("http://[::1]:1")
		helpers.assert_eq(origin, "http://[::1]:1")
		helpers.assert_eq(host, "[::1]:1")
	end)

	helpers.it("refuses everything else", function()
		for _, origin in ipairs({ "http://127a0a0a1:80", "xhttp://127.0.0.1:80", "xhttp://[::1]:80",
			"http://[::1]:080", "http://[::1]:80/", "http://[::1]:65536", "http://[::2]:80", "http://::1:80",
			"http://127.0.0.1:", 11434, false }) do
			helpers.assert_nil(Repair.loopback_origin(origin), tostring(origin))
		end
		helpers.assert_nil(Repair.loopback_origin(nil))
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Request Receipts =======
-- ===================================
-- ===================================

helpers.describe("runtime repair — busy and terminal request receipts", function()
	helpers.it("a busy request is settled, inert and answers its observers", function()
		local w = world()
		w:start()
		local busy = w.controller:start(w.snapshot, "start", true)
		helpers.assert_eq(busy.started, false)
		helpers.assert_eq(busy.result.ok, false)
		helpers.assert_eq(busy.result.error, "runtime_owner_busy")
		helpers.assert_eq(busy:is_settled(), true)
		helpers.assert_eq(busy:cancel(), true)
		helpers.assert_eq(busy:retry_cleanup(), true)
		helpers.assert_eq(busy:on_result("x"), false)
		helpers.assert_eq(busy:on_settled(nil), false)
		local settled = 0
		helpers.assert_eq(busy:on_settled(function() settled = settled + 1 end), true)
		helpers.assert_eq(settled, 1)
		helpers.assert_eq(busy:on_settled(function() error("x") end), true)
		helpers.assert_nil(busy.observer_error)
		helpers.assert_eq(busy:on_result(function() error("x") end), true)
		helpers.assert_eq(busy.observer_error, "runtime_observer_refused")
		helpers.assert_eq(w:count("service"), 1, "the busy request acquired nothing")
	end)

	helpers.it("an acknowledged application also refuses a second repair", function()
		local w = world()
		w:running()
		w.source = true
		local busy = w.controller:start(w.snapshot, "start", true)
		helpers.assert_eq(busy.result.error, "runtime_owner_busy")
	end)

	helpers.it("queues observers until the verdict and the settlement, once each", function()
		local w = world()
		local request = w:start()
		local verdicts, settled = {}, 0
		helpers.assert_eq(request:on_result(1), false)
		helpers.assert_eq(request:on_settled("x"), false)
		helpers.assert_eq(request:on_result(function(result) verdicts[#verdicts + 1] = result end), true)
		helpers.assert_eq(request:on_settled(function() settled = settled + 1 end), true)
		helpers.assert_eq(#verdicts, 0)
		helpers.assert_eq(settled, 0)
		helpers.assert_eq(request.started, true)
		w:ready()
		helpers.assert_eq(#verdicts, 1)
		helpers.assert_true(verdicts[1] == request.result)
		helpers.assert_eq(settled, 1)
		request:on_result(function(result) verdicts[#verdicts + 1] = result end)
		request:on_settled(function() settled = settled + 1 end)
		helpers.assert_eq(#verdicts, 2)
		helpers.assert_eq(settled, 2)
		helpers.assert_eq(request:retry_cleanup(), true)
		helpers.assert_eq(request:cancel(), true)
		helpers.assert_nil(request.observer_error)
		helpers.assert_eq(w.completed, 1)
	end)

	helpers.it("records a throwing observer without losing the verdict", function()
		local w = world()
		local request = w:start()
		request:on_result(function() error("observer") end)
		w:ready()
		helpers.assert_eq(request.observer_error, "runtime_observer_refused")
		helpers.assert_eq(request.result.ok, true)
		helpers.assert_eq(w.completed, 1)
	end)

	helpers.it("succeeds without a completion callback", function()
		local w = world()
		local request = w.controller:start(w.snapshot, "start", true)
		w:ready()
		helpers.assert_eq(request.result.ok, true)
		helpers.assert_nil(request.observer_error)
	end)

	helpers.it("reports a settled failure to the caller while its source is current", function()
		local w = world({ answer = { status = "weird" } })
		w:start()
		helpers.assert_eq(w.completed, 1)
		helpers.assert_true(w.result == w.request.result)
		refused(w, "runtime_binary_unavailable")
		helpers.assert_eq(w.request.started, false)
	end)

	helpers.it("names pending cleanup and clears it once the debt closes", function()
		local w = world()
		w.hold.probe = true
		local request = w:start()
		helpers.assert_eq(request:cancel(), false)
		helpers.assert_eq(request.cleanup_error, "runtime_cleanup_pending")
		local cancels = w:last("probe").cancels
		helpers.assert_eq(request:retry_cleanup(), false)
		helpers.assert_true(w:last("probe").cancels > cancels, "the retry cancels the debt again")
		w:last("probe"):close()
		helpers.assert_eq(request:is_settled(), true)
		helpers.assert_nil(request.cleanup_error)
		helpers.assert_eq(request:retry_cleanup(), true)
		helpers.assert_eq(w.completed, 0)
	end)

	helpers.it("a second cancellation keeps the first verdict", function()
		local w = world()
		w.hold.probe = true
		local request = w:start()
		local verdicts = 0
		request:on_result(function() verdicts = verdicts + 1 end)
		w.source = false
		w:last("probe").done({ ok = false })
		refused(w, "runtime_source_changed")
		local first = request.result
		request:cancel()
		helpers.assert_true(request.result == first)
		helpers.assert_eq(request.result.error, "runtime_source_changed")
		helpers.assert_eq(verdicts, 1)
	end)
end)





-- =======================================
-- =======================================
-- ======= 4/ Application Lifetime =======
-- =======================================
-- =======================================

helpers.describe("runtime repair — application lifetime", function()
	helpers.it("is absent, idle and debt free before any start", function()
		local w = world()
		helpers.assert_eq(w.controller:app_status(), "absent")
		helpers.assert_eq(w.controller:stop_app(), true)
		helpers.assert_eq(w.controller:has_debt(), false)
	end)

	helpers.it("has debt while repairing and none once running", function()
		local w = world()
		w:start()
		helpers.assert_eq(w.controller:has_debt(), true)
		w:ready()
		helpers.assert_eq(w.controller:has_debt(), false)
	end)

	helpers.it("retires the application when any live witness is not exactly true", function()
		local breakers = {
			function(w) w.app_source = 1 end,
			function(w) w.runtime_source = "yes" end,
			function(w) w.on_app_current = function() error("app") end end,
			function(w) w:last("service").exited = true end,
			function(w) w.on_is_running = function(service) service.exited = true end end,
		}
		for index, breaker in ipairs(breakers) do
			local w = world()
			w:running()
			helpers.assert_eq(w.controller:app_status(), "running")
			w.hold.service = true
			breaker(w)
			helpers.assert_eq(w.controller:app_status(), "retiring", "breaker " .. index)
			helpers.assert_eq(w.controller:has_debt(), true)
		end
	end)

	helpers.it("proves the application with the captured source, runtime and origin", function()
		local w = world()
		w:running()
		w.seen.app_current = nil
		helpers.assert_eq(w.controller:app_status(), "running")
		helpers.assert_true(w.seen.app_current[1] == w.proof)
		helpers.assert_true(w.seen.app_current[2] == w.runtime)
		helpers.assert_eq(w.seen.app_current[3], ORIGIN)
	end)

	helpers.it("does not cancel an already closed service", function()
		local w = world()
		w:running()
		local service = w:last("service")
		service.closed = true
		helpers.assert_eq(w.controller:stop_app(), true)
		helpers.assert_eq(service.cancels, 0)
		helpers.assert_eq(w.controller:app_status(), "absent")
	end)

	helpers.it("reports the stop verdict and survives a throwing cancel", function()
		local w = world()
		w:running()
		local service = w:last("service")
		service.cancels = 0
		w.controller:stop_app()
		helpers.assert_eq(service.cancels, 1)
		local other = world({ shape = { service = function(op)
			op.cancel = function() error("cancel") end
			return op
		end } })
		other:running()
		helpers.assert_eq(other.controller:stop_app(), false)
		helpers.assert_eq(other.controller:app_status(), "retiring")
	end)

	helpers.it("frees the owner as soon as the application's service settles", function()
		local w = world()
		w:running()
		w:last("service"):close()
		local receipt = w.controller:capture_response()
		helpers.assert_eq(w.controller:response_current(receipt, ORIGIN), true, "absence, without a status poll")
		w.source = true
		helpers.assert_nil(w:start().result, "a successor is admitted")
	end)

	helpers.it("reports retiring when the status check sees a successor take over", function()
		local w = world()
		w:running()
		w.on_app_current = function()
			w.on_app_current = nil
			w.controller:stop_app()
			w.source = true
			w:start()
			w:ready()
		end
		helpers.assert_eq(w.controller:app_status(), "retiring")
		helpers.assert_eq(w.controller:app_status(), "running")
	end)

	helpers.it("withdraws the service authority when the application check stops it", function()
		local w = world()
		w:running()
		w.hold.service = true
		w.on_app_current = function() w.on_app_current = nil; w.controller:stop_app() end
		helpers.assert_eq(w.seen.service[3].authorized(), false)
	end)

	helpers.it("retires the application on the service's own exit", function()
		local w = world()
		w:running()
		w:last("service"):close()
		helpers.assert_eq(w.controller:app_status(), "absent")
		helpers.assert_eq(w.controller:has_debt(), false)
	end)
end)





-- ====================================
-- ====================================
-- ======= 5/ Response Receipts =======
-- ====================================
-- ====================================

helpers.describe("runtime repair — response receipts", function()
	helpers.it("authenticates absence only while no repair is in flight", function()
		local w = world()
		local absent = w.controller:capture_response()
		helpers.assert_eq(w.controller:response_current(absent, "anything"), true)
		helpers.assert_eq(w.controller:response_current({}, ORIGIN), false)
		helpers.assert_eq(w.controller:response_current(nil, ORIGIN), false)
		w:start()
		helpers.assert_eq(w.controller:response_current(absent, ORIGIN), false, "sequence moved")
		helpers.assert_eq(w.controller:response_current(w.controller:capture_response(), ORIGIN), false)
	end)

	helpers.it("an in-flight absence receipt never vouches for the promoted application", function()
		local w = world()
		w:start()
		local receipt = w.controller:capture_response()
		w:ready()
		helpers.assert_eq(w.controller:app_status(), "running")
		helpers.assert_eq(w.controller:response_current(receipt, ORIGIN), false)
	end)

	helpers.it("expires an absence receipt once a repair has run and failed", function()
		local w = world({ answer = { status = "weird" } })
		local before = w.controller:capture_response()
		w:start()
		helpers.assert_eq(w.controller:response_current(before, ORIGIN), false)
		helpers.assert_eq(w.controller:response_current(w.controller:capture_response(), ORIGIN), true)
	end)

	local function captured()
		local w = world()
		w:running()
		local receipt = w.controller:capture_response()
		return w, receipt, w:last("service")
	end

	helpers.it("authenticates the running application for its own origin only", function()
		local w, receipt = captured()
		helpers.assert_eq(w.controller:response_current(receipt, ORIGIN), true)
		helpers.assert_eq(w.controller:response_current(receipt, "http://127.0.0.1:1"), false)
		helpers.assert_eq(w.controller:app_status(), "running", "observing retires nothing")
		w.controller:stop_app()
		helpers.assert_eq(w.controller:response_current(receipt, ORIGIN), false)
	end)

	helpers.it("refuses a stale or unproven service without stopping it", function()
		local breakers = {
			function(w) w.app_source = false end,
			function(w) w.runtime_source = false end,
			function(_, service) service.current_answer = false end,
			function(_, service) service.exited = true end,
		}
		for index, breaker in ipairs(breakers) do
			local w, receipt, service = captured()
			breaker(w, service)
			helpers.assert_eq(w.controller:response_current(receipt, ORIGIN), false, "breaker " .. index)
			helpers.assert_eq(service.cancels, 0)
		end
	end)

	helpers.it("refuses when an observer stops the application mid-check", function()
		for _, hook in ipairs({ "on_app_current", "on_is_current", "on_is_running" }) do
			local w, receipt = captured()
			w.hold.service = true
			w[hook] = function() w[hook] = nil; w.controller:stop_app() end
			helpers.assert_eq(w.controller:response_current(receipt, ORIGIN), false, hook)
		end
	end)
end)
