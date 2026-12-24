--- tests/unit/ai/engine/runtime/test_runtime_repair_stages_mutation.lua

--- ==============================================================================
--- MODULE: Runtime Repair Stage Boundaries
--- DESCRIPTION:
--- Pins the inputs, port arguments and refusal names of admission and of each
--- acquisition stage of the shared runtime repair.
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





-- ============================
-- ============================
-- ======= 2/ Admission =======
-- ============================
-- ============================

helpers.describe("runtime repair — admission", function()
	local function inert(w, reason)
		refused(w, reason)
		helpers.assert_eq(w.request:is_settled(), true)
		helpers.assert_eq(w:count("master"), 0)
		helpers.assert_eq(w:count("service"), 0)
		helpers.assert_eq(w.controller:has_debt(), false)
	end

	helpers.it("requires an exact consent, action and loopback snapshot", function()
		for _, case in ipairs({ { "start", 1 }, { "start", "yes" }, { "start", false }, { "pull", true },
			{ false, true } }) do
			local w = world()
			w:start(case[1], case[2])
			inert(w, "runtime_explicit_choice_invalid")
		end
		local remote = world()
		remote.snapshot.origin = "http://example.com:11434"
		remote:start()
		inert(remote, "runtime_explicit_choice_invalid")
		local none = world()
		local request = none.controller:start(nil, "start", true)
		helpers.assert_eq(request.result.error, "runtime_explicit_choice_invalid")
	end)

	helpers.it("requires the source port to answer exactly true", function()
		for _, answer in ipairs({ 1, "true", false }) do
			local w = world({ current_answer = answer })
			w:start()
			inert(w, "runtime_source_changed")
		end
		local thrown = world({ on_current = function() error("source") end })
		thrown:start()
		inert(thrown, "runtime_source_changed")
	end)

	helpers.it("refuses a snapshot whose origin drifts inside the source check", function()
		local w = world()
		w:start()
		local current = w.seen.probe[3]
		w.on_current = function(snapshot) snapshot.origin = "http://127.0.0.1:1" end
		helpers.assert_eq(current(), false)
	end)

	helpers.it("withholds the completion callback once the source moved on", function()
		local w = world()
		w:start()
		w.source = false
		w:ready()
		refused(w, "runtime_source_changed")
		helpers.assert_eq(w.completed, 0)
	end)

	helpers.it("passes the snapshot to the source and resolver ports", function()
		local seen
		local w = world()
		w.on_current = function(snapshot) seen = snapshot end
		w:start()
		helpers.assert_true(seen == w.snapshot)
		helpers.assert_true(w.seen.resolve == w.snapshot)
	end)

	helpers.it("arms the master timer with the whole bootstrap budget", function()
		local w = world()
		w:start()
		helpers.assert_eq(w:last("master").ms, TIMEOUT)
	end)

	helpers.it("retains an unknown budget acquisition forever", function()
		local broken = world()
		broken.now = -1
		broken:start()
		refused(broken, "runtime_budget_acquisition_unknown")
		helpers.assert_eq(broken.request:is_settled(), false)
		helpers.assert_eq(broken.request:retry_cleanup(), false)
		helpers.assert_eq(broken.controller:has_debt(), true)
	end)

	helpers.it("installs only for a download of a missing binary", function()
		for _, case in ipairs({ { "start", { status = "missing" } }, { "download", { status = "broken" } },
			{ "download", "missing" } }) do
			local w = world({ answer = case[2] })
			w:start(case[1])
			refused(w, "runtime_binary_unavailable")
			helpers.assert_eq(w:count("install"), 0)
		end
	end)

	helpers.it("requires a complete installed descriptor", function()
		local bad = {
			{ status = "installed" },
			{ status = "installed", runtime = "path" },
			{ status = "installed", runtime = { executable = function() return BINARY end } },
			{ status = "installed", runtime = { current = function() return true end } },
			{ status = "installed", runtime = { current = function() return 1 end,
				executable = function() return BINARY end } },
		}
		for _, answer in ipairs(bad) do
			local w = world({ answer = answer })
			w:start()
			refused(w, "runtime_installed_descriptor_unavailable")
			helpers.assert_eq(w:count("verify"), 0)
		end
	end)

	helpers.it("requires an absolute, NUL-free executable path", function()
		for _, path in ipairs({ "ollama", "", "/opt/oll\0ama", 7 }) do
			local w = world({ binary_path = path })
			w:start()
			refused(w, "runtime_source_changed")
			helpers.assert_eq(w:count("verify"), 0)
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Stage Ports =======
-- ==============================
-- ==============================

helpers.describe("runtime repair — stage ports and refusals", function()
	local function installing()
		local w = world({ installed = false })
		w:start("download")
		return w
	end

	helpers.it("hands the installer the snapshot, budget and live authority", function()
		local w = installing()
		local snapshot, budget, current = unpack(w.seen.install)
		helpers.assert_true(snapshot == w.snapshot)
		helpers.assert_eq(budget.remaining_ms(), TIMEOUT)
		helpers.assert_eq(current(), true)
		w.source = false
		helpers.assert_eq(current(), false)
	end)

	helpers.it("names the install evidence exactly", function()
		local receipt = { kind = "transfer" }
		local cases = {
			{ false, "install_receipt_missing" },
			{ { ok = false }, "install_receipt_missing" },
			{ { ok = 1, error = "odd" }, "odd" },
			{ { ok = false, error = 5, detail = "why" }, "install_receipt_missing why" },
			{ { ok = false, error = "e", detail = "" }, "e" },
			{ { ok = false, error = "e", detail = 5, failure_receipt = receipt }, "e" },
			{ { ok = false, error = "e", failure_receipt = "text" }, "e" },
		}
		for index, case in ipairs(cases) do
			local w = installing()
			w:last("install"):answer(case[1])
			refused(w, "runtime_install_failed")
			helpers.assert_eq(w.request.result.install_failure, case[2])
			helpers.assert_true(w.request.result.failure_receipt == (index == 6 and receipt or nil))
		end
		local silent = installing()
		silent:last("install"):close()
		helpers.assert_eq(silent.request.result.install_failure, "install_receipt_missing")
	end)

	helpers.it("keeps only the first install completion", function()
		local w = installing()
		local install = w:last("install")
		w.installed = true
		install.done({ ok = false, error = "first" })
		install.done({ ok = true })
		install:close()
		helpers.assert_eq(w.request.result.install_failure, "first")
	end)

	helpers.it("shares one budget with the stages and cancels it with the refusal name", function()
		local w = installing()
		local budget = w.seen.install[2]
		w:last("install"):answer({ ok = false })
		helpers.assert_eq(budget.reason(), "runtime_install_failed")
		helpers.assert_eq(w:last("master").closed, true)
		helpers.assert_eq(w.request:is_settled(), true)
	end)

	helpers.it("names each unknown native acquisition and retains it", function()
		local function broken(method)
			return function(op)
				if method then op[method] = nil return op end
				return "not an operation"
			end
		end
		local cases = {
			{ "install", "runtime_installer_acquisition_unknown", { installed = false }, "download" },
			{ "verify", "runtime_verify_acquisition_unknown", { async_verify = true } },
			{ "network", "runtime_network_acquisition_unknown", { with_network = true } },
			{ "probe", "runtime_http_acquisition_unknown", {} },
			{ "service", "runtime_service_unavailable", {} },
		}
		for _, case in ipairs(cases) do
			for _, method in ipairs({ false, "cancel", "is_settled", "on_settled" }) do
				local options = { shape = { [case[1]] = broken(method) } }
				for key, value in pairs(case[3]) do options[key] = value end
				local w = world(options)
				w:start(case[4])
				refused(w, case[2])
				helpers.assert_eq(w.request:is_settled(), false, case[1])
				helpers.assert_eq(w.controller:has_debt(), true)
			end
		end
		local timer = world()
		timer:start()
		timer.shape = { retry = broken(false) }
		timer:last("probe"):answer({ ok = false })
		refused(timer, "runtime_timer_acquisition_unknown")
		helpers.assert_eq(timer.request:is_settled(), false)
	end)

	helpers.it("records a refused settlement registration", function()
		for _, registration in ipairs({ function() return 1 end, function() error("x") end }) do
			local w = world({ shape = { probe = function(op) op.on_settled = registration return op end } })
			w:start()
			helpers.assert_eq(w.request.observer_error, "runtime_settlement_observer_refused")
		end
	end)

	helpers.it("requires a started service with both live proofs", function()
		local cases = {
			function(op) op.started = 1 return op end,
			function(op) op.is_current = nil return op end,
			function(op) op.is_running = nil return op end,
			function(op) op.current_answer = false return op end,
			function(op) op.exited = true return op end,
		}
		for index, shape in ipairs(cases) do
			local w = world({ shape = { service = shape } })
			w:start()
			refused(w, "runtime_service_unavailable")
			helpers.assert_eq(w:count("probe"), 0, "case " .. index)
			helpers.assert_eq(w.request.started, false)
		end
	end)

	helpers.it("hands the service its exact options and a revocable authority", function()
		local w = world()
		w:start()
		local binary, args, options = unpack(w.seen.service)
		helpers.assert_eq(binary, BINARY)
		helpers.assert_eq(#args, 1)
		helpers.assert_eq(args[1], "serve")
		helpers.assert_eq(options.origin, ORIGIN)
		helpers.assert_eq(options.host, "127.0.0.1:11434")
		helpers.assert_eq(options.timeout_ms, false)
		helpers.assert_eq(options.owner, "ollama-runtime-1")
		helpers.assert_eq(options.authorized(), true)
		w.runtime_source = false
		helpers.assert_eq(options.authorized(), false)
		w.runtime_source, w.source = true, false
		helpers.assert_eq(options.authorized(), false)
	end)

	helpers.it("retires the in-flight probe when the provisional service settles", function()
		local w = world()
		w:start()
		w:last("service"):close()
		refused(w, "runtime_service_unavailable")
		helpers.assert_eq(w:last("probe").cancels, 1)
	end)

	helpers.it("numbers each repair's service owner", function()
		local w = world()
		w:start()
		w.request:cancel()
		w:start()
		helpers.assert_eq(w.seen.service[3].owner, "ollama-runtime-2")
	end)

	helpers.it("keeps the authority on the application witnesses after promotion", function()
		local w = world()
		w:running()
		local authorized = w.seen.service[3].authorized
		helpers.assert_eq(w.source, false, "the writer consumed the request source")
		helpers.assert_eq(authorized(), true)
		w.app_source = false
		helpers.assert_eq(authorized(), false)
		w.app_source = true
		w.controller:stop_app()
		helpers.assert_eq(authorized(), false)
	end)

	helpers.it("probes the version path with the budget and live authority", function()
		local w = world()
		w:start()
		local url, budget, current = unpack(w.seen.probe)
		helpers.assert_eq(url, ORIGIN .. "/api/version")
		helpers.assert_eq(budget.remaining_ms(), TIMEOUT)
		helpers.assert_eq(current(), true)
		w.snapshot.origin = "http://127.0.0.1:1"
		helpers.assert_eq(current(), false)
	end)

	helpers.it("verifies the descriptor and marks only a fresh install", function()
		local w = world({ async_verify = true })
		w:start()
		helpers.assert_true(w.seen.verify[1] == w.runtime)
		helpers.assert_eq(w.seen.verify[2].remaining_ms(), TIMEOUT)
		helpers.assert_eq(w.seen.verify[3](), true)
		helpers.assert_eq(w.seen.verify[4], false)
	end)

	helpers.it("refuses any verification short of an exact delivered success", function()
		local cases = { { { ok = 1 }, "runtime_seal_refused" }, { false, "runtime_seal_refused" },
			{ { ok = false, error = 9 }, "runtime_seal_refused" }, { { ok = false, error = "mismatch" }, "mismatch" } }
		for _, case in ipairs(cases) do
			local w = world({ async_verify = true })
			w:start()
			w:last("verify"):answer(case[1])
			refused(w, case[2])
			helpers.assert_eq(w:count("service"), 0)
		end
		local silent = world({ async_verify = true })
		silent:start()
		silent:last("verify"):close()
		refused(silent, "runtime_seal_refused")
		local drifted = world({ async_verify = true })
		drifted:start()
		drifted.runtime_source = false
		drifted:last("verify"):answer({ ok = true })
		refused(drifted, "runtime_seal_refused")
	end)

	helpers.it("takes only typed values from the network answer", function()
		local w = world({ with_network = true })
		w:start()
		helpers.assert_eq(w.seen.network[1].remaining_ms(), TIMEOUT)
		helpers.assert_eq(w.seen.network[2](), true)
		w:last("network"):answer({ ok = true, environment = {}, direct_fallback = 1, relay = "r",
			relay_refusal = 2 })
		helpers.assert_nil(w.seen.service[3].relay)
		w:ready()
		helpers.assert_eq(w.request.result.ok, true)
		helpers.assert_nil(w.request.result.direct_fallback)
		helpers.assert_nil(w.request.result.relay_refusal)
	end)

	helpers.it("hands the service the looked-up environment and relay", function()
		local environment, relay = { "HTTPS_PROXY=http://proxy.example:3128" }, { scheme = "ntlm" }
		local w = world({ with_network = true })
		w:start()
		w:last("network"):answer({ ok = true, environment = environment, relay = relay })
		helpers.assert_true(w.seen.service[3].environment == environment)
		helpers.assert_true(w.seen.service[3].relay == relay)
	end)

	helpers.it("starts no service when the runtime drifts during the lookup", function()
		local w = world({ with_network = true })
		w:start()
		w.runtime_source = false
		w:last("network"):answer({ ok = true, environment = {} })
		refused(w, "runtime_source_changed")
		helpers.assert_eq(w:count("service"), 0)
	end)

	helpers.it("refuses a network answer short of an exact delivered success", function()
		for _, answer in ipairs({ false, { ok = 1, environment = {} }, { ok = true, environment = "x" } }) do
			local w = world({ with_network = true })
			w:start()
			w:last("network"):answer(answer)
			refused(w, "runtime_proxy_unavailable")
		end
		local silent = world({ with_network = true })
		silent:start()
		silent:last("network"):close()
		refused(silent, "runtime_proxy_unavailable")
	end)
end)
