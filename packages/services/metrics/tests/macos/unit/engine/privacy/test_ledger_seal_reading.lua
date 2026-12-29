--- tests/unit/metrics/engine/privacy/test_ledger_seal_reading.lua

--- ==============================================================================
--- MODULE: How data.sql Is Read For Its Seal (macOS)
--- DESCRIPTION:
--- A long ledger is read in slices while the dashboard keeps asking. A question
--- must not start the reading again, a slice must end on its budget, and a row
--- another device wrote or a statement of another form is never called sealed:
--- the file would enter a folder a cloud service reads with typed text in clear.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codec = require("metrics.engine.privacy.vault_codec")

local SEAL = "metrics.engine.privacy.ledger_seal"
local STUBS = { "core.logger.engine.logger", "core.events.timer_scheduler", "core.fs.adapters.ledger_scrub",
	"core.fs.adapters.ledger_rewrite_files" }
local PATH = "/m/by_device/mine/data.sql"
local BLOCK_BYTES = require("core.timing.engine.timings").count("limits", "ledger_rewrite_block_bytes")
local BUDGET_NS = require("metrics.engine.privacy.vault_data").migration.slice_budget_ms * 1000000
local ENVELOPE = "'" .. table.concat({ Codec.MARKER, ("a"):rep(Codec.KEY_ID_HEX_LENGTH), ("0"):rep(32),
	"cGF5bG9hZA==", ("0"):rep(64) }, Codec.SEPARATOR) .. "'"
local MOST_SLICES = 1000

--- One typing row whose text is a whole envelope.
local function typed_row(device, columns, values)
	return string.format("INSERT OR IGNORE INTO events_typing (device_id, id%s) VALUES ('%s', 1%s);\n",
		columns or ", text", device or "mine", values or ", " .. ENVELOPE)
end

--- @param body function fn(ask, world); world.slice() runs the next slice and says
---   whether there was one, world.finish() runs them all.
local function with_ledger(content, body)
	helpers.with_fresh_modules({ SEAL, table.unpack(STUBS) }, function()
		local world = { content = content, version = 0, timers = {}, cancelled = {}, errors = {}, clock = 0, look_ns = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function(source) world.errors[#world.errors + 1] = source end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			now_ns = function()
				local now = world.clock
				world.clock = now + world.look_ns
				return now
			end,
			after = function(_, fire)
				local handle = { fire = fire }
				world.timers[#world.timers + 1] = handle
				return handle, not world.refuse_timer
			end,
			cancel = function(handle) world.cancelled[#world.cancelled + 1] = handle return true end,
		}
		package.loaded["core.fs.adapters.ledger_scrub"] = { signature = function() return "v" .. world.version end }
		package.loaded["core.fs.adapters.ledger_rewrite_files"] = { new = function()
			return { read = function(offset, count)
				if world.unreadable then return nil end
				return world.content:sub(offset + 1, offset + count)
			end }
		end }
		local Seal = require(SEAL)
		function world.slice()
			local handle = table.remove(world.timers, 1)
			if handle then handle.fire() end
			return handle ~= nil
		end
		function world.finish()
			for _ = 1, MOST_SLICES do if not world.slice() then return end end
			error("the reading never ends")
		end
		body(function() return Seal.is_sealed(PATH, function() return true end) end, world)
	end)
end

--- @return boolean answer What a ledger answers once it was read.
local function answer_of(content)
	local answer
	with_ledger(content, function(ask, world)
		ask()
		world.finish()
		answer = ask()
	end)
	return answer
end

helpers.describe("a statement of a ledger asked whether it is sealed", function()
	for name, case in pairs({
		["a column the row does not name holds no text"] = { typed_row(nil, "", ""), true },
		["a column stored as NULL holds no text"] = { typed_row(nil, ", text", ", NULL"), true },
		["a row of another device is not sealed by this Mac"] = { typed_row("other"), false },
		["an update of a sealed table is not a sealed row"] = {
			typed_row() .. "UPDATE events_typing SET text='typed' WHERE id=1;\n", false },
		["the apostrophe of the first comment opens no text"] = { "-- this Mac's ledger\n" .. typed_row(), true },
		["the apostrophe of a comment right after a statement opens no text"] = {
			"COMMIT;-- this Mac's\n" .. typed_row(), true },
		["no row in clear hides between two comments that hold an apostrophe"] = {
			"COMMIT;-- this Mac's\n" .. typed_row() .. typed_row(nil, nil, ", 'typed'") .. "-- this Mac's\nCOMMIT;\n", false },
	}) do
		helpers.it(name, function() helpers.assert_eq(answer_of(case[1]), case[2]) end)
	end
end)

helpers.describe("a ledger longer than one read", function()
	-- The rows are cut by the reads at bytes that differ from one read to the next
	local count = BLOCK_BYTES * 4 // #typed_row() + 1
	local long = typed_row():rep(count)

	helpers.it("is sealed when the rows cut between two reads are whole", function()
		helpers.assert_eq(answer_of(long), true)
	end)

	helpers.it("is not sealed when only its last row is in clear", function()
		helpers.assert_eq(answer_of(long .. typed_row(nil, nil, ", 'typed'")), false)
	end)

	helpers.it("is read in one slice while the budget lasts", function()
		with_ledger(long, function(ask, world)
			world.look_ns = BUDGET_NS // MOST_SLICES
			ask()
			world.slice()
			helpers.assert_eq({ ask(), #world.timers }, { true, 0 })
		end)
	end)

	helpers.it("is left for the next slice at the very end of the budget", function()
		with_ledger(long, function(ask, world)
			world.look_ns = BUDGET_NS
			ask()
			world.slice()
			helpers.assert_eq({ ask(), #world.timers }, { false, 1 })
			local slices = 1
			while world.slice() do slices = slices + 1 end
			helpers.assert_eq({ ask(), slices > 4 }, { true, true }, "one block a slice")
		end)
	end)

	helpers.it("keeps its place, and answers no, however often it is asked meanwhile", function()
		with_ledger(long, function(ask, world)
			world.look_ns = BUDGET_NS
			for _ = 1, MOST_SLICES do
				if ask() then return end
				helpers.assert_eq(#world.timers, 1, "one slice waits")
				world.slice()
				if #world.timers == 0 then break end
				helpers.assert_eq(ask(), false, "answered before the whole file was read")
			end
			helpers.assert_eq(ask(), true)
		end)
	end)
end)

helpers.describe("a reading of the ledger that is disturbed", function()
	helpers.it("waits for one slice only after the file changed", function()
		with_ledger(typed_row(), function(ask, world)
			ask()
			world.version = 1
			helpers.assert_eq({ ask(), #world.timers }, { false, 1 })
			world.finish()
			helpers.assert_eq(ask(), true)
		end)
	end)

	helpers.it("leaves no answer of another content to a file put back as it was", function()
		with_ledger(typed_row(), function(ask, world)
			ask()
			world.version = 1
			world.finish()
			world.version = 0
			helpers.assert_eq({ ask(), #world.timers }, { false, 1 }, "it is read again")
		end)
	end)

	helpers.it("cancels a timer that was refused, and ignores it if it fires", function()
		with_ledger(typed_row(), function(ask, world)
			world.refuse_timer = true
			ask()
			local refused = world.timers[1]
			helpers.assert_true(world.canceled[1] == refused, "the refused timer is canceled")
			world.refuse_timer = false
			world.slice()
			helpers.assert_eq({ ask(), #world.timers, world.errors }, { false, 1, {} }, "the next question starts again")
			world.finish()
			helpers.assert_eq(ask(), true)
		end)
	end)

	helpers.it("names itself in the log when the file cannot be read", function()
		with_ledger(typed_row(), function(ask, world)
			world.unreadable = true
			ask()
			world.finish()
			helpers.assert_eq(world.errors, { SEAL })
		end)
	end)
end)
