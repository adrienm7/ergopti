--- tests/unit/core/fs/adapters/ledger/test_append_rollover.lua

--- ==============================================================================
--- MODULE: Ledger Append Rollover And Replacement
--- DESCRIPTION:
--- rollover() retires the consumed day journal and writes the day marker once;
--- replace() swaps the whole ledger for a verified stage. Both delete or rename
--- a user's statistics, so each precondition is broken in turn and the files
--- that must survive are read back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")
local LedgerWorld = require("tests.support.core.fs.ledger_world")

local returns = World.assert_returns
local pack = table.pack
local refuse = World.refuse
local LEDGER, TODAY, STAGE = LedgerWorld.LEDGER, LedgerWorld.TODAY, LedgerWorld.STAGE
local MARKER = "\n-- === day rollover 2024-02-29 -> 2024-03-01 ===\n"

local function yes() return true end

local function today_of(world)
	return { path = TODAY, resolved = TODAY, present = true, dev = 7, ino = world.nodes[TODAY].ino, size = 3 }
end

--- The pending receipt rollover() writes over "BASE" and a journal of 3 bytes.
local function pending_rollover(world, fields)
	local value = world.receipt({ version = 2, kind = "rollover", phase = "pending", batch = MARKER,
		previous_date = "2024-02-29", date = "2024-03-01", consumed_offset = 3, today = today_of(world) })
	for name, field in pairs(fields or {}) do value[name] = field end
	return value
end

local function roll(Ledger, options)
	options = options or {}
	return pack(Ledger.rollover(LEDGER, options.today or TODAY, options.offset or 3, options.previous or "2024-02-29",
		options.date or "2024-03-01", options.reset or yes, options.origin or yes))
end

local function with_today(scenario, options)
	LedgerWorld.with(function(world, Ledger, fs)
		world.file(TODAY, "day")
		scenario(world, Ledger, fs)
	end, options)
end


helpers.describe("LedgerAppend.rollover", function()
	helpers.it("records its intent, retires the day journal, marks the ledger and settles", function()
		with_today(function(world, Ledger)
			local expected = pending_rollover(world)
			local settled = world.receipt({ batch = MARKER })
			local origins, resets = {}, {}
			returns(roll(Ledger, {
				origin = function(content)
					origins[#origins + 1] = content
					return true
				end,
				reset = function(...)
					resets[#resets + 1] = pack(...)
					helpers.assert_eq({ world.journal(), world.bytes(TODAY), world.ledger() }, { expected, nil, "BASE" .. MARKER })
					return true
				end,
			}), true)
			helpers.assert_eq({ origins, resets }, { { "BASE" }, { pack("2024-03-01", settled) } })
			helpers.assert_eq({ world.journal(), world.log }, { settled, {} })
			-- The settled journal is the completion a later start verifies.
			returns(pack(Ledger.recover(LEDGER, "", TODAY, yes, settled)), true)
		end)
	end)

	helpers.it("accepts an absent day journal at offset zero only", function()
		LedgerWorld.with(function(world, Ledger)
			returns(roll(Ledger, { offset = 3 }), false)
			helpers.assert_eq({ world.ledger(), world.journal() }, { "BASE" })
			local intent
			returns(roll(Ledger, { offset = 0, previous = "", reset = function() intent = world.journal(); return true end }), true)
			helpers.assert_eq(intent.today, { path = TODAY, resolved = TODAY, present = false })
			helpers.assert_eq(world.ledger(), "BASE\n-- === day rollover  -> 2024-03-01 ===\n")
		end)
	end)

	helpers.it("requires exact arguments", function()
		with_today(function(world, Ledger)
			for _, case in ipairs({
				{ "w/l/today.log", 3, "", "2024-03-01", yes, yes }, { TODAY, -1, "", "2024-03-01", yes, yes },
				{ TODAY, 3, "2024-13-01", "2024-03-01", yes, yes }, { TODAY, 3, "", "", yes, yes },
				{ TODAY, 3, "", "2024-03-01", nil, yes }, { TODAY, 3, "", "2024-03-01", yes, nil },
			}) do
				local ok, reason = pcall(Ledger.rollover, LEDGER, table.unpack(case, 1, 6))
				helpers.assert_eq(ok, false)
				helpers.assert_contains(reason, "invalid rollover ownership")
			end
			helpers.assert_eq({ world.take_trace(), world.bytes(TODAY) }, { "", "day" })
		end)
	end)
end)


helpers.describe("LedgerAppend.rollover admission", function()
	-- Nothing may be retired once the snapshot of the day journal is refused.
	for _, case in ipairs({
		{ "a longer journal", function(world) world.edit(TODAY, "days") end },
		{ "a shorter journal", function(world) world.edit(TODAY, "da") end },
		{ "a folder", function(world) world.nodes[TODAY].mode = "directory" end },
		{ "a journal without an exact inode", function(world) world.nodes[TODAY].ino = 1.5 end },
		{ "a journal without an exact device", function(world) world.nodes[TODAY].dev = "7" end },
		{ "a journal it cannot inspect", function(world)
			world.before.symlinkAttributes = function(path) return path == TODAY and world.reply(5) or nil end
		end },
		{ "a linked journal", function(world) world.file("/w/l/real.log", "day"); world.link(TODAY, "/w/l/real.log") end },
		{ "a pending append", function(world) world.put_journal(world.receipt({ phase = "pending" })) end },
		{ "an unreadable intent", function(world) world.file(LedgerWorld.JOURNAL, "torn") end },
		{ "a refused publication", function(world) world.before.rename = refuse(nil, "denied") end },
	}) do
		helpers.it("starts nothing over " .. case[1], function()
			with_today(function(world, Ledger)
				case[2](world)
				local before = world.bytes(LedgerWorld.JOURNAL)
				returns(roll(Ledger), false)
				helpers.assert_eq({ world.ledger(), world.nodes[TODAY] ~= nil }, { "BASE", true })
				helpers.assert_eq({ world.bytes(LedgerWorld.JOURNAL), world.levels():match("[^,]+$") }, { before, "error" })
			end)
		end)
	end

	helpers.it("starts nothing when the ledger is not admitted", function()
		with_today(function(world, Ledger)
			returns(roll(Ledger, { origin = function() return false end }), false)
			helpers.assert_eq({ world.ledger(), world.bytes(TODAY), world.journal() }, { "BASE", "day" })
		end)
	end)

	helpers.it("needs the route and the resolved entry to be one file", function()
		for _, field in ipairs({ "dev", "ino", "size", "mode" }) do
			with_today(function(world, Ledger, fs)
				local classify, calls = fs.classify_no_follow, 0
				fs.classify_no_follow = function(path)
					local attributes, status, detail = classify(path)
					if path == TODAY then
						calls = calls + 1
						if calls == 1 then attributes[field] = field == "mode" and "link" or 99 end
					end
					return attributes, status, detail
				end
				returns(roll(Ledger), false)
				helpers.assert_eq({ world.journal(), world.bytes(TODAY) }, { nil, "day" })
			end)
		end
	end)

	helpers.it("resumes the same intent, and refuses another one", function()
		for _, options in ipairs({
			{ previous = "2024-02-28" }, { date = "2024-03-02" }, { offset = 4 }, { today = "/w/l/other.log" }, {},
		}) do
			with_today(function(world, Ledger)
				world.put_journal(pending_rollover(world))
				local same = next(options) == nil
				options.origin = function() error("an intent is admitted already", 0) end
				returns(roll(Ledger, options), same)
				helpers.assert_eq({ world.ledger(), world.bytes(TODAY) }, { same and "BASE" .. MARKER or "BASE", not same and "day" or nil })
			end)
		end
	end)
end)


helpers.describe("LedgerAppend.rollover after an append", function()
	helpers.it("rolls over after a settled append without validating the ledger again", function()
		with_today(function(world, Ledger)
			world.edit(LEDGER, "BASEBATCH")
			world.put_journal(world.receipt())
			returns(roll(Ledger, { origin = function() error("known ledger", 0) end }), true)
			helpers.assert_eq({ world.ledger(), world.journal().offset }, { "BASEBATCH" .. MARKER, 9 })
		end)
	end)
end)


local function recover(change, expected, check, options)
	with_today(function(world, Ledger, fs)
		options = options or {}
		world.put_journal(pending_rollover(world, options.fields))
		local node = world.nodes[TODAY]
		if change then change(world, fs) end
		local resets = 0
		local reset = options.reset or function() resets = resets + 1; return true end
		if options.reset == false then reset = nil end
		returns(pack(Ledger.recover(LEDGER, options.batch or "", options.today or TODAY, reset, options.completion)), expected)
		check(world, node, resets)
	end)
end

local function untouched(world, node, resets)
	helpers.assert_eq({ world.ledger(), rawequal(world.nodes[TODAY], node), resets }, { "BASE", true, 0 })
	helpers.assert_eq(world.journal().phase, "pending")
end


helpers.describe("LedgerAppend rollover recovery", function()
	helpers.it("completes each step a stop left", function()
		local function done(world, _, resets)
			helpers.assert_eq({ world.ledger(), world.bytes(TODAY), resets, world.journal().phase },
				{ "BASE" .. MARKER, nil, 1, "settled" })
		end
		recover(nil, true, done)
		recover(function(world) world.nodes[TODAY] = nil end, true, done)
		recover(function(world) world.nodes[TODAY] = nil; world.edit(LEDGER, "BASE" .. MARKER:sub(1, 9)) end, true, done)
		recover(function(world) world.nodes[TODAY] = nil; world.edit(LEDGER, "BASE" .. MARKER) end, true, done)
	end)

	helpers.it("needs the caller's journal, reset and empty outbox", function()
		recover(nil, false, untouched, { batch = MARKER })
		recover(nil, false, untouched, { today = "/w/l/other.log" })
		recover(nil, false, untouched, { reset = false })
		with_today(function(world, Ledger)
			world.put_journal(pending_rollover(world))
			returns(pack(Ledger.recover(LEDGER, "", nil, yes)), false)
			returns(pack(Ledger.recover(LEDGER, "", TODAY, yes, world.receipt({ batch = "OTHER" }))), false)
			helpers.assert_eq({ world.ledger(), world.bytes(TODAY) }, { "BASE", "day" })
			returns(pack(Ledger.flush(LEDGER, MARKER, yes, yes)), false)
			helpers.assert_eq({ world.ledger(), world.journal().version }, { "BASE", 2 })
			-- The acknowledged reset of this very rollover completes it.
			returns(pack(Ledger.recover(LEDGER, "", TODAY, yes, world.receipt({ batch = MARKER }))), true)
			helpers.assert_eq({ world.ledger(), world.bytes(TODAY) }, { "BASE" .. MARKER })
		end)
	end)

	helpers.it("retires only the exact consumed journal", function()
		for _, change in ipairs({
			function(world) world.edit(TODAY, "days") end,
			function(world) world.nodes[TODAY].ino = 1 end,
			function(world) world.nodes[TODAY].dev = 1 end,
			function(world) world.nodes[TODAY].mode = "directory" end,
			function(world) world.edit(LEDGER, "FOREIGN") end,
		}) do
			with_today(function(world, Ledger)
				world.put_journal(pending_rollover(world))
				change(world)
				local ledger, day = world.ledger(), world.bytes(TODAY)
				returns(pack(Ledger.recover(LEDGER, "", TODAY, yes)), false)
				helpers.assert_eq({ world.ledger(), world.bytes(TODAY), world.journal().phase }, { ledger, day, "pending" })
			end)
		end
		recover(nil, false, untouched, { fields = { today = { path = TODAY, resolved = "/w/l/real.log", present = true,
			dev = 7, ino = 1, size = 3 } } })
	end)

	helpers.it("keeps a journal that appeared where none was consumed", function()
		recover(nil, false, untouched, { fields = { consumed_offset = 0, today = { path = TODAY, resolved = TODAY, present = false } } })
	end)
end)


helpers.describe("LedgerAppend rollover recovery proofs", function()
	helpers.it("compares both views of the journal with the intent", function()
		for view = 1, 2 do
			for _, case in ipairs({ { "dev", 99 }, { "ino", 99 }, { "size", 99 }, { "mode", "link" } }) do
				recover(function(_, fs)
					local classify, calls = fs.classify_no_follow, 0
					fs.classify_no_follow = function(path)
						local attributes, status, detail = classify(path)
						if path == TODAY then
							calls = calls + 1
							if calls == view then attributes[case[1]] = case[2] end
						end
						return attributes, status, detail
					end
				end, false, untouched)
			end
			-- One view absent and the other present is no retirement.
			for _, answer in ipairs({ { nil, "absent" }, { nil, "error" }, { 5, "ok" } }) do
				recover(function(_, fs)
					local classify, calls = fs.classify_no_follow, 0
					fs.classify_no_follow = function(path)
						if path == TODAY then
							calls = calls + 1
							if calls == view then return answer[1], answer[2] end
						end
						return classify(path)
					end
				end, false, untouched)
			end
		end
	end)

	helpers.it("proves the removal before it marks the ledger", function()
		recover(function(world) world.before.remove = refuse(nil, "denied") end, false, untouched)
		for view = 3, 4 do
			recover(function(_, fs)
				local classify, calls = fs.classify_no_follow, 0
				fs.classify_no_follow = function(path)
					if path == TODAY then
						calls = calls + 1
						if calls == view then return {}, "ok" end
					end
					return classify(path)
				end
			end, false, function(world, _, resets)
				helpers.assert_eq({ world.ledger(), resets, world.journal().phase }, { "BASE", 0, "pending" })
			end)
		end
	end)

	helpers.it("settles only a literal acknowledgement of the cache reset", function()
		for _, reset in ipairs({ function() return false end, function() return "yes" end, function() end }) do
			recover(nil, false, function(world)
				helpers.assert_eq({ world.ledger(), world.journal().phase }, { "BASE" .. MARKER, "pending" })
			end, { reset = reset })
		end
	end)

	helpers.it("resets nothing before the marker is complete", function()
		recover(function(world)
			world.before.write = function(path) if path == LEDGER then return world.reply(nil, "full") end end
		end, false, function(world, _, resets)
			helpers.assert_eq({ world.ledger(), resets, world.journal().phase }, { "BASE", 0, "pending" })
		end)
	end)
end)


helpers.describe("LedgerAppend rollover recovery locks", function()
	helpers.it("needs both locks resolved", function()
		recover(function(_, fs)
			local acquire = fs.acquire_write_locks
			fs.acquire_write_locks = function(paths)
				helpers.assert_eq(paths, { LEDGER, TODAY })
				local group, committed, detail = acquire(paths)
				group.resolved_paths[TODAY] = nil
				return group, committed, detail
			end
		end, false, untouched)
		with_today(function(world, Ledger, fs)
			local acquire = fs.acquire_write_locks
			fs.acquire_write_locks = function(paths)
				local group, committed, detail = acquire(paths)
				group.resolved_paths[TODAY] = nil
				return group, committed, detail
			end
			returns(roll(Ledger), false)
			helpers.assert_eq({ world.journal(), world.bytes(TODAY) }, { nil, "day" })
		end)
	end)
end)


local function replace(arrange, check, sizes)
	LedgerWorld.with(function(world, Ledger)
		world.file(STAGE, "REWRITTEN")
		if arrange then arrange(world) end
		sizes = sizes or {}
		check(world, pack(Ledger.replace(LEDGER, STAGE, sizes[1] or 4, sizes[2] or 9)), Ledger)
	end)
end


helpers.describe("LedgerAppend.replace", function()
	helpers.it("publishes the stage and settles its last bytes", function()
		replace(nil, function(world, result, Ledger)
			returns(result, "done", nil)
			helpers.assert_eq({ world.ledger(), world.names("/w/l") }, { "REWRITTEN", "data.sql,data.sql.append-journal.json" })
			helpers.assert_eq(world.journal(), world.receipt({ offset = 5, batch = "TTEN" }))
			helpers.assert_eq(world.log, {})
			-- The next append trusts the journal instead of the whole ledger.
			returns(pack(Ledger.flush(LEDGER, "+", yes, function() error("known ledger", 0) end)), true)
			helpers.assert_eq(world.ledger(), "REWRITTEN+")
		end)
	end)

	helpers.it("keeps a stage shorter than the kept tail whole", function()
		replace(function(world) world.file(STAGE, "ABC") end, function(world, result)
			returns(result, "done", nil)
			helpers.assert_eq(world.journal(), world.receipt({ offset = 0, batch = "ABC" }))
		end, { 4, 3 })
	end)

	helpers.it("replaces after a settled append", function()
		replace(function(world) world.put_journal(world.receipt()) end, function(_, result) returns(result, "done", nil) end)
	end)

	helpers.it("waits while an append is pending or the ledger grew", function()
		for _, arrange in ipairs({
			function(world) world.put_journal(world.receipt({ phase = "pending" })) end,
			function(world) world.edit(LEDGER, "BASE+") end,
		}) do
			replace(arrange, function(world, result)
				returns(result, "wait", nil)
				helpers.assert_eq({ world.bytes(STAGE), world.log }, { "REWRITTEN", {} })
			end)
		end
	end)

	for _, case in ipairs({
		{ "a held ledger", function(world) world.before.lock = refuse(nil, "busy") end, "ledger-owned" },
		{ "an unreadable journal", function(world) world.file(LedgerWorld.JOURNAL, "torn") end, "journal-unreadable" },
		{ "a missing stage", function(world) world.nodes[STAGE] = nil end, "stage-not-verified" },
		{ "a longer stage", function(world) world.edit(STAGE, "REWRITTEN+") end, "stage-not-verified" },
		{ "a missing ledger", function(world) world.nodes[LEDGER] = nil end, "stage-not-verified" },
		{ "a refused stage stream", function(world)
			world.before.open = function(path) if path == STAGE then return world.reply(nil, "denied") end end
		end, "stage-unreadable" },
		{ "a refused stage seek", function(world) world.before.seek = refuse(nil, "denied") end, "stage-unreadable" },
		{ "a refused stage read", function(world)
			world.before.read = function(path) if path == STAGE then return world.reply(nil, "denied") end end
		end, "stage-unreadable" },
		{ "a short stage read", function(world)
			world.before.read = function(path) if path == STAGE then return world.reply("TEN") end end
		end, "stage-unreadable" },
		{ "a refused rename", function(world) world.before.rename = refuse(nil, "denied") end, "denied" },
	}) do
		helpers.it("keeps the ledger after " .. case[1], function()
			replace(case[2], function(world, result)
				returns(result, nil, case[3])
				helpers.assert_eq({ world.ledger() == "REWRITTEN", world.levels():match("[^,]+$") }, { false, "error" })
			end)
		end)
	end

	helpers.it("refuses an empty stage", function()
		replace(function(world) world.file(STAGE, "") end, function(world, result)
			returns(result, nil, "stage-unreadable")
			helpers.assert_eq(world.ledger(), "BASE")
		end, { 4, 0 })
	end)
end)


helpers.describe("LedgerAppend.replace endings", function()
	helpers.it("says done once renamed, even when the journal then fails", function()
		for _, arrange in ipairs({
			function(world) world.after.rename = function() world.nodes[LEDGER] = nil end end,
			function(world) world.hs.json.encode = function() return nil end end,
		}) do
			replace(arrange, function(world, result)
				returns(result, "done", nil)
				helpers.assert_eq({ world.levels(), world.bytes(STAGE) }, { "error" })
			end)
		end
	end)

	helpers.it("requires exact arguments", function()
		LedgerWorld.with(function(world, Ledger)
			for _, case in ipairs({ { "w/l/stage", 4, 9 }, { LEDGER, 4, 9 }, { STAGE, -1, 9 }, { STAGE, 4, 1.5 } }) do
				local ok, reason = pcall(Ledger.replace, LEDGER, table.unpack(case))
				helpers.assert_eq(ok, false)
				helpers.assert_contains(reason, "invalid ledger replacement")
			end
			helpers.assert_eq(world.take_trace(), "")
		end)
	end)
end)

return true
