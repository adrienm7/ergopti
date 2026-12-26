--- tests/unit/metrics/engine/journal/test_journal_recovery_proof.lua

--- ==============================================================================
--- MODULE: Journal Recovery Proof
--- DESCRIPTION:
--- After a write the disk refused, the journal appends the rest of the row only
--- once it has proved what already reached the file. Each step of that proof
--- that cannot be made keeps the row waiting, writes nothing and says which.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.rotation_fixture")

local ROW_BYTES = hs.json.encode(fixture.row("a")) .. "\n"

--- Refuses the first write after `count` bytes, then lets `arm` disturb the retry.
--- @param options table { count, turn_bytes, stage, read, seek, between }
local function refused_recovery(options)
	local faults, armed = {}, false
	faults["a+"] = { write = fixture.torn_write(options.count or 3) }
	for _, name in ipairs({ "read", "seek" }) do
		if options[name] then
			local ends = 0
			faults["a+"][name] = function(handle, first, second)
				if not armed then return handle[name](handle, first, second) end
				if first == "end" then ends = ends + 1 end
				return options[name](handle, first, second, ends)
			end
		end
	end
	fixture({ faults = faults, turn_bytes = options.turn_bytes }, function(rotation, world)
		local held = fixture.row("a")
		helpers.assert_eq(rotation.append_log(held), false)
		armed = true
		if options.between then
			helpers.assert_eq(rotation.append_log(held), false)
			options.between(world.path)
		end
		local before = fixture.read_file(world.path)
		helpers.assert_eq(rotation.append_log(held), false)
		helpers.assert_eq(fixture.read_file(world.path), before)
		helpers.assert_true(fixture.said(world, options.stage), table.concat(world.logs, " | "))
		helpers.assert_eq(#rotation.pending_entries(), 1)
	end)
end

local function add_bytes(path, bytes)
	local file = assert(io.open(path, "ab"))
	assert(file:write(bytes))
	assert(file:close())
end

--- Answers one read of `size` with the given results, and the others truly.
local function answering_read(size, ...)
	local results = table.pack(...)
	return function(handle, amount)
		if amount == size then return table.unpack(results, 1, results.n) end
		return handle:read(amount)
	end
end

helpers.describe("journal recovery: the file is not as long as it can be", function()
	local cases = {
		["was cut below the row's start"] = -1,
		["holds more than the whole row"] = #ROW_BYTES + 1,
		["cannot tell its length"] = false,
	}
	for name, length in pairs(cases) do
		helpers.it("keeps the row waiting when the journal " .. name, function()
			refused_recovery({ stage = "recovery end validation", seek = function(handle, whence, offset)
				if whence ~= "end" then return handle:seek(whence, offset) end
				if length == false then return nil, "refused" end
				return length
			end })
		end)
	end

	helpers.it("keeps the row waiting when the file grew between two turns", function()
		local next_byte = ROW_BYTES:sub(4, 4)
		refused_recovery({ turn_bytes = 2, stage = "recovery end validation",
			between = function(path) add_bytes(path, next_byte) end })
	end)
end)

helpers.describe("journal recovery: the written part cannot be read back", function()
	helpers.it("keeps the row waiting when the cursor cannot return", function()
		refused_recovery({ stage = "recovery prefix seek", seek = function(handle, whence, offset)
			if whence == "set" then return nil, "refused" end
			return handle:seek(whence, offset)
		end })
	end)

	local prefix = ROW_BYTES:sub(1, 3)
	local cases = {
		["the read reports an error text"] = answering_read(3, prefix, "I/O error"),
		["the read reports an error number"] = answering_read(3, prefix, nil, 5),
		["the read throws"] = function(handle, amount)
			if amount == 3 then error("gone") end
			return handle:read(amount)
		end,
		["the read comes back short"] = answering_read(3, prefix:sub(1, 2)),
		["the read returns nothing"] = answering_read(3, nil),
	}
	for name, read in pairs(cases) do
		helpers.it("keeps the row waiting when " .. name, function()
			refused_recovery({ stage = "recovery prefix read", read = read })
		end)
	end

	helpers.it("keeps the row waiting when a one-byte turn reads nothing", function()
		refused_recovery({ turn_bytes = 2, stage = "recovery prefix read", read = answering_read(1, nil) })
	end)

	helpers.it("keeps the row waiting when nothing was written yet something is read", function()
		refused_recovery({ count = 0, stage = "recovery prefix read", read = answering_read(0, "Z") })
	end)

	helpers.it("keeps the row waiting when the bytes on disk are not its own", function()
		refused_recovery({ stage = "recovery prefix comparison", read = answering_read(3, "zzz") })
	end)
end)

helpers.describe("journal recovery: the end of the written part", function()
	local cases = {
		["more bytes follow"] = answering_read(1, "x"),
		["the end reports an error text"] = answering_read(1, nil, "I/O error"),
		["the end reports an error number"] = answering_read(1, nil, nil, 5),
		["asking for the end throws"] = function(handle, amount)
			if amount == 1 then error("gone") end
			return handle:read(amount)
		end,
	}
	for name, read in pairs(cases) do
		helpers.it("keeps the row waiting when " .. name, function()
			refused_recovery({ stage = "recovery EOF validation", read = read })
		end)
	end

	for name, answer in pairs({ ["cannot be asked"] = false, ["moved"] = 1 }) do
		helpers.it("keeps the row waiting when the append position " .. name, function()
			refused_recovery({ stage = "recovery append seek", seek = function(handle, whence, offset, ends)
				if whence == "end" and ends % 2 == 0 then
					if answer == false then return nil, "refused" end
					return answer
				end
				return handle:seek(whence, offset)
			end })
		end)
	end
end)

helpers.describe("journal recovery: finishing the row", function()
	for _, count in ipairs({ 0, 1, #ROW_BYTES - 1 }) do
		helpers.it("completes one exact row after " .. count .. " bytes reached the disk", function()
			fixture({ faults = { ["a+"] = { write = fixture.torn_write(count) } } }, function(rotation, world)
				local held = fixture.row("a")
				helpers.assert_eq(rotation.append_log(held), false)
				helpers.assert_true(fixture.said(world, "write failed"), world.logs[1])
				helpers.assert_eq(rotation.append_log(held), true)
				helpers.assert_eq(fixture.read_file(world.path), ROW_BYTES)
			end)
		end)
	end

	helpers.it("accepts an empty answer where nothing had been written", function()
		local read = answering_read(0, "")
		local faults = { ["a+"] = { write = fixture.torn_write(0), read = read } }
		fixture({ faults = faults }, function(rotation, world)
			local held = fixture.row("a")
			helpers.assert_eq(rotation.append_log(held), false)
			helpers.assert_eq(rotation.append_log(held), true)
			helpers.assert_eq(fixture.read_file(world.path), ROW_BYTES)
		end)
	end)

	helpers.it("acknowledges a row already whole on disk although the disk stays full", function()
		local writes = 0
		local faults = { ["a+"] = { write = function(handle, bytes)
			writes = writes + 1
			if writes == 1 then assert(handle:write(bytes)) end
			return nil, "disk full"
		end } }
		fixture({ faults = faults }, function(rotation, world)
			local held = fixture.row("a")
			helpers.assert_eq(rotation.append_log(held), false)
			helpers.assert_eq(rotation.append_log(held), true)
			helpers.assert_eq(writes, 1)
			helpers.assert_eq(fixture.read_file(world.path), ROW_BYTES)
		end)
	end)

	helpers.it("separates a torn former row once, not before every later row", function()
		fixture({ bytes = "torn", faults = { ["a+"] = { write = fixture.torn_write(2) } } },
			function(rotation, world)
				local held = fixture.row("a")
				helpers.assert_eq(rotation.append_log(held), false)
				helpers.assert_eq(rotation.append_log(held), true)
				helpers.assert_eq(rotation.append_log(fixture.row("b")), true)
				helpers.assert_eq(fixture.read_file(world.path),
					"torn\n" .. ROW_BYTES .. hs.json.encode(fixture.row("b")) .. "\n")
			end)
	end)
end)
