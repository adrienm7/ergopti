--- tests/unit/metrics/engine/journal/test_journal_refused_steps.lua

--- ==============================================================================
--- MODULE: Journal Refused Steps
--- DESCRIPTION:
--- What the journal answers, writes and logs when one native step is refused:
--- the start's record boundary, the recovery of a refused write, the tail read
--- and the day's rollover. Also that two equal rows are not sealed alike.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_rotation = require("tests.support.metrics.rotation_fixture")

local STAMP = "2026-03-04 10:00:00.000"
local ROW = '{"type":"shortcut","timestamp":"' .. STAMP .. '","key":"k"}\n'

local function row(key)
	return { type = "shortcut", timestamp = STAMP, key = key }
end

local function read_file(path)
	local file = assert(io.open(path, "rb"))
	local bytes = file:read("a")
	file:close()
	return bytes
end

--- A seek that refuses one whence and serves the others.
local function refusing_seek(refused, answer)
	return function(handle, whence, offset)
		if whence == refused then return answer end
		return handle:seek(whence, offset)
	end
end

helpers.describe("journal start: the boundary it could not inspect", function()
	for _, case in ipairs({ { stage = "size query", whence = "end" }, { stage = "tail seek", whence = "set" } }) do
		helpers.it("names the " .. case.stage .. " that failed", function()
			with_rotation({ bytes = ROW, faults = { ["a+"] = { seek = refusing_seek(case.whence, nil) } } },
				function(rotation, world)
					helpers.assert_eq(rotation.append_log(row("a")), false)
					helpers.assert_true(world.logs[1]:find(case.stage, 1, true) ~= nil, world.logs[1])
					helpers.assert_eq(read_file(world.path), ROW)
				end)
		end)
	end
end)

helpers.describe("journal tail read: statuses", function()
	helpers.it("answers 'batch' while rows are left unread", function()
		with_rotation({ bytes = ROW:rep(5001) }, function(rotation)
			local _, _, status = rotation.read_new_entries()
			helpers.assert_eq(status, "batch")
			helpers.assert_eq(rotation.READ_STATUS_BATCH, "batch")
		end)
	end)

	for _, case in ipairs({
		{ name = "cannot return to its cursor", seek = refusing_seek("set", nil) },
		{ name = "ends before the size it had", seek = refusing_seek("cur", 1) },
	}) do
		helpers.it("answers a failure when the journal " .. case.name, function()
			with_rotation({ bytes = ROW, faults = { r = { seek = case.seek } } }, function(rotation)
				local rows, offset, status = rotation.read_new_entries()
				helpers.assert_eq({ rows, offset, status }, { {}, 0, rotation.READ_STATUS_FAILED })
			end)
		end)
	end
end)

helpers.describe("journal recovery: a foreign byte where the row should start", function()
	helpers.it("appends nothing after a first byte it did not write", function()
		local torn = false
		local faults = { ["a+"] = { write = function(handle, bytes)
			if torn then return handle:write(bytes) end
			torn = true
			assert(handle:write("X"))
			return nil, "disk full"
		end } }
		with_rotation({ faults = faults }, function(rotation, world)
			local held = row("a")
			helpers.assert_eq(rotation.append_log(held), false)
			helpers.assert_eq(rotation.append_log(held), false)
			helpers.assert_eq(read_file(world.path), "X")
		end)
	end)
end)

helpers.describe("journal rollover: a stream macOS will not close", function()
	helpers.it("retires nothing and says the close is pending", function()
		local retired = 0
		local owner = { rollover = function() retired = retired + 1; return false end }
		local faults = { ["a+"] = { close = function() return nil, "refused" end } }
		with_rotation({ ledger = owner, faults = faults, date = "2026-03-03" }, function(rotation, world)
			helpers.assert_eq(rotation.rollover("/virtual/data.sql", rotation.READ_STATUS_EOF,
				function() return true end), false)
			helpers.assert_eq(retired, 0)
			helpers.assert_true(world.logs[#world.logs]:find("close remains pending", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("journal sealing: initialisation inputs", function()
	helpers.it("never repeats one for two equal rows written at the same instant", function()
		with_rotation({}, function(rotation)
			local seen = {}
			local Cipher = package.loaded["metrics.engine.privacy.text_cipher"]
			Cipher.is_sealing = function() return true end
			Cipher.encrypt = function(_, input, text) seen[#seen + 1] = input; return "sealed:" .. #text end
			hs.timer.absoluteTime = function() return 1000 end
			local typed = { type = "typing", timestamp = STAMP, text = "a" }
			helpers.assert_eq(rotation.append_log(typed), true)
			helpers.assert_eq(rotation.append_log(typed), true)
			helpers.assert_eq(#seen, 2)
			helpers.assert_true(seen[1] ~= seen[2], seen[1])
		end)
	end)
end)
