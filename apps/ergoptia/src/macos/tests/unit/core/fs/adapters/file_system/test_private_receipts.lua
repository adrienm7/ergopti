--- tests/unit/core/fs/adapters/file_system/test_private_receipts.lua

--- ==============================================================================
--- MODULE: FileSystem Private Publication Receipts
--- DESCRIPTION:
--- A write with a private diagnostic owner returns an opaque receipt: what was
--- published, by which inode, and what is still owed. A caller restores the
--- user's previous configuration on its word, so it must name the inode this
--- process renamed and never a file that merely holds the same bytes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local PrivateWriter = require("tests.support.core.fs.private_writer")

local returns = World.assert_returns
local pack = table.pack
local refuse, hold_lock, NOT_RELEASED = World.refuse, World.hold_lock, World.NOT_RELEASED

local STAGE, PAYLOAD = "/w/a.STAGE1", "/w/a.STAGE1/payload"
local LOCKED, UNLOCK = "open a+ LOCK\nlock LOCK\n", "unlock LOCK"
local ok, with_private, ABSENT = PrivateWriter.ok, PrivateWriter.with, { status = "absent" }


helpers.describe("FileSystem private publication", function()
	helpers.it("returns a sealed receipt of the exact publication", function()
		with_private("old", function(world, fs, write, owner)
			local result = pack(write("new", ok("old")))
			local receipt = result[3]
			helpers.assert_eq({ result.n, result[1], result[2], type(receipt) }, { 3, true, nil, "table" })
			helpers.assert_eq({ next(receipt), getmetatable(receipt) }, { nil, false })
			local assigned, refusal = pcall(function() receipt.retry = nil end)
			helpers.assert_eq(assigned, false)
			helpers.assert_contains(refusal, "native publication capabilities are immutable")
			returns(pack(fs.publication_receipt_view(receipt, "/w/a", ok("old"), "new", owner.on_error)),
				{ published = true, source = ok("new") })
			world.take_trace()
			returns(pack(receipt.is_settled()), true)
			returns(pack(receipt.matches_source()), true)
			returns(pack(receipt.retry()), true)
			helpers.assert_eq({ world.take_trace(), owner.categories }, { "", {} })
		end)
	end)

	helpers.it("shows its view to the exact invocation only, and detached", function()
		with_private("old", function(_, fs, write, owner)
			local _, _, receipt = write("new", ok("old"))
			local function view(...) return fs.publication_receipt_view(...) end
			for _, case in ipairs({
				{ {}, "/w/a", ok("old"), "new", owner.on_error }, { 5, "/w/a", ok("old"), "new", owner.on_error },
				{ receipt, "/w/b", ok("old"), "new", owner.on_error }, { receipt, "/w/a", ok("other"), "new", owner.on_error },
				{ receipt, "/w/a", ABSENT, "new", owner.on_error }, { receipt, "/w/a", nil, "new", owner.on_error },
				{ receipt, "/w/a", ok("old"), "other", owner.on_error }, { receipt, "/w/a", ok("old"), "new", function() end },
				{ receipt, "/w/a", ok("old"), "new", nil },
			}) do returns(pack(view(table.unpack(case, 1, 5))), nil) end
			local first = view(receipt, "/w/a", ok("old"), "new", owner.on_error)
			first.published, first.source.content = false, "altered"
			helpers.assert_eq(view(receipt, "/w/a", ok("old"), "new", owner.on_error), { published = true, source = ok("new") })
		end)
	end)

	helpers.it("compares no content for an expected absence", function()
		with_private(nil, function(_, fs, write, owner)
			local _, _, receipt = write("new", ABSENT)
			returns(pack(fs.publication_receipt_view(receipt, "/w/a", { status = "absent", content = "x" }, "new", owner.on_error)),
				{ published = true, source = ok("new") })
		end)
	end)

	helpers.it("acknowledges unchanged bytes without publishing them", function()
		with_private("old", function(world, fs, write, owner)
			local written, detail, receipt = write("old", ok("old"))
			helpers.assert_eq({ written, detail, world.take_trace() }, { true, nil, LOCKED .. UNLOCK })
			returns(pack(fs.publication_receipt_view(receipt, "/w/a", ok("old"), "old", owner.on_error)),
				{ published = false, unchanged = true, source = ok("old") })
			returns(pack(receipt.matches_source()), true)
			world.file("/w/a", "old")
			returns(pack(receipt.matches_source()), false)
		end)
	end)

	helpers.it("returns no receipt for a clean refusal or without a private owner", function()
		with_private("old", function(world, fs, write)
			returns(pack(write("new", ok("other"))), false, "ok")
			world.before.lock = refuse(nil, "busy")
			returns(pack(write("new", ok("old"))), false, "busy")
			world.before = {}
			returns(pack(fs.write_private_if_unchanged("/w/a", "new", ok("old"))), true, nil)
			returns(pack(fs.write_reporting("/w/a", "next", function() end)), true, nil)
		end)
	end)
end)


helpers.describe("FileSystem private publication identity", function()
	helpers.it("needs the native identity of the file it replaces", function()
		for _, odd in ipairs({ { "dev" }, { "ino" }, { "dev", "7" }, { "ino", "8" }, { "dev", 7.5 }, { "ino", 8.5 } }) do
			for _, candidate in ipairs({ "new", "old" }) do
				with_private("old", function(world, _, write, owner)
					world.after.symlinkAttributes = function(path, result)
						if path == "/w/a" then result[1][odd[1]] = odd[2] end
					end
					returns(pack(write(candidate, ok("old"))), false, "private source identity is unavailable")
					helpers.assert_eq({ owner.categories, world.bytes("/w/a") }, { { "publication" }, "old" })
				end)
			end
		end
	end)

	helpers.it("refuses a preimage replaced by the same bytes before the rename", function()
		with_private("old", function(world, _, write)
			world.after.close = function(path) if world.readable(path) == PAYLOAD then world.file("/w/a", "old") end end
			returns(pack(write("new", ok("old"))), false, "private preimage identity changed")
			helpers.assert_eq({ world.bytes("/w/a"), world.names("/w") }, { "old", "a,cwd,home" })
		end)
		with_private("old", function(world, _, write)
			world.after.close = function(path) if world.readable(path) == PAYLOAD then world.nodes["/w/a"] = nil end end
			returns(pack(write("new", ABSENT)), false, "private preimage identity changed")
			helpers.assert_eq(world.bytes("/w/a"), nil)
		end)
	end)

	helpers.it("refuses an unchanged preimage replaced by the same bytes", function()
		with_private("old", function(world, _, write)
			world.after.lock = function() world.at_probe("/w/a", 3, function() world.file("/w/a", "old") end) end
			returns(pack(write("old", ok("old"))), false, "private unchanged preimage identity changed")
		end)
	end)

	helpers.it("answers for its own inode when another one takes the name at once", function()
		with_private("old", function(world, fs, write, owner)
			world.after.rename = function() world.file("/w/a", "new") end
			local written, detail, receipt = write("new", ok("old"))
			helpers.assert_eq({ written, detail, owner.categories }, { false, "private published file identity changed", { "publication" } })
			returns(pack(fs.publication_receipt_view(receipt, "/w/a", ok("old"), "new", owner.on_error)),
				{ published = true, source = ok("new") })
			returns(pack(receipt.is_settled()), true)
			returns(pack(receipt.matches_source()), false)
		end)
	end)
end)


helpers.describe("FileSystem private receipt source", function()
	local function published(change, expected)
		with_private("old", function(world, _, write)
			local _, _, receipt = write("new", ok("old"))
			change(world)
			returns(pack(receipt.matches_source()), expected)
		end)
	end

	helpers.it("matches its own inode and bytes only", function()
		published(function(world) world.file("/w/a", "new") end, false)
		published(function(world) world.nodes["/w/a"].dev = 8 end, false)
		published(function(world) world.edit("/w/a", "wen") end, false)
		published(function(world) world.edit("/w/a", "longer") end, false)
		published(function(world) world.nodes["/w/a"] = nil end, false)
		published(function(world) world.nodes["/w/a"].mode = "directory" end, false)
		published(function(world) world.edit("/w/a", "new") end, true)
	end)

	helpers.it("rechecks the inode and the route after reading the bytes", function()
		with_private("old", function(world, _, write)
			local _, _, receipt = write("new", ok("old"))
			local node = world.nodes["/w/a"]
			-- Proofs of the final entry: route 1, inode 2, read 3 to 5, inode 6, route 7.
			for nth, expected in ipairs({ false, false, false, false, false, false, false, true }) do
				world.before = {}
				world.nodes["/w/a"] = node
				world.at_probe("/w/a", nth, function() world.file("/w/a", "new"); world.link("/w/a", "/w/b") end)
				returns(pack(receipt.matches_source()), expected)
			end
			world.before = {}
			world.nodes["/w/a"] = node
			world.at_probe("/w/a", 6, function() world.file("/w/a", "new") end)
			returns(pack(receipt.matches_source()), false)
		end)
	end)

	helpers.it("matches the prior state when nothing was published", function()
		for _, case in ipairs({ { nil, ABSENT }, { "old", ok("old") } }) do
			with_private(case[1], function(world, fs, write, owner)
				world.before.rename = refuse(nil, "denied")
				hold_lock(world)
				local written, detail, receipt = write("new", case[2])
				helpers.assert_eq({ written, detail }, { false, NOT_RELEASED })
				returns(pack(fs.publication_receipt_view(receipt, "/w/a", case[2], "new", owner.on_error)),
					{ published = false, source = case[2] })
				world.before = {}
				returns(pack(receipt.matches_source()), true)
				world.file("/w/a", "old")
				returns(pack(receipt.matches_source()), false)
			end, { held = true })
		end
	end)

	helpers.it("never matches a source it never identified", function()
		with_private(nil, function(world, _, write)
			hold_lock(world)
			local _, _, receipt = write("new", ok("old"))
			world.before = {}
			world.file("/w/a", "old")
			returns(pack(receipt.matches_source()), false)
		end, { held = true })
	end)
end)


--- Publishes, then leaves the empty stage folder owed.
local function owing(scenario, options)
	with_private("old", function(world, fs, write, owner)
		world.before.rmdir = refuse(nil, "denied")
		local written, detail, receipt = write("new", ok("old"))
		helpers.assert_eq({ written, detail, owner.categories },
			{ false, "private publication cleanup remains pending", { "cleanup" } })
		returns(pack(receipt.is_settled()), false)
		world.take_trace()
		owner.categories = {}
		scenario(world, receipt, owner, fs)
	end, options)
end


helpers.describe("FileSystem private receipt retry", function()
	helpers.it("releases the exact lock it kept, and reports each refusal", function()
		with_private("old", function(world, _, write, owner)
			hold_lock(world)
			local written, detail, receipt = write("new", ok("old"))
			helpers.assert_eq({ written, detail, owner.categories }, { false, NOT_RELEASED, { "publication" } })
			returns(pack(receipt.is_settled()), false)
			world.take_trace()
			returns(pack(receipt.retry()), false)
			helpers.assert_eq({ owner.categories, receipt.is_settled() }, { { "publication", "cleanup" }, false })
			world.before.unlock = refuse(true)
			returns(pack(receipt.retry()), true)
			helpers.assert_eq({ #owner.categories, receipt.is_settled(), world.take_trace() }, { 3, true, "" })
			returns(pack(receipt.retry()), true)
			helpers.assert_eq(#owner.categories, 3)
		end, { held = true })
	end)

	helpers.it("keeps its lock while the source is not its own", function()
		with_private("old", function(world, _, write)
			hold_lock(world)
			local _, _, receipt = write("new", ok("old"))
			local node = world.nodes["/w/a"]
			world.file("/w/a", "new")
			world.before = {}
			world.before.unlock = refuse(true)
			returns(pack(receipt.retry()), false)
			returns(pack(receipt.is_settled()), false)
			world.nodes["/w/a"] = node
			returns(pack(receipt.retry()), true)
		end, { held = true })
	end)

	helpers.it("settles its owed stage under a new lock", function()
		owing(function(world, receipt, owner)
			returns(pack(receipt.retry()), false)
			helpers.assert_eq({ world.take_trace(), owner.categories }, { LOCKED .. UNLOCK, { "cleanup" } })
			world.before.rmdir = nil
			returns(pack(receipt.retry()), true)
			helpers.assert_eq({ world.take_trace(), owner.categories }, { LOCKED .. "rmdir " .. STAGE .. "\n" .. UNLOCK, { "cleanup" } })
			returns(pack(receipt.is_settled()), true)
		end)
	end)

	helpers.it("is settled by the write that removed its stage first", function()
		owing(function(world, receipt, _, fs)
			world.before.rmdir = nil
			returns(pack(fs.write("/w/b", "x")), true, nil)
			world.take_trace()
			returns(pack(receipt.retry()), true)
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)

	helpers.it("reports a refused lock, and rechecks its source under the one it takes", function()
		owing(function(world, receipt, owner)
			world.before.rmdir, world.before.lock = nil, refuse(nil, "busy")
			returns(pack(receipt.retry()), false)
			helpers.assert_eq(owner.categories, { "cleanup" })
			world.before.lock = nil
			local node = world.nodes["/w/a"]
			world.after.lock = function() world.file("/w/a", "new") end
			returns(pack(receipt.retry()), false)
			helpers.assert_eq(world.stage("/w/a", 1) ~= nil, true, "a foreign source leaves the stage alone")
			world.after.lock = nil
			world.nodes["/w/a"] = node
			world.take_trace()
			returns(pack(receipt.retry()), true)
			helpers.assert_eq(world.take_trace(), "rmdir " .. STAGE .. "\n" .. UNLOCK, "the lock kept is not taken twice")
		end)
	end)
end)


helpers.describe("FileSystem private receipt partial settlement", function()
	helpers.it("takes no lock for a source that is not its own", function()
		owing(function(world, receipt)
			world.before.rmdir = nil
			world.file("/w/a", "new")
			returns(pack(receipt.retry()), false)
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)

	helpers.it("reports a partial release, and a stage settled without its lock", function()
		owing(function(world, receipt, owner)
			world.before = { unlock = refuse(nil, "unlock refused") }
			returns(pack(receipt.retry()), true)
			helpers.assert_eq(owner.categories, { "cleanup" })
		end)
		owing(function(world, receipt, owner)
			world.before = {}
			hold_lock(world)
			returns(pack(receipt.retry()), false)
			helpers.assert_eq({ owner.categories, receipt.is_settled() }, { { "cleanup" }, false })
			world.take_trace()
			world.before = { unlock = refuse(true) }
			returns(pack(receipt.retry()), true)
			helpers.assert_eq(world.take_trace(), "", "the settled stage is not removed twice")
		end, { held = true })
	end)

	helpers.it("owns the stage of a refused publication", function()
		with_private("old", function(world, fs, write, owner)
			world.before.rmdir, world.before.rename = refuse(nil, "denied"), refuse(nil, "refused")
			local written, detail, receipt = write("new", ok("old"))
			helpers.assert_eq({ written, detail }, { false, "private publication cleanup remains pending" })
			returns(pack(fs.publication_receipt_view(receipt, "/w/a", ok("old"), "new", owner.on_error)),
				{ published = false, source = ok("old") })
			returns(pack(receipt.is_settled()), false)
			world.before = {}
			returns(pack(receipt.retry()), true)
			helpers.assert_eq(world.names("/w"), "a,cwd,home")
		end)
	end)
end)

return true
