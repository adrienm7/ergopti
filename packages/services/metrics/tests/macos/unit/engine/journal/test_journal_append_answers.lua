--- tests/unit/metrics/engine/journal/test_journal_append_answers.lua

--- ==============================================================================
--- MODULE: Journal Append Answers
--- DESCRIPTION:
--- What an append answers, writes and reports when the batch is not one the
--- journal takes, when a row cannot be made into a line, and while rows the
--- journal owes to its set-aside file are still waiting for the disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.rotation_fixture")

local function refuses(rotation, world, batch, said)
	helpers.assert_eq(rotation.append_batch(batch), false)
	helpers.assert_eq(fixture.read_file(world.path), "")
	helpers.assert_true(fixture.said(world, said), table.concat(world.logs, " | "))
end

--- A journal that holds a give-back the disk refused.
--- @param options table Fixture options; `disk` receives the writes.
--- @param body function Receives rotation, world, disk, the given-back rows and a
---        counter of the settlements.
local function with_give_back(options, body)
	local disk = fixture.full_disk()
	options.faults = { ["a+"] = { write = disk.write } }
	fixture(options, function(rotation, world)
		local given, settled = { fixture.row("s") }, { count = 0 }
		helpers.assert_eq(rotation.append_batch(given, function() settled.count = settled.count + 1 end), false)
		body(rotation, world, disk, given, settled)
	end)
end

helpers.describe("journal appends: what is reported", function()
	helpers.it("reports an empty batch", function()
		fixture({}, function(rotation, world) refuses(rotation, world, {}, "empty batch") end)
	end)

	helpers.it("reports an invalid row", function()
		fixture({}, function(rotation, world) refuses(rotation, world, { { key = "a" } }, "invalid entry") end)
	end)

	helpers.it("reports another batch while one is waiting", function()
		fixture({ faults = { ["a+"] = { write = fixture.torn_write(0) } } }, function(rotation, world)
			helpers.assert_eq(rotation.append_log(fixture.row("a")), false)
			refuses(rotation, world, { fixture.row("b") }, "another batch")
		end)
	end)

	helpers.it("names the type of a row that cannot be encoded", function()
		fixture({}, function(rotation, world)
			local broken = fixture.row("a")
			broken.key = broken
			refuses(rotation, world, { broken }, "JSON encode failed for journal entry type 'shortcut'")
		end)
	end)

	helpers.it("answers false, and reports it, when making the row fails", function()
		fixture({}, function(rotation, world)
			local clock = hs.timer.absoluteTime
			hs.timer.absoluteTime = function() error("no clock") end
			refuses(rotation, world, { fixture.row("a") }, "Journal append attempt failed")
			hs.timer.absoluteTime = clock
			helpers.assert_eq(rotation.append_log(fixture.row("a")), true)
		end)
	end)

	helpers.it("writes nothing for typed text the vault cannot seal", function()
		fixture({}, function(rotation, world)
			local cipher = package.loaded["metrics.engine.privacy.text_cipher"]
			cipher.is_sealing = function() return true end
			cipher.encrypt = function() return nil end
			local typed = { type = "typing", timestamp = fixture.STAMP, text = "a" }
			helpers.assert_eq(rotation.append_log(typed), false)
			helpers.assert_eq(fixture.read_file(world.path), "")
			helpers.assert_nil(rotation.pending_entries())
		end)
	end)

	helpers.it("keeps a row on one line even from an encoder that lays it out", function()
		fixture({}, function(rotation, world)
			local json = package.loaded["hs.json"]
			local encode = json.encode
			json.encode = function() return '{"key":\n"a"}' end
			local accepted = rotation.append_log(fixture.row("a"))
			json.encode = encode
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(fixture.read_file(world.path), '{"key":"a"}\n')
		end)
	end)
end)

helpers.describe("journal give-back: a disk that refuses it", function()
	helpers.it("takes no newer row until the rows owed are written", function()
		with_give_back({}, function(rotation, world, disk, _, settled)
			helpers.assert_eq(rotation.append_log(fixture.row("n")), false)
			helpers.assert_eq(fixture.read_file(world.path), "")
			helpers.assert_nil(rotation.pending_entries())
			disk.full = false
			helpers.assert_eq(rotation.append_log(fixture.row("n")), true)
			helpers.assert_eq(settled.count, 1)
			helpers.assert_eq(select(2, fixture.read_file(world.path):gsub("\n", "")), 2)
		end)
	end)

	helpers.it("frees the journal once a read has written the rows owed", function()
		with_give_back({}, function(rotation, _, disk, _, settled)
			disk.full = false
			local rows, offset = rotation.read_new_entries()
			helpers.assert_eq({ #rows, settled.count }, { 1, 1 })
			rotation.set_offset(offset, "2026-03-04")
			helpers.assert_eq(rotation.append_log(fixture.row("n")), true)
			helpers.assert_eq(#rotation.read_new_entries(), 1)
		end)
	end)

	helpers.it("reports no other batch while the rows owed are still being verified", function()
		local faults = { ["a+"] = { write = fixture.torn_write(2) } }
		fixture({ faults = faults, turn_bytes = 2 }, function(rotation, world)
			local settled = 0
			helpers.assert_eq(rotation.append_batch({ fixture.row("s") }, function() settled = settled + 1 end), false)
			helpers.assert_eq(rotation.append_log(fixture.row("n")), false)
			helpers.assert_eq(settled, 0)
			helpers.assert_eq(fixture.said(world, "another batch"), false)
		end)
	end)

	helpers.it("does not write again from inside its own refusal report", function()
		with_give_back({}, function(rotation, world, disk)
			local answers = {}
			world.on_log = function(level)
				if level == "error" and #answers < 3 then
					answers[#answers + 1] = rotation.append_log(fixture.row("r"))
				end
			end
			local writes = disk.writes
			local rows, _, status = rotation.read_new_entries()
			helpers.assert_eq({ #rows, status }, { 0, rotation.READ_STATUS_FAILED })
			helpers.assert_eq(answers, { false })
			helpers.assert_eq(disk.writes, writes + 1)
		end)
	end)

	helpers.it("answers a failed read to a report raised while a row is being made", function()
		fixture({}, function(rotation, world)
			local statuses = {}
			world.on_log = function()
				world.on_log = nil
				statuses[1] = select(3, rotation.read_new_entries())
			end
			local broken = fixture.row("a")
			broken.key = broken
			helpers.assert_eq(rotation.append_log(broken), false)
			helpers.assert_eq(statuses, { rotation.READ_STATUS_FAILED })
		end)
	end)
end)
