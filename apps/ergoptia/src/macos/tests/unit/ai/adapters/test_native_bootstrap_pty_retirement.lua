--- tests/unit/ai/adapters/test_native_bootstrap_pty_retirement.lua

--- ==============================================================================
--- MODULE: Native Bootstrap PTY — Dispatched And Retired Owners
--- DESCRIPTION:
--- A dispatched owner can no longer be rolled back, and a receipt once proven
--- retired is not asked to prove it again when only its removal failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local NONCE = "12345678-abcd-4321-abcd-123456789abc"
local PATH = "/private/receipt"

--- A receipt a retired native worker leaves behind.
local RETIRED = Json.encode({ version = 1, nonce = NONCE, state = "retired", group_retired = true,
	guardian_reaped = true, pty_eof = true, handles_closed = true, status_valid = true,
	exit_status = 0, worker_status = 0, source_admitted = true })

--- Prepares one owner over a modelled receipt file.
--- @param body function fn(handle, world)
local function with_owner(body)
	helpers.with_stub_scope({ "ai.adapters.native_bootstrap_pty", "keyboard.adapters.karabiner.lease_helper",
		"core.fs.adapters.file_system", "core.crypto.crypto", "core.logger.engine.logger" }, function()
		local world = { bytes = "", removals = 0, channels = {}, removable = true }
		local logger = helpers.make_logger_stub()
		logger.error = function(channel) world.channels[#world.channels + 1] = channel end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function() return "/helper" end }
		package.loaded["core.crypto.crypto"] = { sha256_bytes = function(_, failure)
			world.failure = failure
			return string.rep("a", 64)
		end }
		package.loaded["core.fs.adapters.file_system"] = {
			create_secure_temp_file = function() return PATH end,
			classify_no_follow = function() return { mode = "file", dev = 7, ino = 9, size = #world.bytes }, "ok" end,
			read_with_status = function(path)
				if path == PATH and world.unreadable then return nil, "error" end
				return path == PATH and world.bytes or "#!/bin/sh\n", "ok"
			end,
			remove_if_unchanged = function()
				world.removals = world.removals + 1
				return world.removable
			end,
		}
		package.loaded["ai.adapters.native_bootstrap_pty"] = nil
		local adapter = helpers.load_with_stubs("ai.adapters.native_bootstrap_pty",
			{ host = { uuid = function() return NONCE end } })
		local handle, ready = adapter.prepare("/app/ensure.sh", {}, 1000)
		helpers.assert_eq(ready, true)
		body(handle, world)
	end)
end

helpers.describe("native PTY owner after dispatch", function()
	helpers.it("refuses a rollback and keeps the receipt", function()
		with_owner(function(handle, world)
			helpers.assert_eq(handle.mark_start_attempted(), true)
			helpers.assert_eq(handle.rollback(), false)
			helpers.assert_eq(world.removals, 0)
		end)
	end)

	helpers.it("removes a proven receipt later without reading it again", function()
		with_owner(function(handle, world)
			handle.mark_start_attempted()
			world.bytes, world.removable = RETIRED, false
			helpers.assert_eq(handle.settle(0), false)
			world.removable, world.unreadable = true, true
			helpers.assert_eq(handle.settle(0), true)
			helpers.assert_eq(world.removals, 2)
		end)
	end)

	helpers.it("reports a refused operation on its own log channel", function()
		with_owner(function(_, world)
			world.failure()
			helpers.assert_eq(world.channels, { "ai.adapters.native_bootstrap_pty" })
		end)
	end)
end)

return true
