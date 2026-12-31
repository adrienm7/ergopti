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
local APP_DIRS = require("core.fs._generated.app_dirs").macos
local Pull = require("tests.support.ai.managed_pull_receipt_fixture")
local PYTHON = Pull.PYTHON
local RETRY = Pull.RETRY
local with_pull = Pull.with_pull
local prepare = Pull.prepare
local proof = Pull.proof
local task = Pull.task
local nonce_of = Pull.nonce_of
local receipt_path = Pull.receipt_path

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
end)

helpers.describe("managed pull command and private input", function()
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
			helpers.assert_eq(world.policy_path, driver .. "/../common/core/network/data/proxy_policy.json")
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
end)

helpers.describe("managed pull removal proof", function()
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

return true
