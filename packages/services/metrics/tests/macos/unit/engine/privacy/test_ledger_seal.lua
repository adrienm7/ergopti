--- tests/unit/metrics/engine/privacy/test_ledger_seal.lua

--- ==============================================================================
--- MODULE: What data.sql Itself Says Of Its Seal (macOS)
--- DESCRIPTION:
--- The answer lets the file into a folder a cloud service reads: it is no until
--- the whole file was read, for as long as it stays the same, and for one column
--- that is not a whole envelope.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codec = require("metrics.engine.privacy.vault_codec")

local SEAL = "metrics.engine.privacy.ledger_seal"
local STUBS = { "core.logger.engine.logger", "core.events.timer_scheduler", "core.fs.adapters.ledger_scrub",
	"core.fs.adapters.ledger_rewrite_files" }
local PATH = "/m/by_device/mine/data.sql"
local HEADER = "-- it's this Mac's; schema_version 2\nPRAGMA foreign_keys = OFF;\n"
local ENVELOPE = table.concat({ Codec.MARKER, ("a"):rep(Codec.KEY_ID_HEX_LENGTH), ("0"):rep(32), "cGF5bG9hZA==",
	("0"):rep(64) }, Codec.SEPARATOR)
local MOST_SLICES = 100

--- One committed row of this Mac whose columns are SQL literals.
local function row(name, columns)
	local names, values = { "device_id", "id" }, { "'mine'", "1" }
	for column, literal in pairs(columns) do names[#names + 1], values[#values + 1] = column, literal end
	return string.format("BEGIN TRANSACTION;\nINSERT OR IGNORE INTO %s (%s) VALUES (%s);\nCOMMIT;\n", name,
		table.concat(names, ", "), table.concat(values, ", "))
end

local SEALED = HEADER .. row("events_typing", { text = "'" .. ENVELOPE .. "'", events_json = "''", rich_text = "NULL" })

--- @param body function fn(ask, world); world = { content, changes, timers, errors, writer_open, tick }
local function with_ledger(content, body)
	helpers.with_fresh_modules({ SEAL, table.unpack(STUBS) }, function()
		local world = { content = content, changes = 0, timers = {}, errors = {}, clock = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message) world.errors[#world.errors + 1] = message end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = {
			-- Each look costs a slice: every step of the reading is a slice of its own
			now_ns = function() world.clock = world.clock + 1e9 return world.clock end,
			after = function(_, fire) world.timers[#world.timers + 1] = fire return {}, not world.refuse_timer end,
			cancel = function() return true end,
		}
		package.loaded["core.fs.adapters.ledger_scrub"] = { signature = function()
			return world.content and #world.content .. ":" .. world.changes
		end }
		package.loaded["core.fs.adapters.ledger_rewrite_files"] = { new = function()
			return { read = function(offset, count)
				if world.unreadable then return nil end
				return world.content:sub(offset + 1, offset + count)
			end }
		end }
		local Seal = require(SEAL)
		--- Runs the reading to its end.
		function world.tick()
			for _ = 1, MOST_SLICES do
				local fire = table.remove(world.timers, 1)
				if not fire then return end
				fire()
			end
			error("the reading never ends")
		end
		body(function() return Seal.is_sealed(PATH, function() return not world.writer_open end) end, world)
	end)
end

--- @return boolean answer What a ledger answers once it was read.
local function answer_of(content)
	local answer
	with_ledger(content, function(ask, world)
		helpers.assert_eq(ask(), false, "answered before the file was read")
		world.tick()
		answer = ask()
		helpers.assert_eq({ #world.timers, world.errors }, { 0, {} }, "the file is read once")
	end)
	return answer
end

helpers.describe("a ledger asked whether it is sealed", function()
	helpers.it("says yes once it was read whole", function()
		helpers.assert_eq(answer_of(SEALED), true)
		helpers.assert_eq(answer_of(SEALED .. "\n-- === day rollover 2026-10-20 -> 2026-10-21 ===\n"), true)
		helpers.assert_eq(answer_of(HEADER), true, "no typed text at all")
		helpers.assert_eq(answer_of(SEALED .. row("events_app_switch", { app = "'Editor'" })), true, "no typed column")
	end)

	helpers.it("says no for a text of any sealed column that is not a whole envelope", function()
		for name, columns in pairs({ events_typing = { "text", "events_json", "rich_text" }, events_roi = { "meta_json" },
			events_hotstring = { "trigger", "replacement" },
			events_llm = { "context", "predictions_json", "prediction", "all_predictions_json", "deleted_text" } }) do
			for _, column in ipairs(columns) do
				for _, literal in ipairs({ "'typed'", "'" .. ENVELOPE:sub(1, -2) .. "'", "7", "x'00'" }) do
					helpers.assert_eq(answer_of(SEALED .. row(name, { [column] = literal })), false, column .. " " .. literal)
				end
			end
		end
	end)

	helpers.it("is read again after it changed", function()
		with_ledger(SEALED, function(ask, world)
			ask()
			world.tick()
			world.content = SEALED .. row("events_hotstring", { trigger = "'typed'" })
			helpers.assert_eq(ask(), false)
			world.tick()
			helpers.assert_eq(ask(), false)
			world.content, world.changes = SEALED, 1
			ask()
			world.tick()
			helpers.assert_eq(ask(), true)
		end)
	end)

	helpers.it("keeps no answer of a file that changed while it was read", function()
		with_ledger(SEALED, function(ask, world)
			ask()
			table.remove(world.timers, 1)()
			world.changes = 1
			world.tick()
			helpers.assert_eq({ ask(), #world.timers }, { false, 1 }, "it is read again")
		end)
	end)

	helpers.it("stops reading once a writer has the files", function()
		with_ledger(SEALED, function(ask, world)
			ask()
			world.writer_open = true
			world.tick()
			world.writer_open = false
			helpers.assert_eq({ ask(), #world.timers }, { false, 1 }, "the next question starts again")
		end)
	end)

	helpers.it("says no, and why in the log, when it cannot be read", function()
		with_ledger(SEALED, function(ask, world)
			world.unreadable = true
			ask()
			world.tick()
			helpers.assert_eq({ ask(), #world.errors }, { false, 1 })
			helpers.assert_true(world.errors[1]:find("could not be read", 1, true) ~= nil)
		end)
		with_ledger(nil, function(ask, world) helpers.assert_eq({ ask(), #world.timers }, { false, 0 }, "no file") end)
	end)

	helpers.it("is asked again after a refused timer", function()
		with_ledger(SEALED, function(ask, world)
			world.refuse_timer = true
			ask()
			world.refuse_timer, world.timers = false, {}
			ask()
			world.tick()
			helpers.assert_eq(ask(), true)
		end)
	end)
end)
