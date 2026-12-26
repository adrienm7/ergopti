--- tests/unit/metrics/engine/journal/test_journal_start_and_retire.lua

--- ==============================================================================
--- MODULE: Journal Start And Retirement
--- DESCRIPTION:
--- What the journal does and reports before it is started, when its file cannot
--- be opened or inspected at start, and around the day's rollover.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.rotation_fixture")

local function lifecycle(world)
	local seen = {}
	for _, record in ipairs(world.records) do
		if record.level == "start" or record.level == "success" then seen[#seen + 1] = record.level end
		helpers.assert_eq(record.tag, "keystats.rotation")
	end
	return seen
end

--- An owner that runs the cache reset and commits.
local function committing_owner(seen)
	return { rollover = function(_, _, _, previous, next_date, reset)
		seen[#seen + 1] = previous
		return reset(next_date, {})
	end }
end

local function retire(rotation)
	return rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_EOF, function() return true end)
end

helpers.describe("journal before its start", function()
	for _, name in ipairs({ "append_batch", "rollover" }) do
		helpers.it("refuses " .. name .. " and says who was called", function()
			fixture({ no_init = true }, function(rotation, world)
				helpers.assert_eq(rotation.is_initialized(), false)
				helpers.assert_eq(rotation[name]({ fixture.row("a") }), false)
				helpers.assert_true(fixture.said(world, "'" .. name .. "' called before"), world.logs[1])
			end)
		end)
	end

	for _, missing in ipairs({ "paths", "state" }) do
		helpers.it("does not start without its " .. missing, function()
			fixture({ no_init = true }, function(rotation, world)
				local deps = { paths = { today_log_path = world.path }, state = {}, recovery_turn_bytes = 4096 }
				deps[missing] = "none"
				rotation.init(deps)
				helpers.assert_eq(rotation.is_initialized(), false)
				helpers.assert_true(fixture.said(world, "invalid deps"), world.logs[1])
			end)
		end)
	end
end)

helpers.describe("journal start", function()
	helpers.it("pairs its start with its success under one tag", function()
		fixture({ offset = 12 }, function(_, world)
			helpers.assert_eq(lifecycle(world), { "start", "success" })
			helpers.assert_true(world.records[#world.records].line:find("12", 1, true) ~= nil)
		end)
	end)

	local function assert_reports(faults, said, options)
		options = options or {}
		options.faults = { ["a+"] = faults }
		options.bytes = options.bytes or fixture.line("k")
		fixture(options, function(rotation, world)
			for _, text in ipairs(said) do
				helpers.assert_true(fixture.said(world, text), table.concat(world.logs, " | "))
			end
			helpers.assert_eq(rotation.append_log(fixture.row("a")), false)
			helpers.assert_eq(fixture.read_file(world.path), options.bytes)
		end)
	end

	helpers.it("says why the journal cannot be made unbuffered", function()
		assert_reports({ setvbuf = function() return nil, "no buffer" end }, { "(no buffer)" })
	end)

	local function seek_answering(refused, answer)
		return function(handle, whence, offset)
			if whence == refused then return answer end
			return handle:seek(whence, offset)
		end
	end

	helpers.it("refuses a negative size as a size it cannot ask", function()
		assert_reports({ seek = seek_answering("end", -1) }, { "size query" })
	end)

	helpers.it("names a last byte it cannot read", function()
		assert_reports({ read = function() return nil, "I/O error" end }, { "tail read" })
	end)

	helpers.it("refuses a last byte that is longer than one byte", function()
		assert_reports({ read = function() return "ab" end }, { "tail read" })
	end)

	helpers.it("names an append position it cannot return to", function()
		local ends = 0
		assert_reports({ seek = function(handle, whence, offset)
			if whence == "end" then
				ends = ends + 1
				if ends % 2 == 0 then return nil end
			end
			return handle:seek(whence, offset)
		end }, { "append seek" })
	end)
end)

helpers.describe("journal start: a file that cannot be opened", function()
	helpers.it("says why, and where", function()
		fixture({ no_init = true }, function(rotation, world)
			local missing = world.path .. "/absent/today.log"
			rotation.init({ paths = { today_log_path = missing }, state = {}, recovery_turn_bytes = 4096 })
			helpers.assert_true(fixture.said(world, "for append ("), world.logs[1])
			helpers.assert_true(fixture.said(world, "Not a directory"), world.logs[1])
			helpers.assert_true(fixture.said(world, "Cannot open today.log at " .. missing), world.logs[2])
		end)
	end)
end)

helpers.describe("journal rollover", function()
	helpers.it("says it refused a journal not read to its end", function()
		fixture({}, function(rotation, world)
			helpers.assert_eq(rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_BATCH,
				function() return true end), false)
			helpers.assert_true(fixture.said(world, "without a committed EOF"), world.logs[1])
		end)
	end)

	helpers.it("retires a journal never dated under no date", function()
		local seen = {}
		fixture({ ledger = committing_owner(seen) }, function(rotation)
			helpers.assert_eq(retire(rotation), true)
			helpers.assert_eq(seen, { "" })
		end)
	end)

	helpers.it("goes on when a close reports failure for a stream already closed", function()
		fixture({ ledger = committing_owner({}) }, function(rotation, world)
			world.handles[1]:close()
			helpers.assert_eq(retire(rotation), true)
		end)
	end)

	helpers.it("takes rows again after the day that lost its journal is retired", function()
		fixture({ bytes = fixture.line("k"), ledger = committing_owner({}) }, function(rotation, world)
			local _, offset = rotation.read_new_entries()
			rotation.set_offset(offset, "2026-03-04")
			os.remove(world.path)
			rotation.read_new_entries()
			helpers.assert_eq(rotation.append_log(fixture.row("a")), false)
			helpers.assert_eq(retire(rotation), true)
			helpers.assert_eq(rotation.append_log(fixture.row("a")), true)
		end)
	end)
end)
