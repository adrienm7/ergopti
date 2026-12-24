--- tests/unit/core/network/engine/policy/test_relay_probe.lua

--- ==============================================================================
--- MODULE: Proxy Sign-In Relay Probe Binding
--- DESCRIPTION:
--- Starts the relay's probe through a scripted process owner: what the child is
--- given, when its answer is delivered, and which operation the caller keeps.
--- The installed executable is resolved over real files.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Relay = require("core.network.engine.proxy_auth_relay_core")

local eq = helpers.assert_eq
local MODULE = "core.network.engine.proxy_auth_relay"
local UPSTREAM, AUTHORITY = "http://proxy.test:3128", "origin.test:443"
local REQUIRED = { exit_code = 0, stdout = '{"schema":1,"status":"required","scheme":"negotiate"}\n' }


-- ==========================================
-- ==========================================
-- ======= 1/ Process Owner Double ==========
-- ==========================================
-- ==========================================

--- A process operation as owned_process.start returns it.
--- @param started boolean
--- @param settled boolean
--- @return table operation
local function child(started, settled)
	local operation = { started = started, settled = settled, cancels = 0, listeners = {} }
	function operation:is_settled() return self.settled end
	function operation:on_settled(listener) self.listeners[#self.listeners + 1] = listener; return "subscribed" end
	function operation:cancel() self.cancels = self.cancels + 1; return "revoked" end
	return operation
end

--- Runs one case over a private binding, a fixed executable and a scripted start.
--- @param start function fn(callback) -> operation returned by the process owner.
--- @param body function fn(binding, trace): trace holds starts and answers.
local function with_owner(start, body)
	local trace = { starts = {}, answers = {} }
	local restore = helpers.keep_loaded({ "core.process.adapters.owned_process" })
	package.loaded["core.process.adapters.owned_process"] = { start = function(executable, args, options, callback)
		trace.starts[#trace.starts + 1] = { executable = executable, args = args, options = options }
		trace.finish = callback
		return start(callback)
	end }
	local ok, err = pcall(function()
		local binding = helpers.fresh_module(MODULE)
		binding.executable = function() return "/opt/ergopti/bin/relay" end
		binding.timings = function() return { dial_ms = 11, handshake_ms = 22, idle_ms = 33, probe_ms = 44 } end
		body(binding, trace)
	end)
	restore()
	if not ok then error(err, 0) end
end

--- Probes and records every delivered answer.
--- @param binding table
--- @param trace table
--- @param upstream string|nil UPSTREAM by default.
--- @return table|nil operation
--- @return string|nil reason
local function probe(binding, trace, upstream)
	return binding.probe(upstream or UPSTREAM, AUTHORITY, { owner = "caller", timeout_ms = 77, authorized = trace.authorized },
		function(answer, reason) trace.answers[#trace.answers + 1] = { answer = answer, reason = reason } end)
end


-- ==========================================
-- ==========================================
-- ======= 2/ Probe =========================
-- ==========================================
-- ==========================================

helpers.describe("proxy sign-in relay probe", function()
	helpers.it("starts one bounded child under the caller's ownership", function()
		with_owner(function() return child(true, false) end, function(binding, trace)
			trace.authorized = function() return true end
			local operation, reason = probe(binding, trace)
			eq(type(operation), "table")
			eq(reason, nil)
			eq(trace.starts, { { executable = "/opt/ergopti/bin/relay",
				args = { "probe", "--upstream", UPSTREAM, "--authority", AUTHORITY, "--dial-timeout-ms", "11",
					"--handshake-timeout-ms", "22" },
				options = { owner = "caller", timeout_ms = 77, max_output_bytes = 4096, authorized = trace.authorized } } })
			eq(trace.answers, {})
		end)
	end)
	helpers.it("delivers the child's answer once, whether it finishes during the start or later", function()
		for _, during in ipairs({ true, false }) do
			with_owner(function(callback)
				if during then callback(REQUIRED) end
				return child(true, during)
			end, function(binding, trace)
				local operation = assert(probe(binding, trace))
				if not during then
					eq(#trace.answers, 0)
					trace.finish(REQUIRED)
				end
				eq(trace.answers, { { answer = { status = "required", scheme = "negotiate" } } })
				eq(operation.is_settled(), during)
			end)
		end
	end)
	helpers.it("reads a child without a usable result as an unavailable relay", function()
		for _, result in ipairs({ false, "text", {}, { exit_code = 0 }, { stdout = REQUIRED.stdout }, { exit_code = 3, stdout = REQUIRED.stdout } }) do
			with_owner(function() return child(true, false) end, function(binding, trace)
				assert(probe(binding, trace))
				trace.finish(result)
				eq(trace.answers, { { reason = "relay_unavailable" } }, helpers.inspect(result))
			end)
		end
	end)
	helpers.it("hands the caller the child's own settlement, listener and cancellation", function()
		local operation = child(true, false)
		with_owner(function() return operation end, function(binding, trace)
			local handle = assert(probe(binding, trace))
			eq(handle.is_settled(), false)
			operation.settled = "pending"
			eq(handle.is_settled(), false, "only an exact settlement counts")
			operation.settled = true
			eq(handle.is_settled(), true)
			local function listener() end
			eq(handle.on_settled(listener), "subscribed")
			assert(rawequal(operation.listeners[1], listener))
			eq(handle.cancel(), "revoked")
			eq(operation.cancels, 1)
		end)
	end)
end)

helpers.describe("proxy sign-in relay refusals", function()
	helpers.it("refuses a start the owner did not make, without delivering an answer", function()
		for _, started in ipairs({ false, "yes" }) do
			with_owner(function(callback) callback(REQUIRED); return child(started, true) end, function(binding, trace)
				local operation, reason = probe(binding, trace)
				eq(operation, nil)
				eq(reason, "proxy-auth-relay-probe-unavailable")
				eq(trace.answers, {})
			end)
		end
		for _, returned in ipairs({ false, "operation" }) do
			with_owner(function(callback) callback(REQUIRED); return returned end, function(binding, trace)
				local operation, reason = probe(binding, trace)
				eq(operation, nil)
				eq(reason, "proxy-auth-relay-probe-unavailable")
				eq(trace.answers, {})
			end)
		end
	end)
	helpers.it("starts nothing for a proxy the relay cannot sign in to", function()
		with_owner(function() return child(true, false) end, function(binding, trace)
			local operation, reason = probe(binding, trace, "http://user:secret@proxy.test:3128")
			eq(operation, nil)
			eq(reason, "proxy-auth-relay-arguments-invalid")
			eq(trace.starts, {})
			eq(trace.answers, {})
		end)
	end)
	helpers.it("answers a relay that is not installed at once, as a settled operation", function()
		with_owner(function() return child(true, false) end, function(binding, trace)
			binding.executable = function() return nil end
			local operation, reason = probe(binding, trace)
			eq(reason, nil)
			eq(trace.starts, {})
			eq(trace.answers, { { answer = { status = Relay.NOT_INSTALLED } } })
			eq(operation.settled, true)
			eq(operation.is_settled(), true)
			eq(operation.cancel(), true)
			local heard = 0
			eq(operation.on_settled(function() heard = heard + 1 end), true)
			eq(heard, 1)
		end)
	end)
	helpers.it("refuses to probe without its contract", function()
		with_owner(function() return child(true, false) end, function(binding, trace)
			binding.load = function() return nil, "contract refusal" end
			local operation, reason = probe(binding, trace)
			eq(operation, nil)
			eq(reason, "contract refusal")
			eq(trace.starts, {})
			eq(trace.answers, {})
		end)
	end)
	helpers.it("names each deadline after its own registry entry", function()
		local restore = helpers.keep_loaded({ "core.timing.engine.timings" })
		package.loaded["core.timing.engine.timings"] = { ms = function(section, key) return section .. "." .. key end }
		local ok, binding = pcall(helpers.fresh_module, MODULE)
		restore()
		assert(ok, binding)
		eq(binding.timings(), { dial_ms = "adapters.proxy_relay_dial_timeout_ms",
			handshake_ms = "adapters.proxy_relay_handshake_timeout_ms", idle_ms = "adapters.proxy_relay_idle_timeout_ms",
			probe_ms = "adapters.proxy_relay_probe_timeout_ms" })
	end)
end)


-- ==========================================
-- ==========================================
-- ======= 3/ Installed Executable ==========
-- ==========================================
-- ==========================================

--- Resolves the executable of a binding whose driver root is `root`.
--- @param root any
--- @param luv table|false|nil false refuses the native binding, nil keeps the real one.
--- @return string|nil path
local function executable_under(root, luv)
	local restore = helpers.keep_loaded({ "core.fs.engine.paths", "luv" })
	local preload = package.preload.luv
	package.loaded["core.fs.engine.paths"] = { driver_root = function() return root end, shared = function() return nil end }
	local ok, result = pcall(function()
		local binding = helpers.fresh_module(MODULE)
		if luv == false then
			package.loaded.luv = nil
			package.preload.luv = function() error("no native binding") end
		end
		return binding.executable() or false
	end)
	package.preload.luv = preload
	restore()
	assert(ok, result)
	return result or nil
end

helpers.describe("installed relay executable", function()
	helpers.it("is only an executable regular file beside the driver", function()
		local root = assert(uv.fs_mkdtemp("/tmp/ergopti-relay-XXXXXX"))
		local bin, path = root .. "/bin", root .. "/bin/ergopti-proxy-relay"
		local ok, err = pcall(function()
			eq(executable_under(root), nil, "absent")
			assert(uv.fs_mkdir(bin, 448))
			assert(uv.fs_mkdir(path, 448))
			eq(executable_under(root), nil, "folder")
			assert(uv.fs_rmdir(path))
			local file = assert(uv.fs_open(path, "w", 384))
			assert(uv.fs_close(file))
			eq(executable_under(root), nil, "not executable")
			assert(uv.fs_chmod(path, 448))
			eq(executable_under(root), path)
			eq(executable_under(root, false), nil, "no native binding to check it with")
			for _, other in ipairs({ root:sub(2), "", false, 7 }) do
				eq(executable_under(other), nil, "a root that is not absolute: " .. tostring(other))
			end
		end)
		uv.fs_unlink(path); uv.fs_rmdir(path); uv.fs_rmdir(bin); uv.fs_rmdir(root)
		if not ok then error(err, 0) end
	end)
	helpers.it("never takes a relative root for the working directory's own relay", function()
		local root = assert(uv.fs_mkdtemp("/tmp/ergopti-relay-XXXXXX"))
		local bin, path = root .. "/bin", root .. "/bin/ergopti-proxy-relay"
		local before = assert(uv.cwd())
		local ok, err = pcall(function()
			assert(uv.fs_mkdir(bin, 448))
			assert(uv.fs_close(assert(uv.fs_open(path, "w", 448))))
			assert(uv.chdir(root))
			eq(executable_under("."), nil)
		end)
		assert(uv.chdir(before))
		uv.fs_unlink(path); uv.fs_rmdir(bin); uv.fs_rmdir(root)
		if not ok then error(err, 0) end
	end)
end)
