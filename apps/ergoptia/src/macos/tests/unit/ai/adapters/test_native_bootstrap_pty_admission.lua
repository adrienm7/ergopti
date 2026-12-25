--- tests/unit/ai/adapters/test_native_bootstrap_pty_admission.lua

--- ==============================================================================
--- MODULE: Native Bootstrap PTY Admission And Ownership Boundaries
--- DESCRIPTION:
--- Pins every refused preparation input and native answer, the partial owner that
--- survives a refused receipt, the private input protocol and the receipt
--- settlement limits over a controlled file system.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Receipt = require("core.lifecycle.engine.core.native_pty_receipt")

local NONCE = "12345678-abcd-4321-abcd-123456789abc"
local SOURCE = "/app/ensure.sh"
local PATH = "/private/receipt"

local SCOPE = { "ai.adapters.native_bootstrap_pty", "keyboard.adapters.karabiner.lease_helper",
	"core.fs.adapters.file_system", "core.crypto.crypto", "core.logger.engine.logger" }

local function proof(changes)
	local receipt = { version = 1, nonce = NONCE, state = "retired", group_retired = true,
		guardian_reaped = true, pty_eof = true, handles_closed = true, status_valid = true,
		exit_status = 0, worker_status = 0, source_admitted = true }
	for key, value in pairs(changes or {}) do receipt[key] = value end
	return Json.encode(receipt)
end

--- Runs body over a modelled receipt file; world fields override native answers.
local function with_pty(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { bytes = "", inode = 9, exists = true, errors = 0, removals = {},
			executable = "/helper", source = "#!/bin/bash\n", source_status = "ok", digest = string.rep("a", 64),
			nonce = NONCE, temp = PATH, attributes = {}, remove = function(world) world.exists = false; return true end }
		local logger = helpers.make_logger_stub()
		logger.error = function() world.errors = world.errors + 1 end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function()
			if world.helper_raise then error("refused") end
			return world.executable
		end }
		package.loaded["core.crypto.crypto"] = { sha256_bytes = function(bytes, failure)
			world.hashed, world.failure = bytes, failure
			return world.digest
		end }
		package.loaded["core.fs.adapters.file_system"] = {
			create_secure_temp_file = function()
				if world.temp_raise then error("refused") end
				return world.temp
			end,
			classify_no_follow = function(path)
				if world.classify_raise then error("refused") end
				if path ~= PATH or not world.exists then return nil, "absent" end
				local attributes = { mode = "file", dev = 7, ino = world.inode, size = #world.bytes }
				for key, value in pairs(world.attributes) do
					if value == "nil" then attributes[key] = nil else attributes[key] = value end
				end
				return attributes, world.classification or "ok"
			end,
			read_with_status = function(path)
				if path == SOURCE then
					if world.source_raise then error("refused") end
					return world.source, world.source_status
				end
				if world.on_read then world.on_read(world) end
				if world.read_raise then error("refused") end
				return world.bytes, world.read_status or "ok"
			end,
			remove_if_unchanged = function(path, expected, failure, fence)
				world.removals[#world.removals + 1] = { path = path, expected = expected, failure = failure, fence = fence() }
				return world.remove(world)
			end,
		}
		package.loaded["ai.adapters.native_bootstrap_pty"] = nil
		local adapter = helpers.load_with_stubs("ai.adapters.native_bootstrap_pty", {
			host = { uuid = function()
				if world.uuid_raise then error("refused") end
				return world.nonce
			end },
		})
		body(adapter, world)
	end)
end

local function prepare(adapter, environment, timeout, source)
	return adapter.prepare(source or SOURCE, environment or {}, timeout or 1000)
end

local function refused(adapter, environment, timeout, source)
	local handle, prepared = adapter.prepare(source == nil and SOURCE or source, environment == nil and {} or environment,
		timeout == nil and 1000 or timeout)
	helpers.assert_nil(handle)
	helpers.assert_eq(prepared, false)
end

helpers.describe("native PTY preparation input", function()
	helpers.it("accepts only a positive integral timeout up to the exact double integer", function()
		with_pty(function(adapter)
			for _, timeout in ipairs({ 0, -1, 1.5, 9007199254740992.0, math.huge, "1000" }) do
				refused(adapter, {}, timeout)
			end
			local handle, ready = prepare(adapter, {}, 9007199254740991)
			helpers.assert_eq(ready, true)
			helpers.assert_eq(handle.arguments, { "--managed-pty-worker", "9007199254740991" })
			helpers.assert_eq(select(2, prepare(adapter, {}, 1)), true)
		end)
	end)

	helpers.it("requires a string source and a table environment", function()
		with_pty(function(adapter)
			refused(adapter, {}, 1000, 5)
			refused(adapter, "x")
		end)
	end)

	helpers.it("refuses every environment that is not a dense list of unique string pairs", function()
		with_pty(function(adapter)
			local bad = {
				{ { "A", "1" }, { "A", "2" } },
				{ { "", "1" } },
				{ { "A", "1", "extra" } },
				{ { "A" } },
				{ { "A", 1 } },
				{ { 1, "A" } },
				{ { "A\0", "1" } },
				{ { "A", "1\0" } },
				{ { "A", "1", other = "x" } },
				{ "A=1" },
				{ x = { "A", "1" } },
				{ [2] = { "A", "1" } },
				{ { "A", "1" }, [1.5] = { "B", "1" } },
				{ { "A", "1" }, [0] = { "B", "1" } },
				{ { "A", "1" }, [-1] = { "B", "1" } },
				{ { "A", "1" }, [3] = { "B", "1" } },
			}
			for index, environment in ipairs(bad) do
				local handle, prepared = adapter.prepare(SOURCE, environment, 1000)
				helpers.assert_nil(handle, "environment " .. index)
				helpers.assert_eq(prepared, false, "environment " .. index)
			end
			helpers.assert_eq(select(2, prepare(adapter, { { "A", "" }, { "B", "2" } })), true)
		end)
	end)

	helpers.it("refuses holes, stray indexes, non table pairs and a leading NUL", function()
		with_pty(function(adapter)
			-- Each table holds as many entries as its length reports, so only the
			-- per index checks can see the stray key.
			local fraction = { { "A", "1" }, nil, { "B", "2" }, [1.5] = { "C", "3" } }
			local zero = { nil, { "A", "1" }, [0] = { "B", "2" } }
			helpers.assert_eq(#fraction, 3, "the fixture must report as many entries as it holds")
			helpers.assert_eq(#zero, 2, "the fixture must report as many entries as it holds")
			local bad = { fraction, zero, { { "A", "1" }, nil, { "B", "2" } }, { 5 }, { true },
				{ { "\0A", "1" } }, { { "A", "\0" } } }
			for index, environment in ipairs(bad) do
				local handle, prepared = adapter.prepare(SOURCE, environment, 1000)
				helpers.assert_nil(handle, "environment " .. index)
				helpers.assert_eq(prepared, false, "environment " .. index)
			end
		end)
	end)
end)

helpers.describe("native PTY preparation refusals", function()
	helpers.it("keeps the owner unprepared when the private input cannot be encoded", function()
		helpers.with_stub_scope({ "core.text.engine.json" }, function()
			package.loaded["core.text.engine.json"] = { array = Json.array, decode = Json.decode,
				encode = function() error("refused") end }
			with_pty(function(adapter)
				local handle, prepared = prepare(adapter)
				helpers.assert_true(handle ~= nil)
				helpers.assert_eq(prepared, false)
				helpers.assert_nil(handle.input)
			end)
		end)
	end)

	helpers.it("refuses an unresolved helper, source or digest", function()
		local cases = {
			function(w) w.helper_raise = true end,
			function(w) w.executable = 5 end,
			function(w) w.source_raise = true end,
			function(w) w.source_status = "absent" end,
			function(w) w.source = 5 end,
			function(w) w.digest = string.rep("a", 63) end,
			function(w) w.digest = string.rep("a", 65) end,
			function(w) w.digest = string.rep("g", 64) end,
			function(w) w.digest = 5 end,
			function(w) w.uuid_raise = true end,
			function(w) w.nonce = 5 end,
			function(w) w.nonce = string.rep("a", 35) end,
			function(w) w.nonce = string.rep("a", 35) .. "_" end,
			function(w) w.temp_raise = true end,
			function(w) w.temp = 5 end,
		}
		for index, arrange in ipairs(cases) do
			with_pty(function(adapter, world)
				arrange(world)
				local handle, ready = prepare(adapter)
				helpers.assert_nil(handle, "case " .. index)
				helpers.assert_eq(ready, false)
			end)
		end
	end)

	helpers.it("hashes the exact source bytes and logs a refused native read", function()
		with_pty(function(adapter, world)
			world.source = "exact bytes"
			prepare(adapter)
			helpers.assert_eq(world.hashed, "exact bytes")
			world.failure()
			helpers.assert_eq(world.errors, 1)
		end)
	end)

	helpers.it("returns the partial owner when the reserved receipt is not a fresh private file", function()
		local cases = {
			function(w) w.exists = false end,
			function(w) w.bytes = "x" end,
			function(w) w.classification = "other" end,
			function(w) w.classify_raise = true end,
			function(w) w.attributes = { mode = "directory" } end,
			function(w) w.attributes = { dev = "nil" } end,
			function(w) w.attributes = { ino = "nil" } end,
		}
		for index, arrange in ipairs(cases) do
			with_pty(function(adapter, world)
				arrange(world)
				local handle, ready = prepare(adapter)
				helpers.assert_true(handle ~= nil, "case " .. index)
				helpers.assert_eq(ready, false)
				helpers.assert_nil(handle.input)
				helpers.assert_eq(handle.executable, "/helper")
				helpers.assert_eq(handle.bind_input({ setInput = function(self) return self end }), false)
			end)
		end
	end)
end)

helpers.describe("native PTY private input", function()
	helpers.it("keeps the owner unprepared when the private input exceeds 65535 bytes", function()
		with_pty(function(adapter)
			local _, ready = prepare(adapter, { { "A", "" } })
			helpers.assert_eq(ready, true)
			local probe = prepare(adapter, { { "A", "" } })
			local base = #probe.input - 1
			local exact, exact_ready = prepare(adapter, { { "A", string.rep("x", 65535 - base) } })
			helpers.assert_eq(exact_ready, true)
			helpers.assert_eq(#exact.input, 65536)
			local over, over_ready = prepare(adapter, { { "A", string.rep("x", 65536 - base) } })
			helpers.assert_eq(over_ready, false)
			helpers.assert_true(over ~= nil)
			helpers.assert_nil(over.input)
		end)
	end)

	helpers.it("writes one version 1 line with the receipt, nonce, timeout and ordered pairs", function()
		with_pty(function(adapter)
			local handle = prepare(adapter, { { "A", "1" }, { "B", "" } }, 2500)
			helpers.assert_eq(handle.input:sub(-1), "\n")
			helpers.assert_eq(select(2, handle.input:gsub("\n", "")), 1)
			local input = Json.decode(handle.input)
			helpers.assert_eq(input.version, 1)
			helpers.assert_eq(input.timeout_ms, 2500)
			helpers.assert_eq(input.source_path, SOURCE)
			helpers.assert_eq(input.nonce, NONCE)
			helpers.assert_eq(input.receipt_path, PATH)
			helpers.assert_eq(input.environment, { { "A", "1" }, { "B", "" } })
			helpers.assert_eq(handle.executable, "/helper")
			helpers.assert_eq(handle.arguments, { "--managed-pty-worker", "2500" })
		end)
	end)
end)

helpers.describe("native PTY ownership", function()
	helpers.it("binds the private input only to a task that acknowledges it", function()
		with_pty(function(adapter)
			local handle = prepare(adapter)
			local seen
			helpers.assert_eq(handle.bind_input({ setInput = function(_, input) seen = input; return false end }), false)
			helpers.assert_eq(seen, handle.input)
			helpers.assert_eq(handle.bind_input({ setInput = function() error("refused") end }), false)
			helpers.assert_eq(handle.bind_input({ setInput = function(self) return self end }), true)
			helpers.assert_eq(handle.mark_start_attempted(), true)
			helpers.assert_eq(handle.bind_input({ setInput = function(self) return self end }), false)
		end)
	end)

	helpers.it("rolls back an undispatched receipt once and accepts no later use", function()
		with_pty(function(adapter, world)
			local handle = prepare(adapter)
			helpers.assert_eq(handle.rollback(), true)
			helpers.assert_eq(#world.removals, 1)
			helpers.assert_eq(world.removals[1].path, PATH)
			helpers.assert_eq(world.removals[1].expected, { status = "ok", content = "" })
			helpers.assert_eq(world.removals[1].fence, true)
			helpers.assert_eq(handle.rollback(), true)
			helpers.assert_eq(handle.mark_start_attempted(), false)
			helpers.assert_eq(handle.bind_input({ setInput = function(self) return self end }), false)
			helpers.assert_eq(handle.settle(0), true, "a cleaned receipt holds nothing")
			helpers.assert_eq(#world.removals, 1)
		end)
	end)

	helpers.it("refuses to remove a replaced receipt", function()
		with_pty(function(adapter, world)
			local handle = prepare(adapter)
			world.inode = 10
			helpers.assert_eq(handle.rollback(), false)
			helpers.assert_eq(#world.removals, 0)
		end)
	end)

	helpers.it("refuses oversized, unreadable and swapped receipts, then settles the exact one", function()
		with_pty(function(adapter, world)
			local handle = prepare(adapter)
			helpers.assert_eq(handle.settle(0), false, "not dispatched")
			handle.mark_start_attempted()
			local valid = proof()
			world.bytes = valid .. string.rep(" ", Receipt.maximum_bytes - #valid + 1)
			helpers.assert_eq(handle.settle(0), false)
			world.bytes = valid
			world.attributes = { size = "nil" }
			helpers.assert_eq(handle.settle(0), false)
			world.attributes = {}
			world.read_status = "absent"
			helpers.assert_eq(handle.settle(0), false)
			world.read_status = nil
			world.read_raise = true
			helpers.assert_eq(handle.settle(0), false)
			world.read_raise = nil
			world.on_read = function(w) w.inode = 10 end
			helpers.assert_eq(handle.settle(0), false, "swapped while read")
			world.on_read, world.inode = nil, 9
			helpers.assert_eq(handle.settle(78), false)
			helpers.assert_eq(#world.removals, 0)
			world.bytes = valid .. string.rep(" ", Receipt.maximum_bytes - #valid)
			helpers.assert_eq(handle.settle(0), true)
			helpers.assert_eq(world.removals[1].expected.content, world.bytes)
		end)
	end)
end)

helpers.describe("native PTY receipt removal", function()
	helpers.it("settles no receipt before dispatch and reads no replaced one", function()
		with_pty(function(adapter, world)
			local handle = prepare(adapter)
			world.bytes = proof()
			helpers.assert_eq(handle.settle(0), false)
			helpers.assert_eq(#world.removals, 0)
			handle.mark_start_attempted()
			local reads = 0
			world.on_read = function() reads = reads + 1 end
			world.inode = 10
			helpers.assert_eq(handle.settle(0), false)
			helpers.assert_eq(reads, 0)
		end)
	end)

	helpers.it("ignores a removal capability that is not a function", function()
		with_pty(function(adapter, world)
			local handle = prepare(adapter)
			handle.mark_start_attempted()
			world.bytes = proof()
			world.remove = function() return false, "pending", nil, "not callable" end
			helpers.assert_eq(handle.settle(0), false)
			world.remove = function() return true end
			helpers.assert_eq(handle.settle(0), true)
		end)
	end)

	helpers.it("retries an owned removal only through the returned capability", function()
		with_pty(function(adapter, world)
			local handle = prepare(adapter)
			handle.mark_start_attempted()
			world.bytes = proof()
			local answers = { "raise", false, true }
			local retries = 0
			world.remove = function()
				return false, "pending", nil, function()
					retries = retries + 1
					if answers[retries] == "raise" then error("refused") end
					return answers[retries]
				end
			end
			helpers.assert_eq(handle.settle(0), false)
			helpers.assert_eq(handle.settle(0), false)
			helpers.assert_eq(handle.settle(0), false)
			helpers.assert_eq(handle.settle(0), true)
			helpers.assert_eq(retries, 3)
			helpers.assert_eq(#world.removals, 1)
			helpers.assert_eq(handle.settle(0), true)
			helpers.assert_eq(retries, 3)
		end)
	end)
end)

return true
