--- tests/unit/core/fs/adapters/file_system/test_report_texts.lua

--- ==============================================================================
--- MODULE: File System Report Texts
--- DESCRIPTION:
--- Pins the exact line each refusal of the file adapter writes, its category for
--- an owner of the diagnostics, and the native methods it hands to the settings.
---
--- WHY:
--- These lines are what a user's log holds when a preference did not save. The
--- severity alone leaves the reader to guess which of twenty proofs refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local PrivateWriter = require("tests.support.core.fs.private_writer")

local returns, pack = World.assert_returns, table.pack
local refuse, raise, hold_lock = World.refuse, World.raise, World.hold_lock
local ok, ABSENT = PrivateWriter.ok, { status = "absent" }
local MODULE = "core.fs.adapters.file_system"
local PENDING = "prior staging cleanup remains pending: "
local RETARGET = "symlink target changed: /w/link"

--- The log so far, one "level text" line per record.
local function lines(world)
	local list = {}
	for index, entry in ipairs(world.log) do
		helpers.assert_eq(entry.scope, MODULE)
		list[index] = entry.level .. " " .. world.readable(entry.text)
	end
	return list
end

--- Runs a scenario over /w/a, and a link to it when asked.
local function with_file(content, scenario, options)
	World.with(function(world, fs)
		world.directory(World.LOCK_DIRECTORY)
		if content then world.file("/w/a", content) end
		scenario(world, fs)
	end, options)
end

--- A linked destination whose link changes its target at the nth proof that reads it.
local function with_link(nth, scenario)
	with_file(nil, function(world, fs)
		world.file("/w/real", "old")
		world.file("/w/other", "old")
		world.link("/w/link", "/w/real")
		if nth then world.at_probe("/w/link", nth, function() world.nodes["/w/link"].target = "/w/other" end) end
		scenario(world, fs)
	end)
end

helpers.describe("FileSystem write reports", function()
	helpers.it("name an unusable path, and a parent that is no folder", function()
		with_file("old", function(world, fs)
			fs.write("", "x")
			fs.write("/w/a/b/c", "x")
			helpers.assert_eq(lines(world)[1], "error write(): path must be a non-empty string.")
			helpers.assert_contains(lines(world)[2], "error write(): cannot resolve '/w/a/b/c' safely — ")
			world.before.mkdir = refuse(nil, "denied")
			fs.write("/w/new/file", "x")
			helpers.assert_eq(lines(world)[3], "error write(): cannot prepare parent directory '/w/new': "
				.. "cannot create parent directory '/w/new': denied.")
		end)
	end)

	helpers.it("name a route changed under the lock, before the publication and after it", function()
		with_link(nil, function(world, fs)
			world.after.lock = function() world.nodes["/w/link"].target = "/w/other" end
			returns(pack(fs.write("/w/link", "new")), false, RETARGET)
			helpers.assert_eq(lines(world), { "error write(): destination changed while acquiring its lock — " .. RETARGET })
		end)
		with_link(nil, function(world, fs)
			world.after.close = function(path)
				if world.readable(path) ~= "LOCK" then world.nodes["/w/link"].target = "/w/other" end
			end
			fs.write("/w/link", "new")
			helpers.assert_eq(lines(world)[1], "error write(): destination changed before publication — " .. RETARGET)
		end)
		with_link(nil, function(world, fs)
			world.after.rename = function() world.nodes["/w/link"].target = "/w/other" end
			fs.write("/w/link", "new")
			helpers.assert_eq(lines(world)[1], "error write(): content reached prior resolved target '/w/real' "
				.. "after symlink retarget — " .. RETARGET)
		end)
	end)

	helpers.it("name a source that changed, and an admission that was refused", function()
		with_file("old", function(world, fs)
			fs.write_if_unchanged("/w/a", "new", ok("other"))
			fs.write_if_unchanged("/w/a", "other", ok("other"))
			local function no() return false end
			fs.write_if_unchanged_admitted("/w/a", "new", ok("old"), nil, no)
			fs.write_if_unchanged_admitted("/w/a", "old", ok("old"), nil, no)
			helpers.assert_eq(lines(world), {
				"error write(): source changed before publication — ok",
				"error write(): source changed before unchanged acknowledgement: ok.",
				"error write(): publication admission refused.", "error write(): publication admission refused.",
			})
		end)
		with_link(7, function(world, fs)
			fs.write_if_unchanged("/w/link", "old", ok("old"))
			helpers.assert_eq(lines(world), { "error write(): no-op destination changed under its lock — " .. RETARGET .. "." })
		end)
	end)

	helpers.it("name a cleanup that raised", function()
		with_file("old", function(world, fs)
			world.after.rename = function()
				world.nodes["/w/a"] = nil
				require("core.fs.engine.dir").try_entries = raise("listing raised")
			end
			fs.write("/w/a", "new")
			local list = lines(world)
			helpers.assert_eq({ list[2], list[3] }, { "error write(): unexpected cleanup error for '/w/a' — listing raised.",
				"error write(): unexpected error on '/w/a' — listing raised; " .. PENDING .. "listing raised" })
		end)
	end)
end)

helpers.describe("FileSystem owner of the diagnostics", function()
	local CATEGORIES = {
		{ "an unusable path", function(_, fs, owner) fs.write_reporting("", "x", owner) end, { "publication" } },
		{ "a parent it cannot make", function(world, fs, owner)
			world.before.mkdir = refuse(nil, "denied")
			fs.write_reporting("/w/new/file", "x", owner)
		end, { "publication" } },
		{ "a refused admission", function(_, fs, owner)
			fs.write_if_unchanged_admitted("/w/a", "new", ok("old"), owner, function() return false end)
			fs.write_if_unchanged_admitted("/w/a", "old", ok("old"), owner, function() return false end)
		end, { "publication", "publication" } },
		{ "a source that changed", function(_, fs, owner)
			fs.write_if_unchanged("/w/a", "new", ok("other"), owner)
			fs.write_if_unchanged("/w/a", "other", ok("other"), owner)
		end, { "publication", "publication" } },
		{ "a stage left behind, then settled over a partial release", function(world, fs, owner)
			world.before.rmdir = refuse(nil, "denied")
			fs.write_reporting("/w/a", "new", owner)
			world.before.lock = refuse(nil, "busy")
			fs.write("/w/b", "x")
			world.before = { unlock = refuse(nil, "unlock refused") }
			fs.write("/w/b", "x")
		end, { "cleanup", "cleanup", "cleanup" } },
		{ "a stage settled under a lock it cannot release", function(world, fs, owner)
			world.before.rmdir = refuse(nil, "denied")
			fs.write_reporting("/w/a", "new", owner)
			world.before = {}
			hold_lock(world)
			fs.write("/w/b", "x")
		end, { "cleanup", "cleanup" }, { held = true } },
	}
	for _, case in ipairs(CATEGORIES) do
		helpers.it("hears of " .. case[1], function()
			with_file("old", function(world, fs)
				local heard = {}
				case[2](world, fs, function(category) heard[#heard + 1] = category end)
				helpers.assert_eq(heard, case[3])
			end, case[4])
		end)
	end

	helpers.it("hears of a route that changed at each of its proofs", function()
		for nth, expected in pairs({ [3] = { "publication" }, [7] = { "publication" } }) do
			with_link(nth, function(_, fs)
				local heard = {}
				fs.write_if_unchanged("/w/link", "old", ok("old"), function(category) heard[#heard + 1] = category end)
				helpers.assert_eq(heard, expected, "proof " .. nth)
			end)
		end
		for _, moment in ipairs({ "close", "rename" }) do
			with_link(nil, function(world, fs)
				local heard = {}
				world.after[moment] = function(path)
					if world.readable(path) ~= "LOCK" then world.nodes["/w/link"].target = "/w/other" end
				end
				fs.write_reporting("/w/link", "new", function(category) heard[#heard + 1] = category end)
				helpers.assert_eq(heard, { "publication", "cleanup" }, moment)
			end)
		end
	end)

	helpers.it("hears of a private file whose identity cannot be proven, before and after", function()
		PrivateWriter.with("old", function(world, _, write, owner)
			world.before.rmdir = refuse(nil, "denied")
			world.before.rename = nil
			world.after.close = function(path)
				if world.readable(path) ~= "LOCK" then world.file("/w/a", "old") end
			end
			local written, detail = write("new", ok("old"))
			helpers.assert_eq({ written, detail }, { false, "private publication cleanup remains pending" })
			helpers.assert_eq(owner.categories, { "identity_changed", "publication", "cleanup" })
		end)
	end)
end)

helpers.describe("FileSystem removal, receipt and append reports", function()
	helpers.it("name each refused release of a removal, then its partial one", function()
		with_file("ours", function(world, fs)
			world.before.lock = refuse(nil, "busy")
			fs.remove_if_unchanged("/w/a", ok("ours"))
			world.before = {}
			hold_lock(world)
			local _, _, _, cleanup = fs.remove_if_unchanged("/w/a", ok("ours"))
			cleanup()
			world.before.unlock = refuse(true)
			cleanup()
			helpers.assert_eq(lines(world), {
				"error Conditional removal lock refused: busy.",
				"error Conditional removal release failed: " .. World.NOT_RELEASED .. ".",
				"error Conditional removal release remains pending: " .. World.STILL_HELD .. ".",
				"warn Conditional removal release was partial: attempt to use a closed file.",
			})
		end, { held = true })
	end)

	helpers.it("name what an append met", function()
		with_file("one", function(world, fs)
			world.before.attributes = refuse(nil, "denied", 13)
			fs.append("/w/a", "x")
			world.before.attributes = refuse({ mode = "named pipe" })
			fs.append("/w/a", "x")
			world.before = { open = refuse(nil, "denied") }
			fs.append("/w/a", "x")
			world.before = { open = raise("boom") }
			fs.append("/w/a", "x")
			world.before = { write = refuse(nil), close = refuse(false) }
			fs.append("/w/a", "x")
			helpers.assert_eq(lines(world), {
				"error append(): cannot inspect the destination — denied",
				"error append(): destination is not a regular file (named pipe).",
				"error append(): cannot open '/w/a' for appending — denied",
				"error append(): unexpected error on '/w/a' — boom",
				"error append(): native write failed.", "error append(): native close failed.",
			})
		end)
	end)

	helpers.it("name the line that tried to change a sealed receipt", function()
		PrivateWriter.with(nil, function(_, _, write)
			local _, _, receipt = write("new", ABSENT)
			local _, refusal = pcall(function() receipt.owner = 1 end)
			helpers.assert_contains(refusal, "test_report_texts.lua:")
		end)
	end)
end)

helpers.describe("FileSystem preparation and ports", function()
	helpers.it("answers the reason an unresolved parent route was refused for", function()
		with_file(nil, function(world, fs)
			world.link("/w/loop", "/w/loop")
			local prepared, detail = fs.prepare_parent_for_create("/w/loop/file")
			helpers.assert_eq(prepared, false)
			helpers.assert_contains(detail, "symlink")
			helpers.assert_eq(lines(world), { "error prepare_parent_for_create(): refused '/w/loop/file' — " .. detail })
		end)
	end)

	helpers.it("prepares the working folder of a bare name", function()
		with_file(nil, function(_, fs) returns(pack(fs.prepare_parent_for_create("bare")), true) end)
	end)

	helpers.it("hands its own methods to the settings, whatever is exported later", function()
		with_file(nil, function(_, fs)
			local names = { "read_with_status", "write_if_unchanged", "write_if_unchanged_admitted", "remove_if_unchanged",
				"remove_if_unchanged_admitted", "remove_exact", "delete", "publication_receipt_view",
				"publication_receipt_chain_restore" }
			local methods = {}
			for index, name in ipairs(names) do
				methods[index] = fs[name]
				fs[name] = function() end
			end
			local ports = pack(fs.configuration_ports())
			helpers.assert_true(rawequal(ports[1], fs))
			helpers.assert_eq(ports.n, #names + 1)
			for index, method in ipairs(methods) do helpers.assert_true(rawequal(ports[index + 1], method), names[index]) end
		end)
	end)

	helpers.it("is checked against the shared port when it loads", function()
		helpers.with_fresh_modules({ "core.fs.engine.ports" }, function()
			local checked = {}
			package.loaded["core.fs.engine.ports"] = { check_owner = function(owner) checked[#checked + 1] = owner end }
			World.with(function(_, fs) helpers.assert_true(rawequal(checked[#checked], fs)) end)
		end)
	end)
end)

return true
