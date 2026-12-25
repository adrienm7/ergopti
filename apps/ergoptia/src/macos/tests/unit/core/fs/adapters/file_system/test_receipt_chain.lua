--- tests/unit/core/fs/adapters/file_system/test_receipt_chain.lua

--- ==============================================================================
--- MODULE: FileSystem Publication Receipt Chain
--- DESCRIPTION:
--- publication_receipt_chain_restore() lets a first receipt answer again once a
--- later write was undone. It may trust only the three receipts of that exact
--- lineage: a foreign file with the same bytes would make a caller believe the
--- user's configuration is the one it published.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local PrivateWriter = require("tests.support.core.fs.private_writer")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise, hold_lock = World.refuse, World.raise, World.hold_lock
local ok, with_private = PrivateWriter.ok, PrivateWriter.with


--- Publishes old -> one -> two -> one, and returns the three receipts.
local function lineage(write)
	local _, _, previous = write("one", ok("old"))
	local _, _, forward = write("two", ok("one"))
	local _, _, inverse = write("one", ok("two"))
	return previous, forward, inverse
end

--- Acknowledges the same unchanged file many times: any three of these
--- receipts form a genuine lineage, so only the ownership rules can refuse.
local function acknowledgements(write, count)
	local receipts = {}
	for index = 1, count do receipts[index] = select(3, write("old", ok("old"))) end
	return receipts
end


helpers.describe("FileSystem.publication_receipt_chain_restore", function()
	helpers.it("renews the first receipt through its exact inverse, once", function()
		with_private("old", function(_, fs, write)
			local previous, forward, inverse = lineage(write)
			returns(pack(previous.matches_source()), false)
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), true)
			returns(pack(previous.matches_source()), true)
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), false)
			returns(pack(previous.matches_source()), true)
		end)
	end)

	helpers.it("accepts an unchanged acknowledgement as a link of the chain", function()
		with_private("old", function(_, fs, write)
			local _, _, previous = write("one", ok("old"))
			local _, _, forward = write("one", ok("one"))
			local _, _, inverse = write("one", ok("one"))
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), true)
			returns(pack(previous.matches_source()), true)
		end)
	end)

	helpers.it("refuses receipts that are not this lineage", function()
		with_private("old", function(world, fs, write)
			local restore = fs.publication_receipt_chain_restore
			local previous, forward, inverse = lineage(write)
			world.file("/w/b", "old")
			local _, _, elsewhere = write("one", ok("old"), "/w/b")
			for _, case in ipairs({
				{ {}, forward, inverse }, { previous, {}, inverse }, { previous, forward, {} },
				{ 5, forward, inverse }, { previous, 5, inverse }, { previous, forward, 5 },
				{ previous, previous, inverse }, { previous, forward, forward }, { previous, forward, previous },
				{ forward, previous, inverse }, { previous, inverse, forward }, { elsewhere, forward, inverse },
			}) do returns(pack(restore(case[1], case[2], case[3])), false) end
			returns(pack(previous.matches_source()), false)
			returns(pack(restore(previous, forward, inverse)), true)
		end)
	end)

	helpers.it("refuses a chain whose current file is no longer the inverse", function()
		with_private("old", function(world, fs, write)
			local previous, forward, inverse = lineage(write)
			local node = world.nodes["/w/a"]
			world.file("/w/a", "one")
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), false)
			-- A refusal consumes nothing.
			world.nodes["/w/a"] = node
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), true)
		end)
	end)

	helpers.it("refuses a chain broken by a foreign replacement between two links", function()
		with_private("old", function(world, fs, write)
			local _, _, previous = write("one", ok("old"))
			world.file("/w/a", "one")
			local _, _, forward = write("two", ok("one"))
			local _, _, inverse = write("one", ok("two"))
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), false)
		end)
		with_private("old", function(world, fs, write)
			local _, _, previous = write("one", ok("old"))
			local _, _, forward = write("two", ok("one"))
			world.file("/w/a", "two")
			local _, _, inverse = write("one", ok("two"))
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), false)
		end)
	end)
end)


helpers.describe("FileSystem.publication_receipt_chain_restore ownership", function()
	helpers.it("restores the old identity when the last check fails or raises", function()
		for _, break_check in ipairs({
			function(world) world.file("/w/a", "one") end,
			function() require("core.fs.engine.dir").try_entries = raise("listing raised") end,
		}) do
			with_private("old", function(world, fs, write)
				local previous, forward, inverse = lineage(write)
				local node = world.nodes["/w/a"]
				local listed = require("core.fs.engine.dir").try_entries
				-- The inverse's own check reads the entry seven times; the eighth is the
				-- renewed receipt's.
				world.at_probe("/w/a", 8, function()
					break_check(world)
					if world.nodes["/w/a"] == node then world.nodes["/w/a"] = nil end
				end)
				returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), false)
				world.before, world.nodes["/w/a"] = {}, node
				require("core.fs.engine.dir").try_entries = listed
				returns(pack(previous.matches_source()), false)
				returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), true)
			end)
		end
	end)

	helpers.it("refuses an inverse that still owes its lock", function()
		with_private("old", function(world, fs, write)
			local _, _, previous = write("one", ok("old"))
			local _, _, forward = write("two", ok("one"))
			hold_lock(world)
			local _, _, inverse = write("one", ok("two"))
			world.before = {}
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), false)
			world.before.unlock = refuse(true)
			returns(pack(inverse.retry()), true)
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), true)
		end, { held = true })
	end)

	helpers.it("needs three distinct receipts, and an inverse not used before", function()
		with_private("old", function(_, fs, write)
			local r = acknowledgements(write, 6)
			local restore = fs.publication_receipt_chain_restore
			returns(pack(restore(r[1], r[1], r[2])), false)
			returns(pack(restore(r[1], r[2], r[1])), false)
			returns(pack(restore(r[1], r[2], r[2])), false)
			returns(pack(restore(r[1], r[2], r[3])), true)
			returns(pack(restore(r[4], r[5], r[3])), false)
			returns(pack(restore(r[1], r[2], r[6])), true)
			returns(pack(restore(r[3], r[4], r[5])), true)
		end)
	end)

	helpers.it("refuses a nested restoration sharing any one receipt", function()
		for shared = 1, 3 do
			for position = 1, 3 do
				with_private("old", function(world, fs, write)
					local r = acknowledgements(write, 5)
					local inner = { r[4], r[5] }
					table.insert(inner, position, r[shared])
					local nested
					world.at_probe("/w/a", 1, function()
						nested = pack(fs.publication_receipt_chain_restore(inner[1], inner[2], inner[3]))
					end)
					returns(pack(fs.publication_receipt_chain_restore(r[1], r[2], r[3])), true)
					returns(nested, false)
				end)
			end
		end
	end)
end)


helpers.describe("FileSystem.publication_receipt_chain_restore final checks", function()
	helpers.it("accepts an inverse that settled its own stage", function()
		with_private("old", function(world, fs, write)
			local _, _, previous = write("one", ok("old"))
			local _, _, forward = write("two", ok("one"))
			world.before.rmdir = refuse(nil, "denied")
			local _, _, inverse = write("one", ok("two"))
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), false)
			world.before.rmdir = nil
			returns(pack(inverse.retry()), true)
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), true)
		end)
	end)

	helpers.it("needs both final checks, each on its own", function()
		-- The entry is read 7 times by the inverse, 7 by the renewed receipt, 7 by the inverse again.
		for _, window in ipairs({ { 8, 15 }, { 15, 22 } }) do
			with_private("old", function(world, fs, write)
				local previous, forward, inverse = lineage(write)
				local node, reads = world.nodes["/w/a"], 0
				world.before.symlinkAttributes = function(path)
					if path ~= "/w/a" then return end
					reads = reads + 1
					local foreign = reads >= window[1] and reads < window[2]
					if foreign and world.nodes["/w/a"] == node then world.file("/w/a", "one") end
					if not foreign then world.nodes["/w/a"] = node end
				end
				returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), false)
			end)
		end
	end)

	helpers.it("refuses a second restoration started inside the first", function()
		with_private("old", function(world, fs, write)
			local previous, forward, inverse = lineage(write)
			local nested
			world.at_probe("/w/a", 1, function()
				nested = pack(fs.publication_receipt_chain_restore(previous, forward, inverse))
			end)
			returns(pack(fs.publication_receipt_chain_restore(previous, forward, inverse)), true)
			returns(nested, false)
		end)
	end)
end)

return true
