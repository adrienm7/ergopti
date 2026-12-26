--- tests/unit/ai/adapters/test_managed_ollama_pull_file_guards.lua

--- ==============================================================================
--- MODULE: Managed Pull Private File Guards
--- DESCRIPTION:
--- Each owned file is checked before it is read, hashed or removed: a size that
--- cannot be true, an oversized or moved file, a removed path that was reused
--- and a removal the native port would refuse.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pull = require("tests.support.ai.managed_pull_anchor_fixture")
local PYTHON = Pull.PYTHON
local digest = Pull.digest
local with_pull = Pull.with_pull
local task = Pull.task
local dispatched = Pull.dispatched
local sealed = Pull.sealed
local refused = Pull.refused

--- Counts every native read of one path.
local function count_reads(world, path)
	local reads = { count = 0 }
	world.on_read = function(read) if read == path then reads.count = reads.count + 1 end end
	return reads
end

helpers.describe("owned reserved files", function()
	helpers.it("removes nothing while a file reports a negative or fractional size", function()
		for _, size in ipairs({ -1, 0.5 }) do
			with_pull(function(adapter, world)
				local handle = adapter.prepare_owned("m", 11434, PYTHON)
				world.files["/private/r1"].size = size
				helpers.assert_eq(handle.rollback(), false, "size " .. size)
				helpers.assert_eq(world.removals, {})
			end)
		end
	end)

	helpers.it("never reads an oversized receipt", function()
		with_pull(function(adapter, world)
			local pull = dispatched(adapter, world)
			pull.receipt_write()
			local file = world.files[pull.receipt]
			file.bytes = file.bytes .. string.rep(" ", 4097 - #file.bytes)
			local reads = count_reads(world, pull.receipt)
			refused(adapter, pull, 0, "receipt_unreadable")
			helpers.assert_eq(reads.count, 0)
		end)
	end)

	helpers.it("does not read a path again once it removed it, even on a reused inode", function()
		with_pull(function(adapter, world)
			local pull = { handle = adapter.prepare_owned("m", 11434, PYTHON), task = task() }
			pull.handle.bind_input(pull.task)
			local original = world.files["/private/r1"]
			world.refuse_removal = "/private/r2"
			helpers.assert_eq(adapter.rollback(pull.task), false)
			world.files["/private/r1"] = original
			local reads = count_reads(world, "/private/r1")
			adapter.mark_start_attempted(pull.task)
			refused(adapter, pull, 0, "receipt_unreadable")
			helpers.assert_eq(reads.count, 0)
		end)
	end)

	helpers.it("asks each removal with the read status the file system port requires", function()
		sealed(function(adapter, world, pull)
			local files = require("core.fs.adapters.file_system")
			local remove = files.remove_if_unchanged
			files.remove_if_unchanged = function(path, expected, ...)
				if expected.status ~= "ok" then return false end
				return remove(path, expected, ...)
			end
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
			helpers.assert_eq(#world.removals, 4)
		end)
	end)

	helpers.it("remembers an unlink that its resumed capability reports", function()
		sealed(function(adapter, world, pull)
			world.remove = { [pull.receipt] = function()
				world.remove, world.files[pull.receipt] = nil, nil
				return false, "pending", { removed = false }, function() return true, nil, true end
			end }
			Pull.unsettled(adapter, pull)
			world.refuse_removal = pull.anchor
			refused(adapter, pull, 0, "anchor_not_removed")
			world.refuse_removal = nil
			helpers.assert_eq(adapter.retire(pull.task, 0), true)
		end)
	end)
end)

helpers.describe("operation material before any read", function()
	for label, arrange in pairs({
		["an oversized file"] = function(world, pull) world.files[pull.window].size = 16385 end,
		["an unexpected entry"] = function(world, pull) world.put(pull.directory .. "/extra", "x") end,
	}) do
		helpers.it("reads no material beside " .. label, function()
			sealed(function(adapter, world, pull)
				arrange(world, pull)
				local reads = count_reads(world, pull.authority)
				refused(adapter, pull, 0, "operation_files_mismatch")
				helpers.assert_eq(reads.count, 0)
			end)
		end)
	end

	helpers.it("lists nothing inside a directory that is no longer private", function()
		sealed(function(adapter, world, pull)
			world.files[pull.directory].permissions = "rwxr-xr-x"
			local listings = 0
			world.listing = function()
				listings = listings + 1
				return { names = {}, truncated = false }
			end
			refused(adapter, pull, 0, "operation_files_mismatch")
			helpers.assert_eq(listings, 0)
		end)
	end)
end)

helpers.describe("operation material read and hashed", function()
	helpers.it("refuses a file whose reported size differs from its bytes", function()
		sealed(function(adapter, world, pull)
			world.files[pull.window].size = #world.files[pull.window].bytes - 1
			refused(adapter, pull, 0, "operation_files_mismatch")
			helpers.assert_eq(world.removals, {})
		end)
	end)

	helpers.it("hashes no content of a file or directory that moved while it was read", function()
		for label, move in pairs({
			file = function(world, pull) world.files[pull.window].ino = 4242 end,
			directory = function(world, pull) world.files[pull.directory].ino = 4242 end,
		}) do
			sealed(function(adapter, world, pull)
				local hashed = {}
				world.digest = function(bytes)
					hashed[#hashed + 1] = bytes
					return digest(bytes)
				end
				world.on_read = function(path) if path == pull.window then move(world, pull) end end
				refused(adapter, pull, 0, "operation_files_mismatch")
				helpers.assert_eq(hashed, { "authority content" }, label)
			end)
		end
	end)

	helpers.it("removes nothing when a file is swapped while it is hashed", function()
		sealed(function(adapter, world, pull)
			world.digest = function(bytes)
				if bytes == "window content" then world.files[pull.window].ino = 4242 end
				return digest(bytes)
			end
			refused(adapter, pull, 0, "operation_files_mismatch")
			helpers.assert_eq(world.removals, {})
		end)
	end)
end)

return true
