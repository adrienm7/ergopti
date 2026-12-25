--- tests/unit/core/fs/adapters/ledger/test_append_flush.lua

--- ==============================================================================
--- MODULE: Ledger Append Flush And Resume
--- DESCRIPTION:
--- One batch of typing statistics reaches the ledger exactly once: written after
--- its journal, completed from the exact prefix a stop left, and never repaired
--- over bytes this batch did not write. Every native answer is refused in turn.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local LedgerWorld = require("tests.support.core.fs.ledger_world")

local returns = World.assert_returns
local pack = table.pack
local refuse, raise = World.refuse, World.raise
local LEDGER, JOURNAL = LedgerWorld.LEDGER, LedgerWorld.JOURNAL

local function yes() return true end

--- Flushes one batch and records the marks and calls it makes.
local function flush(Ledger, batch, options)
	options = options or {}
	local seen = { marks = {}, cleared = 0, origins = {} }
	seen.result = pack(Ledger.flush(LEDGER, batch, function()
		seen.cleared = seen.cleared + 1
		if options.clear then return options.clear() end
		return true
	end, function(content)
		seen.origins[#seen.origins + 1] = content
		if options.origin then return options.origin(content) end
		return true
	end, function(stage) seen.marks[#seen.marks + 1] = stage end))
	return seen
end


helpers.describe("LedgerAppend.flush", function()
	helpers.it("journals, appends, clears and settles one batch, in that order", function()
		LedgerWorld.with(function(world, Ledger)
			local seen = flush(Ledger, "BATCH", { clear = function()
				helpers.assert_eq({ world.ledger(), world.journal() }, { "BASEBATCH", world.receipt({ phase = "pending" }) })
				return true
			end })
			returns(seen.result, true)
			helpers.assert_eq(seen.marks, { "lock", "journal", "prepare", "publish", "write", "clear", "settle", "release" })
			helpers.assert_eq(seen.marks, Ledger.FLUSH_STAGES)
			helpers.assert_eq({ seen.cleared, seen.origins, world.ledger() }, { 1, { "BASE" }, "BASEBATCH" })
			helpers.assert_eq({ world.journal(), world.log, world.commands }, { world.receipt(), {}, {} })
			-- The known ledger is not validated again.
			seen = flush(Ledger, "NEXT")
			helpers.assert_eq({ seen.result[1], seen.origins, world.ledger() }, { true, {}, "BASEBATCHNEXT" })
			helpers.assert_eq(world.journal(), world.receipt({ offset = 9, batch = "NEXT" }))
		end)
	end)

	helpers.it("has nothing to do for an empty batch", function()
		LedgerWorld.with(function(world, Ledger)
			local seen = flush(Ledger, "")
			returns(seen.result, true)
			helpers.assert_eq({ seen.marks, seen.cleared, world.journal() }, { { "lock", "journal", "release" }, 0 })
			returns(pack(Ledger.flush(LEDGER, "BATCH", yes, yes)), true)
		end)
	end)

	helpers.it("requires its callbacks", function()
		LedgerWorld.with(function(_, Ledger)
			for _, case in ipairs({ { 5, yes, yes }, { "B", nil, yes }, { "B", yes, nil }, { "B", yes, yes, 5 } }) do
				local ok, reason = pcall(Ledger.flush, LEDGER, table.unpack(case, 1, 4))
				helpers.assert_eq(ok, false)
				helpers.assert_contains(reason, "invalid ledger append ownership")
			end
		end)
	end)

	helpers.it("settles only a literal acknowledgement of the outbox clear", function()
		for _, clear in ipairs({ function() return false end, function() return "yes" end, function() end }) do
			LedgerWorld.with(function(world, Ledger)
				local seen = flush(Ledger, "BATCH", { clear = clear })
				returns(seen.result, false)
				helpers.assert_eq(seen.marks[#seen.marks - 1], "clear")
				helpers.assert_eq({ world.journal().phase, world.levels() }, { "pending", "error" })
				helpers.assert_eq(world.log[1].scope, "core.fs.adapters.ledger_append")
				-- The retry finds the batch complete, whether the outbox was cleared or not.
				seen = flush(Ledger, "")
				helpers.assert_eq({ seen.result[1], seen.cleared, world.ledger() }, { true, 1, "BASEBATCH" })
				helpers.assert_eq(seen.marks, { "lock", "journal", "write", "clear", "settle", "release" })
				helpers.assert_eq(world.journal().phase, "settled")
			end)
		end
	end)

	helpers.it("resumes its own pending batch and no other", function()
		LedgerWorld.with(function(world, Ledger)
			world.put_journal(world.receipt({ phase = "pending" }))
			local seen = flush(Ledger, "OTHER")
			returns(seen.result, false)
			helpers.assert_eq({ world.ledger(), seen.marks }, { "BASE", { "lock", "journal", "release" } })
			returns(flush(Ledger, "BATCH").result, true)
			helpers.assert_eq(world.ledger(), "BASEBATCH")
		end)
	end)
end)


helpers.describe("LedgerAppend.flush containment", function()
	helpers.it("contains an error raised by a callback", function()
		LedgerWorld.with(function(world, Ledger)
			returns(flush(Ledger, "BATCH", { clear = raise("boom") }).result, false)
			helpers.assert_eq(world.levels(), "error")
			returns(flush(Ledger, "BATCH").result, true)
		end)
	end)

	helpers.it("refuses a nested call instead of locking twice", function()
		LedgerWorld.with(function(world, Ledger)
			local nested
			returns(flush(Ledger, "BATCH", { clear = function()
				nested = { flush(Ledger, "INNER").result[1], Ledger.recover(LEDGER, ""), Ledger.cleanup() }
				return true
			end }).result, true)
			helpers.assert_eq({ nested, world.ledger(), world.log }, { { false, false, false }, "BASEBATCH", {} })
		end)
	end)

	helpers.it("writes nothing when the journal cannot be published", function()
		LedgerWorld.with(function(world, Ledger)
			world.before.rename = refuse(nil, "denied")
			local seen = flush(Ledger, "BATCH")
			returns(seen.result, false)
			helpers.assert_eq({ seen.marks[#seen.marks - 1], world.ledger(), world.journal() }, { "publish", "BASE" })
			world.before = {}
			world.hs.json.encode = function() return nil end
			returns(flush(Ledger, "BATCH").result, false)
			helpers.assert_eq(world.ledger(), "BASE")
		end)
	end)
end)


helpers.describe("LedgerAppend.flush origin", function()
	helpers.it("admits an unjournaled ledger once, by its whole content", function()
		LedgerWorld.with(function(world, Ledger)
			for _, answer in ipairs({ false, "yes" }) do
				local seen = flush(Ledger, "BATCH", { origin = function() return answer end })
				returns(seen.result, false)
				helpers.assert_eq({ seen.origins, world.ledger(), world.journal() }, { { "BASE" }, "BASE" })
				helpers.assert_eq(seen.marks, { "lock", "journal", "prepare", "release" })
			end
		end)
	end)

	for _, case in ipairs({
		-- { ledger, verdicts by content, contents asked, ledger after, offset }
		{ "BASEBATCH", { BASE = true }, { "BASE" }, "BASEBATCH", 4 },
		{ "BATCH", { [""] = true }, { "" }, "BATCH", 0 },
		{ "BASEBATCH", { BASEBATCH = true }, { "BASE", "BASEBATCH" }, "BASEBATCHBATCH", 9 },
		{ "ATCH", { ATCH = true }, { "ATCH" }, "ATCHBATCH", 4 },
		{ "BASEBATCHX", { BASEBATCHX = true }, { "BASEBATCHX" }, "BASEBATCHXBATCH", 10 },
	}) do
		helpers.it("recognises a batch already at the end of " .. case[1] .. " -> " .. case[4], function()
			LedgerWorld.with(function(world, Ledger)
				world.edit(LEDGER, case[1])
				local seen = flush(Ledger, "BATCH", { origin = function(content) return case[2][content] or false end })
				returns(seen.result, true)
				helpers.assert_eq({ seen.origins, world.ledger(), world.journal().offset }, { case[3], case[4], case[5] })
			end)
		end)
	end

	helpers.it("validates again when the settled receipt names another file", function()
		for _, case in ipairs({
			{ { ino = 1 }, true }, { { dev = 1 }, true }, { { resolved = "/w/l/other.sql" }, true }, { { offset = 0 }, true },
			{ {}, false }, { { offset = 4, batch = "BATC" }, false },
		}) do
			LedgerWorld.with(function(world, Ledger)
				world.edit(LEDGER, case[1].offset == 0 and "BASE" or "BASEBATCH")
				world.put_journal(world.receipt(case[1]))
				local seen = flush(Ledger, "NEXT")
				returns(seen.result, true)
				helpers.assert_eq(#seen.origins, case[2] and 1 or 0)
			end)
		end
	end)

	helpers.it("refuses a ledger it cannot identify or read whole", function()
		for _, arrange in ipairs({
			function(world) world.nodes[LEDGER] = nil end,
			function(world) world.nodes[LEDGER].mode = "directory" end,
			function(world) world.nodes[LEDGER].dev = 7.5 end,
			function(world) world.nodes[LEDGER].ino = "8" end,
			function(world) world.nodes[LEDGER].dev = -1 end,
			function(world) world.nodes[LEDGER].ino = 1 / 0 end,
			function(world) world.after.symlinkAttributes = function(path, result) if path == LEDGER then result[1].size = nil end end end,
			function(world) world.before.read = function(path) if path == LEDGER then return world.reply(nil, "denied") end end end,
			-- The bytes read are not the size the append would start from.
			function(world)
				world.before.open = function(path) if path == LEDGER then world.edit(LEDGER, "BASE+") end end
			end,
		}) do
			LedgerWorld.with(function(world, Ledger)
				arrange(world)
				local seen = flush(Ledger, "BATCH")
				returns(seen.result, false)
				helpers.assert_eq({ seen.cleared, world.journal() }, { 0 })
			end)
		end
	end)
end)


--- Recovers a pending receipt over given ledger bytes.
local function recover(bytes, fields, arrange, check)
	LedgerWorld.with(function(world, Ledger)
		world.edit(LEDGER, bytes)
		fields = fields or {}
		fields.phase = "pending"
		world.put_journal(world.receipt(fields))
		if arrange then arrange(world) end
		local result = pack(Ledger.recover(LEDGER, "BATCH"))
		check(world, result, Ledger)
	end)
end

--- Refuses the nth call of one stream operation on the ledger.
local function on_ledger(operation, nth, answer)
	return function(world)
		local calls = 0
		world.before[operation] = function(path, ...)
			if path ~= LEDGER then return end
			calls = calls + 1
			if calls == nth then return answer(path, ...) end
		end
	end
end


helpers.describe("LedgerAppend resume", function()
	for _, case in ipairs({
		{ "BASE", "BASEBATCH" }, { "BASEB", "BASEBATCH" }, { "BASEBATC", "BASEBATCH" }, { "BASEBATCH", "BASEBATCH" },
		{ "BASEX" }, { "BASEBATCX" }, { "BASEBATCHX" }, { "BAS" }, { "" },
	}) do
		helpers.it("ends " .. case[1] .. " with " .. tostring(case[2]), function()
			recover(case[1], nil, nil, function(world, result)
				returns(result, case[2] ~= nil)
				helpers.assert_eq({ world.ledger(), world.levels() }, { case[2] or case[1], case[2] and "" or "error" })
				helpers.assert_eq(world.journal().phase, "pending", "recovery leaves the settlement to the flush")
				local appended = case[2] and #case[2] - #case[1] or 0
				local write = appended > 0 and "open ab " .. LEDGER .. "\nwrite " .. appended .. " " .. LEDGER .. "\n" or ""
				helpers.assert_eq(world.take_trace(), "open a+ LOCK\nlock LOCK\n" .. write .. "unlock LOCK")
			end)
		end)
	end

	helpers.it("needs the same file behind the path and its resolved spelling", function()
		for _, fields in ipairs({ { dev = 8 }, { ino = 1 }, { resolved = "/w/l/other.sql" } }) do
			recover("BASE", fields, nil, function(world, result)
				returns(result, false)
				helpers.assert_eq(world.ledger(), "BASE")
			end)
		end
		for _, odd in ipairs({ refuse(nil, "denied"), refuse({ dev = 8, ino = 1 }) }) do
			recover("BASE", nil, function(world) world.before.attributes = function(path)
				if path == LEDGER then return odd() end
			end end, function(world, result)
				returns(result, false)
				helpers.assert_eq(world.ledger(), "BASE")
			end)
		end
		for _, field in ipairs({ "dev", "ino" }) do
			recover("BASE", nil, function(world) world.after.attributes = function(path, result)
				if path == LEDGER then result[1][field] = 1 end
			end end, function(_, result) returns(result, false) end)
		end
	end)

	-- { case, how, ledger after }: the append itself is only attempted once the tail was proven.
	for _, case in ipairs({
		{ "a refused read stream", on_ledger("open", 1, refuse(nil, "denied")), "BASEB" },
		{ "a seek elsewhere", on_ledger("seek", 1, refuse(0)), "BASEB" },
		{ "a refused seek", on_ledger("seek", 1, refuse(nil, "denied")), "BASEB" },
		{ "a refused read", on_ledger("read", 1, refuse(nil, "denied")), "BASEB" },
		{ "an end of file before the known size", on_ledger("read", 1, refuse(nil)), "BASEB" },
		{ "a short read", on_ledger("read", 1, refuse("")), "BASEB" },
		{ "a raised read", on_ledger("read", 1, raise("boom")), "BASEB" },
		{ "a refused close", on_ledger("close", 1, refuse(nil, "denied")), "BASEB" },
		{ "a close answering another value", on_ledger("close", 1, refuse("closed")), "BASEB" },
		{ "a raised close", on_ledger("close", 1, raise("boom")), "BASEB" },
		{ "a refused append stream", on_ledger("open", 2, refuse(nil, "denied")), "BASEB" },
		{ "a refused write", on_ledger("write", 1, refuse(nil, "full")), "BASEB" },
		{ "a write answering another value", on_ledger("write", 1, refuse(true)), "BASEB" },
		{ "a raised write", on_ledger("write", 1, raise("boom")), "BASEB" },
		{ "a refused append close", on_ledger("close", 2, refuse(nil, "full")), "BASEBATCH" },
		{ "an append close answering another value", on_ledger("close", 2, refuse("closed")), "BASEBATCH" },
		{ "a raised append close", on_ledger("close", 2, raise("boom")), "BASEBATCH" },
	}) do
		helpers.it("fails on " .. case[1] .. ", and completes on the next try", function()
			recover("BASEB", nil, case[2], function(world, result, Ledger)
				returns(result, false)
				helpers.assert_eq({ world.ledger(), world.levels() }, { case[3], "error" })
				world.before = {}
				returns(pack(Ledger.recover(LEDGER, "BATCH")), true)
				helpers.assert_eq(world.ledger(), "BASEBATCH")
			end)
		end)
	end
end)


helpers.describe("LedgerAppend resume races", function()
	helpers.it("reads an empty tail only at the exact size, whatever the stream says", function()
		-- The host answers nil at the end of the file; with an error it is no end.
		recover("BASE", nil, on_ledger("read", 1, refuse(nil, "denied")), function(world, result)
			returns(result, false)
			helpers.assert_eq(world.ledger(), "BASE")
		end)
	end)

	helpers.it("notices bytes added while it read or appended", function()
		recover("BASE", nil, function(world)
			world.after.close = function(path) if path == LEDGER then world.edit(LEDGER, "BASEB"); world.after = {} end end
		end, function(world, result)
			returns(result, false)
			helpers.assert_eq(world.ledger(), "BASEB")
		end)
		recover("BASE", nil, function(world)
			world.before.write = function(path) if path == LEDGER then world.edit(LEDGER, "BASEfor") end end
		end, function(world, result)
			returns(result, false)
			helpers.assert_eq(world.ledger(), "BASEforBATCH")
		end)
	end)
end)


helpers.describe("LedgerAppend retained cleanup", function()
	helpers.it("retries an owed publication cleanup before anything else", function()
		LedgerWorld.with(function(world, Ledger, fs)
			local publish, cleanups, answer = fs.write_private_if_unchanged, 0, false
			fs.write_private_if_unchanged = function() return false, "refused", function()
				cleanups = cleanups + 1
				if answer == "raise" then error("boom", 0) end
				return answer
			end end
			returns(flush(Ledger, "BATCH").result, false)
			helpers.assert_eq(cleanups, 1, "the refused operation tries its cleanup at once")
			fs.write_private_if_unchanged = publish
			for index, refusal in ipairs({ false, "yes", "raise" }) do
				answer = refusal
				returns(pack(Ledger.cleanup()), false)
				helpers.assert_eq(cleanups, index + 1)
			end
			world.take_trace()
			returns(flush(Ledger, "BATCH").result, false)
			helpers.assert_eq(world.take_trace(), "", "an owed cleanup admits no lock")
			answer = true
			returns(pack(Ledger.cleanup()), true)
			local settled = cleanups
			returns(pack(Ledger.cleanup()), true)
			returns(flush(Ledger, "BATCH").result, true)
			helpers.assert_eq({ cleanups, world.ledger() }, { settled, "BASEBATCH" })
		end)
	end)

	helpers.it("keeps and releases the exact lock group", function()
		LedgerWorld.with(function(world, Ledger, fs)
			local release, given, answer = fs.release_write_locks, {}, false
			fs.release_write_locks = function(group)
				given[#given + 1] = group
				if answer == "raise" then error("boom", 0) end
				if answer == true then return release(group) end
				return answer
			end
			returns(flush(Ledger, "").result, false)
			helpers.assert_eq(world.levels(), "error")
			for _, refusal in ipairs({ false, "yes", "raise" }) do
				answer = refusal
				returns(pack(Ledger.cleanup()), false)
			end
			answer = true
			returns(pack(Ledger.cleanup()), true)
			helpers.assert_eq({ #given, rawequal(given[1], given[5]) }, { 5, true })
			returns(pack(Ledger.cleanup()), true)
			helpers.assert_eq(#given, 5)
		end)
	end)

	helpers.it("keeps the group of a partial acquisition, and works without one", function()
		LedgerWorld.with(function(_, Ledger, fs)
			local acquire, partial, released = fs.acquire_write_locks, {}, nil
			fs.acquire_write_locks = function(paths)
				helpers.assert_eq(paths, { LEDGER })
				return partial, false, "busy"
			end
			fs.release_write_locks = function(group) released = group; return true end
			returns(flush(Ledger, "BATCH").result, false)
			helpers.assert_eq(rawequal(released, partial), true)
			released = nil
			fs.acquire_write_locks = function() return nil, false, "busy" end
			returns(flush(Ledger, "BATCH").result, false)
			helpers.assert_eq(released, nil)
			fs.acquire_write_locks = function() return { resolved_paths = {} }, true end
			returns(flush(Ledger, "BATCH").result, false)
			fs.acquire_write_locks = acquire
		end)
	end)
end)


helpers.describe("LedgerAppend cleanup capability", function()
	helpers.it("rejects a cleanup that is no capability", function()
		LedgerWorld.with(function(world, Ledger, fs)
			fs.write_private_if_unchanged = function() return true, nil, {} end
			returns(flush(Ledger, "BATCH").result, false)
			helpers.assert_eq({ world.ledger(), world.levels() }, { "BASE", "error" })
			returns(pack(Ledger.cleanup()), true)
		end)
	end)
end)

helpers.describe("LedgerAppend journal location", function()
	helpers.it("keeps its journal beside the ledger", function()
		LedgerWorld.with(function(world, Ledger)
			returns(flush(Ledger, "BATCH").result, true)
			helpers.assert_eq(world.names("/w/l"), "data.sql,data.sql.append-journal.json")
			helpers.assert_eq(JOURNAL, "/w/l/data.sql.append-journal.json")
		end)
	end)
end)

return true
