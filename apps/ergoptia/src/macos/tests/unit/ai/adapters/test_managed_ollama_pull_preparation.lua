--- tests/unit/ai/adapters/test_managed_ollama_pull_preparation.lua

--- ==============================================================================
--- MODULE: Managed Model Pull Preparation And Receipt Retirement
--- DESCRIPTION:
--- Pins the runtime path, every refused preparation input and native answer, the
--- command line and private input, the task binding registry, the retirement
--- reasons and the exact receipt removal over a controlled file system.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local APP_DIRS = require("core.fs.engine.app_dirs").macos
local Receipt = require("core.lifecycle.engine.core.managed_ollama_pull_receipt")

local PYTHON = "/native/python3"
local RETRY = "CURL_CONNECT_TIMEOUT_SEC=30\nCURL_STALL_SEC=60\nCURL_MAX_TIME_SEC=600\n"

local SCOPE = { "ai.adapters.managed_ollama_pull", "core.fs.adapters.file_system", "core.logger.engine.logger" }

--- Runs body over an in-memory file system; `world` scripts native answers.
local function with_pull(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { files = {}, temps = 0, nonces = 0, exists = {}, errors = 0, removals = {},
			policy = '{"max_proxy_bytes":4096}', retry = RETRY }
		local logger = helpers.make_logger_stub()
		logger.error = function() world.errors = world.errors + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = {
			exists = function(path) world.exists[#world.exists + 1] = path; return world.missing ~= path:match("[^/]+$") end,
			read_with_status = function(path, failure)
				world.failure = failure
				local name = path:match("[^/]+$")
				if world.read_raise == name then error("refused") end
				if name == "proxy_policy.json" then world.policy_path = path; return world.policy, world.policy_status or "ok" end
				if name == "network-retry.sh" then return world.retry, world.retry_status or "ok" end
				if world.on_read then world.on_read(path) end
				local file = world.files[path]
				if not file then return nil, "absent" end
				return file.bytes, world.receipt_status or "ok"
			end,
			create_secure_temp_file = function()
				if world.temp_raise then error("refused") end
				if world.temp_value then return world.temp_value end
				world.temps = world.temps + 1
				local path = "/private/r" .. world.temps
				world.files[path] = { bytes = "", ino = 100 + world.temps, dev = 1, mode = "file" }
				if world.on_temp then world.on_temp(world.files[path]) end
				return path
			end,
			classify_no_follow = function(path)
				if world.classify_raise then error("refused") end
				if world.answer then return world.answer[1], world.answer[2] end
				local file = world.files[path]
				if not file then return nil, "absent" end
				return { mode = file.mode, dev = file.dev, ino = file.ino, size = file.size or #file.bytes },
					world.classification or "ok"
			end,
			remove_if_unchanged = function(path, expected, failure, fence)
				world.removals[#world.removals + 1] = { path = path, expected = expected, fence = fence() }
				if world.remove then return world.remove(path) end
				world.files[path] = nil
				return true
			end,
		}
		package.loaded["ai.adapters.managed_ollama_pull"] = nil
		local adapter = helpers.load_with_stubs("ai.adapters.managed_ollama_pull", { host = { uuid = function()
			if world.uuid_raise then error("refused") end
			if world.uuid_value then return world.uuid_value end
			world.nonces = world.nonces + 1
			return string.format("%08d-abcd-4321-abcd-123456789abc", world.nonces)
		end } })
		body(adapter, world)
	end)
end

local function prepare(adapter, model, port, python)
	return adapter.prepare(model or "owned/model:tiny", port or 11434, python or PYTHON)
end

local function proof(nonce, changes)
	local value = { version = 1, nonce = nonce, state = "retired", worker_status = 0, source_admitted = true,
		listener_bound = true, request_reaped = true, daemon_operation_retired = true,
		operation = string.rep("a", 32), source_commit = string.rep("b", 40),
		binary_sha256 = string.rep("c", 64), asset_sha256 = string.rep("d", 64) }
	for key, change in pairs(changes or {}) do value[key] = change end
	return Json.encode(value)
end

local function task(accept)
	local value = {}
	function value:setInput(input)
		self.input = input
		if accept == "raise" then error("refused") end
		if accept == false then return false end
		return self
	end
	return value
end

local function nonce_of(handle) return Json.decode(handle.input).nonce end
local function receipt_path(handle) return Json.decode(handle.input).receipt_path end

helpers.describe("managed runtime path", function()
	helpers.it("accepts only the separately installed runtime under an absolute HOME", function()
		with_pull(function(adapter)
			local native = os.getenv
			local home = "/Users/me"
			local ok, err = pcall(function()
				os.getenv = function(name) if name == "HOME" then return home end return native(name) end
				local expected = "/Users/me/" .. APP_DIRS.support_relative .. "/ollama-native-http/ollama"
				helpers.assert_eq(adapter.handles(expected), true)
				helpers.assert_eq(adapter.handles(expected .. "x"), false)
				helpers.assert_eq(adapter.handles("/usr/local/bin/ollama"), false)
				home = "/Users/me///"
				helpers.assert_eq(adapter.handles(expected), true)
				home = "Users/me"
				helpers.assert_eq(adapter.handles("Users/me/" .. APP_DIRS.support_relative .. "/ollama-native-http/ollama"), false)
				home = nil
				helpers.assert_eq(adapter.handles(expected), false)
			end)
			os.getenv = native
			assert(ok, err)
		end)
	end)
end)

helpers.describe("managed pull preparation", function()
	helpers.it("refuses a model, port or interpreter outside its closed shape", function()
		with_pull(function(adapter, world)
			local cases = { { 5 }, { "" }, { "a b" }, { "a;b" }, { "a$b" }, { nil, 1023 }, { nil, 65536 }, { nil, 1024.5 },
				{ nil, "11434" }, { nil, nil, "python3" }, { nil, nil, "/py\0thon" }, { nil, nil, 5 } }
			for index, case in ipairs(cases) do
				local handle, ready = adapter.prepare(case[1] == nil and "m" or case[1],
					case[2] == nil and 11434 or case[2], case[3] == nil and PYTHON or case[3])
				helpers.assert_nil(handle, "case " .. index)
				helpers.assert_eq(ready, false)
			end
			helpers.assert_eq(world.temps, 0)
			for _, port in ipairs({ 1024, 65535 }) do
				helpers.assert_eq(select(2, prepare(adapter, "Reg.io_1/m-x:7", port)), true)
			end
		end)
	end)

	helpers.it("requires the bundled retry policy, script and proxy limit", function()
		local cases = {
			function(w) w.missing = "network-retry.sh" end,
			function(w) w.missing = "managed_ollama_pull.py" end,
			function(w) w.read_raise = "proxy_policy.json" end,
			function(w) w.policy_status = "absent" end,
			function(w) w.policy = "not json" end,
			function(w) w.policy = "5" end,
			function(w) w.policy = "{}" end,
			function(w) w.policy = '{"max_proxy_bytes":0}' end,
			function(w) w.policy = '{"max_proxy_bytes":-4}' end,
			function(w) w.policy = '{"max_proxy_bytes":1.5}' end,
			function(w) w.policy = '{"max_proxy_bytes":"4096"}' end,
			function(w) w.read_raise = "network-retry.sh" end,
			function(w) w.retry_status = "absent" end,
			function(w) w.retry = 5 end,
			function(w) w.retry = "CURL_STALL_SEC=60\nCURL_MAX_TIME_SEC=600\n" end,
			function(w) w.retry = "CURL_CONNECT_TIMEOUT_SEC=30\nCURL_MAX_TIME_SEC=600\n" end,
			function(w) w.retry = "CURL_CONNECT_TIMEOUT_SEC=30\nCURL_STALL_SEC=60\n" end,
			function(w) w.retry = RETRY .. "CURL_STALL_SEC=60\n" end,
			function(w) w.retry = RETRY:gsub("=30", "=030") end,
			function(w) w.retry = RETRY:gsub("=30", "=0") end,
			function(w) w.retry = RETRY:gsub("=30", "=30s") end,
			function(w) w.retry = RETRY:gsub("=30", "=9007199254740994") end,
			function(w) w.retry = RETRY:gsub("CURL_CONNECT", "X_CURL_CONNECT") end,
		}
		for index, arrange in ipairs(cases) do
			with_pull(function(adapter, world)
				arrange(world)
				local handle, ready = prepare(adapter)
				helpers.assert_nil(handle, "case " .. index)
				helpers.assert_eq(ready, false)
				helpers.assert_eq(world.temps, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("reads a final policy line without a newline and the largest exact integer", function()
		with_pull(function(adapter, world)
			world.retry = "CURL_CONNECT_TIMEOUT_SEC=9007199254740991\nCURL_STALL_SEC=1\nCURL_MAX_TIME_SEC=2"
			local handle = prepare(adapter)
			helpers.assert_eq(handle.arguments[4], "9007199254740991")
			helpers.assert_eq(handle.arguments[6], "1")
			helpers.assert_eq(handle.arguments[8], "2")
		end)
	end)

	helpers.it("builds the isolated command line, sources and private input", function()
		with_pull(function(adapter, world)
			world.policy = '{"max_proxy_bytes":8192}'
			local handle, ready = prepare(adapter, "owned/model:tiny", 12345)
			helpers.assert_eq(ready, true)
			helpers.assert_eq(adapter.PYTHON_FLAGS, "-IB")
			local script = handle.arguments[2]
			helpers.assert_true(script:find("/ai/engine/ollama/managed_ollama_pull.py", 1, true) ~= nil)
			local driver = script:match("^(.*)/ai/engine/ollama/")
			helpers.assert_eq(world.exists, { driver .. "/ai/engine/network-retry.sh", script })
			helpers.assert_eq(world.policy_path, driver .. "/../_shared/core/network/data/proxy_policy.json")
			local path, nonce = receipt_path(handle), nonce_of(handle)
			helpers.assert_eq(handle.executable, PYTHON)
			helpers.assert_eq(handle.arguments, { "-IB", script, "--admission-timeout", "30", "--idle-timeout", "60",
				"--retirement-timeout", "600", "--maximum-bytes", "8192", "--receipt-path", path, "--nonce", nonce })
			helpers.assert_eq(handle.input:sub(-1), "\n")
			helpers.assert_eq(Json.decode(handle.input),
				{ version = 1, model = "owned/model:tiny", port = 12345, nonce = nonce, receipt_path = path })
			world.failure()
			helpers.assert_eq(world.errors, 1)
		end)
	end)

	helpers.it("refuses an unusable nonce or reserved file", function()
		for index, arrange in ipairs({
			function(w) w.uuid_raise = true end,
			function(w) w.uuid_value = 5 end,
			function(w) w.uuid_value = string.rep("a", 35) end,
			function(w) w.uuid_value = string.rep("a", 37) end,
			function(w) w.uuid_value = string.rep("a", 35) .. "_" end,
			function(w) w.temp_raise = true end,
			function(w) w.temp_value = 5 end,
		}) do
			with_pull(function(adapter, world)
				arrange(world)
				local handle, ready = prepare(adapter)
				helpers.assert_nil(handle, "case " .. index)
				helpers.assert_eq(ready, false)
			end)
		end
	end)

	helpers.it("returns the partial owner when the receipt is not a fresh file", function()
		for _, arrange in ipairs({ function(f) f.bytes = "x" end, function(f) f.mode = "link" end,
			function(f) f.dev = "1" end, function(f) f.ino = "2" end }) do
			with_pull(function(adapter, world)
				world.on_temp = arrange
				local handle, ready = prepare(adapter)
				helpers.assert_true(handle ~= nil)
				helpers.assert_eq(ready, false)
				helpers.assert_nil(handle.input)
				helpers.assert_eq(handle.bind_input(task()), false)
			end)
		end
		for _, arrange in ipairs({ function(w) w.classify_raise = true end, function(w) w.classification = "other" end }) do
			with_pull(function(adapter, world)
				arrange(world)
				local handle, ready = prepare(adapter)
				helpers.assert_true(handle ~= nil)
				helpers.assert_eq(ready, false)
			end)
		end
	end)

	helpers.it("caps the private input at 65535 bytes", function()
		with_pull(function(adapter)
			local base = #prepare(adapter, "m").input - 1
			local exact, ready = prepare(adapter, string.rep("m", 65535 - base + 1))
			helpers.assert_eq(ready, true)
			helpers.assert_eq(#exact.input, 65536)
			local over, over_ready = prepare(adapter, string.rep("m", 65535 - base + 2))
			helpers.assert_eq(over_ready, false)
			helpers.assert_nil(over.input)
		end)
	end)
end)

helpers.describe("managed pull task registry", function()
	helpers.it("passes an unknown task through", function()
		with_pull(function(adapter)
			helpers.assert_eq(adapter.mark_start_attempted({}), true)
			helpers.assert_eq(adapter.rollback({}), true)
			helpers.assert_eq(adapter.retire({}, 0), true)
		end)
	end)

	helpers.it("binds one handle to one task and keeps it on a refused input", function()
		for _, accept in ipairs({ false, "raise" }) do
			with_pull(function(adapter, world)
				local handle = prepare(adapter)
				local exact = task(accept)
				helpers.assert_eq(handle.bind_input(exact), false)
				helpers.assert_eq(exact.input, handle.input)
				helpers.assert_eq(handle.bind_input(task()), false, "the handle is already bound")
				helpers.assert_eq(prepare(adapter).bind_input(exact), false, "the task is already bound")
				helpers.assert_eq(adapter.rollback(exact), true)
				helpers.assert_eq(#world.removals, 1)
			end)
		end
		with_pull(function(adapter)
			helpers.assert_eq(prepare(adapter).bind_input(nil), false)
		end)
	end)

	helpers.it("rolls back only an undispatched task and then forgets it", function()
		with_pull(function(adapter, world)
			local handle = prepare(adapter)
			local path = receipt_path(handle)
			local exact = task()
			helpers.assert_eq(handle.bind_input(exact), true)
			helpers.assert_eq(adapter.rollback(exact), true)
			helpers.assert_eq(world.removals[1], { path = path, expected = { status = "ok", content = "" }, fence = true })
			helpers.assert_eq(adapter.rollback(exact), true)
			helpers.assert_eq(#world.removals, 1)
			helpers.assert_eq(adapter.mark_start_attempted(exact), true)
			helpers.assert_eq(handle.mark_start_attempted(), false, "a cleaned handle cannot dispatch")
			helpers.assert_eq(handle.bind_input(task()), false)
		end)
		with_pull(function(adapter, world)
			local handle = prepare(adapter)
			local exact = task()
			handle.bind_input(exact)
			helpers.assert_eq(adapter.mark_start_attempted(exact), true)
			helpers.assert_eq(adapter.mark_start_attempted(exact), false)
			helpers.assert_eq(adapter.rollback(exact), false)
			helpers.assert_eq(handle.rollback(), false)
			helpers.assert_eq(#world.removals, 0)
		end)
		with_pull(function(adapter, world)
			local handle = prepare(adapter)
			local exact = task()
			handle.bind_input(exact)
			world.files[receipt_path(handle)].ino = 999
			helpers.assert_eq(adapter.rollback(exact), false, "a replaced receipt is not removed")
			helpers.assert_eq(adapter.rollback(exact), false)
			helpers.assert_eq(#world.removals, 0)
		end)
	end)
end)

helpers.describe("managed pull exactness", function()
	helpers.it("keeps the leading slash of its scripts and accepts the smallest odd proxy limits", function()
		for _, limit in ipairs({ 1, 4097 }) do
			with_pull(function(adapter, world)
				world.policy = '{"max_proxy_bytes":' .. limit .. "}"
				local handle = prepare(adapter)
				helpers.assert_eq(handle.arguments[10], tostring(limit))
				helpers.assert_eq(handle.arguments[2]:sub(1, 1), "/")
			end)
		end
		with_pull(function(adapter, world)
			world.retry = RETRY:gsub("=30", "=9007199254740992")
			helpers.assert_nil(prepare(adapter))
		end)
	end)

	helpers.it("stays unprepared when the request cannot be encoded", function()
		helpers.with_stub_scope({ "core.text.engine.json" }, function()
			package.loaded["core.text.engine.json"] = { decode = Json.decode, encode = function() error("refused") end }
			with_pull(function(adapter)
				local handle, ready = prepare(adapter)
				helpers.assert_eq(ready, false)
				helpers.assert_nil(handle.input)
			end)
		end)
	end)

	helpers.it("binds nothing after dispatch and treats a rolled back handle as settled", function()
		with_pull(function(adapter)
			local handle = prepare(adapter)
			handle.mark_start_attempted()
			helpers.assert_eq(handle.bind_input(task()), false)
		end)
		with_pull(function(adapter, world)
			local handle = prepare(adapter)
			world.remove = function() return false end
			helpers.assert_eq(handle.rollback(), false)
			world.remove = nil
			helpers.assert_eq(handle.rollback(), true)
			helpers.assert_eq(handle.rollback(), true)
			helpers.assert_eq(handle.settle(0), true)
			helpers.assert_eq(#world.removals, 2)
		end)
	end)

	helpers.it("forgets a retired task", function()
		with_pull(function(adapter, world)
			local handle = prepare(adapter)
			local exact = task()
			handle.bind_input(exact)
			adapter.mark_start_attempted(exact)
			world.files[receipt_path(handle)].bytes = proof(nonce_of(handle))
			helpers.assert_eq(adapter.retire(exact, 0), true)
			helpers.assert_eq(adapter.mark_start_attempted(exact), true)
			helpers.assert_eq(prepare(adapter).bind_input(exact), true)
		end)
	end)

	helpers.it("stays clean once removal is proven, whatever takes the path later", function()
		for _, capability in ipairs({ true, false }) do
			with_pull(function(adapter, world)
				local handle = prepare(adapter)
				handle.mark_start_attempted()
				local path = receipt_path(handle)
				world.files[path].bytes = proof(nonce_of(handle))
				world.remove = function()
					return false, "pending", { removed = true }, capability and function() return true end or nil
				end
				helpers.assert_eq(handle.settle(0), false)
				world.files[path] = nil
				helpers.assert_eq(handle.settle(0), true)
				world.files[path] = { bytes = "foreign", ino = 5, dev = 1, mode = "file" }
				helpers.assert_eq(handle.settle(0), true)
			end)
		end
	end)

	helpers.it("ignores a removal capability that is not a function", function()
		with_pull(function(adapter, world)
			local handle = prepare(adapter)
			world.remove = function() return false, "pending", nil, "not callable" end
			helpers.assert_eq(handle.rollback(), false)
			world.remove = nil
			helpers.assert_eq(handle.rollback(), true)
		end)
	end)

	helpers.it("requires positive absence after an owned unlink", function()
		for _, answer in ipairs({ { nil, "error" }, { {}, "absent" } }) do
			with_pull(function(adapter, world)
				local handle = prepare(adapter)
				world.remove = function() return false, "pending", { removed = true } end
				helpers.assert_eq(handle.rollback(), false)
				world.answer = answer
				helpers.assert_eq(handle.rollback(), false)
				world.answer, world.files = nil, {}
				helpers.assert_eq(handle.rollback(), true)
			end)
		end
	end)
end)

helpers.describe("managed pull retirement", function()
	--- Prepares, binds and dispatches one handle.
	local function dispatched(body)
		with_pull(function(adapter, world)
			local handle = prepare(adapter)
			local exact = task()
			handle.bind_input(exact)
			adapter.mark_start_attempted(exact)
			body(adapter, world, exact, handle, world.files[receipt_path(handle)], nonce_of(handle))
		end)
	end

	local function retires_with(expected, arrange, status)
		dispatched(function(adapter, world, exact, _, file, nonce)
			arrange(file, nonce, world)
			local settled, reason = adapter.retire(exact, status or 0)
			helpers.assert_eq(settled, false, expected)
			helpers.assert_eq(reason, expected)
			helpers.assert_eq(#world.removals, 0)
		end)
	end

	helpers.it("refuses an undispatched task", function()
		with_pull(function(adapter)
			local handle = prepare(adapter)
			local exact = task()
			handle.bind_input(exact)
			local settled, reason = adapter.retire(exact, 0)
			helpers.assert_eq(settled, false)
			helpers.assert_eq(reason, "not_dispatched")
		end)
	end)

	helpers.it("names why a receipt cannot be read", function()
		retires_with("receipt_replaced", function(file) file.ino = 999 end)
		retires_with("receipt_oversize", function(file) file.bytes = string.rep(" ", Receipt.maximum_bytes + 1) end)
		retires_with("receipt_oversize", function(file, _, world)
			file.bytes = "x"
			file.size = "big"
		end)
		retires_with("receipt_unreadable", function(_, _, world) world.receipt_status = "other" end)
		retires_with("receipt_unreadable", function(file, _, world)
			file.bytes = "x"
			world.on_read = function() file.ino = 999 end
		end)
		retires_with("receipt_empty", function() end)
		retires_with("receipt_empty", function(file) file.bytes = "" end, 78)
		retires_with("receipt_malformed", function(file) file.bytes = "nonsense" end)
		retires_with("receipt_malformed", function(file) file.bytes = "5" end)
	end)

	helpers.it("names the closed fields of a receipt that does not prove retirement", function()
		retires_with("receipt_not_retired(state=pending, worker_status=78, callback=78, admitted=true, retired=false)",
			function(file, nonce) file.bytes = proof(nonce, { state = "pending", worker_status = 78,
				daemon_operation_retired = false }) end, 78)
		retires_with("receipt_not_retired(state=unknown, worker_status=invalid, callback=1, admitted=false, retired=true)",
			function(file, nonce) file.bytes = proof(nonce, { state = "/private/path", worker_status = 1.5,
				source_admitted = false }) end, 1)
		retires_with("receipt_not_retired(state=retired, worker_status=invalid, callback=0, admitted=true, retired=true)",
			function(file, nonce) file.bytes = proof(nonce, { worker_status = "x" }) end)
		retires_with("receipt_not_retired(state=retired, worker_status=1, callback=0, admitted=true, retired=true)",
			function(file, nonce) file.bytes = proof(nonce, { worker_status = 1 }) end)
		retires_with("receipt_not_retired(state=retired, worker_status=0, callback=0, admitted=true, retired=true)",
			function(file) file.bytes = proof("ffffffff-abcd-4321-abcd-123456789abc") end)
	end)

	helpers.it("accepts a receipt of exactly the maximum size, removes it and forgets the task", function()
		dispatched(function(adapter, world, exact, _, file, nonce)
			local bytes = proof(nonce)
			file.bytes = bytes .. string.rep(" ", Receipt.maximum_bytes - #bytes)
			helpers.assert_eq(adapter.retire(exact, 0), true)
			helpers.assert_eq(world.removals[1].expected, { status = "ok", content = file.bytes })
			helpers.assert_eq(adapter.retire(exact, 5), true, "an unknown task passes")
			helpers.assert_eq(#world.removals, 1)
		end)
	end)

	helpers.it("keeps the accepted proof while removal is refused", function()
		dispatched(function(adapter, world, exact, _, file, nonce)
			file.bytes = proof(nonce)
			world.remove = function() return false end
			local settled, reason = adapter.retire(exact, 0)
			helpers.assert_eq(settled, false)
			helpers.assert_eq(reason, "receipt_not_removed")
			world.receipt_status = "other"
			world.remove = function(path) world.files[path] = nil; return true end
			helpers.assert_eq(adapter.retire(exact, 0), true)
		end)
	end)

	helpers.it("retries the returned removal capability, then proves absence", function()
		for _, variant in ipairs({ "receipt", "owner" }) do
			dispatched(function(adapter, world, exact, _, file, nonce)
				file.bytes = proof(nonce)
				local answers, retries = { "raise", false, true }, 0
				world.remove = function()
					local receipt = variant == "receipt" and { removed = true } or { removed = false }
					return false, "pending", receipt, function()
						retries = retries + 1
						if answers[retries] == "raise" then error("refused") end
						return answers[retries], nil, variant == "owner"
					end
				end
				for _ = 1, 3 do helpers.assert_eq(adapter.retire(exact, 0), false) end
				helpers.assert_eq(adapter.retire(exact, 0), false, "the path still exists")
				world.files = {}
				helpers.assert_eq(adapter.retire(exact, 0), true)
				helpers.assert_eq(retries, 3)
				helpers.assert_eq(#world.removals, 1)
			end)
		end
	end)

	helpers.it("removes again after a release that did not unlink", function()
		dispatched(function(adapter, world, exact, _, file, nonce)
			file.bytes = proof(nonce)
			world.remove = function() return false, "pending", { removed = false }, function() return true end end
			helpers.assert_eq(adapter.retire(exact, 0), false)
			world.remove = function(path) world.files[path] = nil; return true end
			helpers.assert_eq(adapter.retire(exact, 0), true)
			helpers.assert_eq(#world.removals, 2)
		end)
		dispatched(function(adapter, world, exact, _, file, nonce)
			file.bytes = proof(nonce)
			world.remove = function() return false, "pending", nil, function() return true end end
			helpers.assert_eq(adapter.retire(exact, 0), false)
			file.ino = 999
			helpers.assert_eq(adapter.retire(exact, 0), false, "the replaced inode is left alone")
			helpers.assert_eq(#world.removals, 1)
		end)
	end)

	helpers.it("records an unlink reported by the refusing receipt without a capability", function()
		dispatched(function(adapter, world, exact, _, file, nonce)
			file.bytes = proof(nonce)
			world.remove = function() return false, "release", { removed = true } end
			helpers.assert_eq(adapter.retire(exact, 0), false)
			helpers.assert_eq(adapter.retire(exact, 0), false, "the path still exists")
			world.files = {}
			helpers.assert_eq(adapter.retire(exact, 0), true)
			helpers.assert_eq(#world.removals, 1)
		end)
	end)
end)

return true
