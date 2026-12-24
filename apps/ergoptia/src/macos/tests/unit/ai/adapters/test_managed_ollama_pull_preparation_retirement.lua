--- tests/unit/ai/adapters/test_managed_ollama_pull_preparation_retirement.lua

--- ==============================================================================
--- MODULE: Managed Model Pull Receipt Retirement
--- DESCRIPTION:
--- Pins the refusal reasons of a receipt that proves no retirement and the
--- exact removal of the one that does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("core.lifecycle.engine.core.managed_ollama_pull_receipt")
local Pull = require("tests.support.ai.managed_pull_receipt_fixture")
local with_pull = Pull.with_pull
local prepare = Pull.prepare
local proof = Pull.proof
local task = Pull.task
local nonce_of = Pull.nonce_of
local receipt_path = Pull.receipt_path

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

helpers.describe("managed pull retirement", function()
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
end)

helpers.describe("managed pull receipt removal retries", function()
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
