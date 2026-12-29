--- tests/unit/metrics/engine/journal/id_repair/test_repair_owner_refusals.lua

--- ==============================================================================
--- MODULE: A Repair Of The History File That Is Refused
--- DESCRIPTION:
--- Whatever refuses (the disk, the cache, the vault), the history file stays the
--- former one, no copy of the typed text stays beside it, the log says what refused
--- without quoting it, and the file is not read again at every ingest.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.metrics.id_repair_ports")

local LEDGER, KEPT = Ports.LEDGER, Ports.LEDGER .. ".before-repair"
local CHECKED, BUILT_FROM = "ledger_ids_checked", "ledger_before_id_repair"
local PUBLISH = { publish = { 10, 9, 7 } }

local function error_line(reason)
	return "error keystats.id_repair: The history file whose row numbers restarted could not be repaired (" .. reason
		.. "); the next start retries."
end

local CASES = {
	{ name = "a step that fails", step = { "failed", "the vault is locked" }, reason = "the vault is locked" },
	{ name = "a step that raises", step = { raise = true }, reason = "a step raised an error" },
	{ name = "the next number", refuse_persist = true, reason = "the next number could not be stored" },
	{ name = "the record of the file the cache was built from", refuse_sql = BUILT_FROM, reason = "the cache could not be changed" },
	{ name = "the resume point of the vault pass", refuse_sql = "ledger_vault_rewrite", reason = "the cache could not be changed" },
	{ name = "the second name", refuse_link = true, reason = "the former file could not be kept" },
	{ name = "a second name left there", kept = "1:0", refuse_remove = KEPT, reason = "the former file could not be kept" },
	{ name = "the replacement", published = { nil, "no room" }, reason = "no room" },
}

helpers.describe("a refused repair", function()
	for _, case in ipairs(CASES) do
		helpers.it("changes nothing and says what refused: " .. case.name, function()
			Ports.with(function(repair, world)
				world.steps, world.published = { case.step or PUBLISH }, { case.published }
				world.files[KEPT] = case.kept
				for _, name in ipairs({ "refuse_persist", "refuse_sql", "refuse_link", "refuse_remove" }) do world[name] = case[name] end
				helpers.assert_eq({ world.advance(), repair.is_running() }, { "refused", false })
				helpers.assert_eq(world.files, { [LEDGER] = "1:1", [KEPT] = case.kept })
				helpers.assert_eq(world.logs, { error_line(case.reason) })
				helpers.assert_true((world.db.meta[BUILT_FROM] or "") == "" or case.refuse_sql == BUILT_FROM,
					"the cache is still the one of this file")
				helpers.assert_eq({ world.advance(), world.passes, #world.logs }, { "refused", 1, 1 }, "and is not tried again")
			end)
		end)
	end

	helpers.it("is tried again at the next start, when the vault opens, or with another file", function()
		Ports.with(function(repair, world)
			local function refused_again()
				world.steps = { { "failed", "the vault is locked" } }
				return { world.advance(), world.passes }
			end
			world.vault = "locked"
			helpers.assert_eq(refused_again(), { "refused", 1 })
			world.vault = "unlocked"
			helpers.assert_eq(refused_again(), { "refused", 2 })
			world.files[LEDGER] = "1:4"
			helpers.assert_eq(refused_again(), { "refused", 3 })
			helpers.assert_eq(refused_again(), { "refused", 3 })
			repair.sweep(LEDGER)
			helpers.assert_eq(refused_again(), { "refused", 4 })
		end)
	end)

	helpers.it("ends also when the cache was closed meanwhile", function()
		Ports.with(function(repair, world)
			world.db.closed, world.steps = true, { { "failed", "the ledger could not be read" } }
			world.db.meta[BUILT_FROM] = "1:1"
			helpers.assert_eq({ world.advance(), repair.is_running() }, { "refused", false })
			helpers.assert_eq(world.logs, { error_line("the ledger could not be read") })
		end)
	end)

	helpers.it("lets the next slice of a timer end it the same way", function()
		Ports.with(function(repair, world)
			world.steps = { { "more" }, { "failed", "no room" } }
			world.advance()
			world.fire()
			helpers.assert_eq({ repair.is_running(), #world.timers, world.logs }, { false, 1, { error_line("no room") } })
		end)
	end)
end)

helpers.describe("a cache built from an older file still", function()
	helpers.it("stays marked, whether the second repair ends or not", function()
		for _, case in ipairs({ { { nil, "no room" }, "1:0" }, { { "done" }, "replaced" } }) do
			Ports.with(function(repair, world)
				world.db.meta[BUILT_FROM] = "1:0"
				world.steps, world.published = { PUBLISH }, { case[1] }
				world.advance()
				helpers.assert_eq(world.db.meta[BUILT_FROM], case[2])
				repair.cancel()
				repair.renewed_cache(world.db, Ports.PATHS)
				helpers.assert_eq(world.count("open"), 1, "the next start counts again")
			end)
		end
	end)
end)

helpers.describe("a sound file whose end cannot be recorded", function()
	local function read_once(prepare)
		Ports.with(function(repair, world)
			prepare(world)
			for _ = 1, 4 do
				world.steps = { { "healthy" } }
				helpers.assert_eq(world.advance(), "done")
			end
			helpers.assert_eq({ world.passes, world.db.meta[CHECKED] }, { 1 }, "the whole file is read once in a session")
			repair.sweep(LEDGER)
			world.advance()
			helpers.assert_eq(world.passes, 2, "and again at the next start")
		end)
	end

	helpers.it("is read once when the former file cannot be removed", function()
		read_once(function(world) world.files[KEPT], world.refuse_remove = "1:0", KEPT end)
		Ports.with(function(_, world)
			world.files[KEPT], world.refuse_remove, world.steps = "1:0", KEPT, { { "healthy" } }
			world.advance()
			helpers.assert_eq(world.logs,
				{ "warn keystats.id_repair: The former history file could not be removed yet; the next start retries." })
		end)
	end)

	helpers.it("is read once when the cache refuses the record", function()
		read_once(function(world) world.refuse_sql = CHECKED end)
	end)

	helpers.it("is read once when the cache was closed", function()
		read_once(function(world) world.db.closed = true end)
	end)
end)

helpers.describe("the cache a start finds", function()
	helpers.it("stays when it was built from this very file, or never knew a repair", function()
		for _, built_from in ipairs({ "none", "", "1:1" }) do
			Ports.with(function(repair, world)
				if built_from ~= "none" then world.db.meta[BUILT_FROM] = built_from end
				helpers.assert_eq({ repair.renewed_cache(world.db, Ports.PATHS) == world.db, world.acts, world.logs }, { true, {}, {} })
			end)
		end
	end)

	helpers.it("is replaced by a new one when a repair replaced its file", function()
		Ports.with(function(repair, world)
			local former = world.db
			former.meta[BUILT_FROM] = "1:0"
			world.files[Ports.CACHE], world.files[Ports.CACHE .. "-wal"] = "2:1", "2:2"
			local renewed = repair.renewed_cache(former, Ports.PATHS)
			helpers.assert_eq({ renewed ~= former, renewed == world.db, world.files }, { true, true, { [LEDGER] = "1:1" } })
			helpers.assert_eq({ world.acts[1], world.acts[#world.acts] }, { "close", "open" }, "closed first, opened last")
			helpers.assert_eq(world.logs,
				{ "info keystats.id_repair: The history file was repaired: the statistics are counted again from it." })
		end)
	end)

	helpers.it("stops the start when it cannot be replaced: it would hide the repaired rows", function()
		for _, refusal in ipairs({ { "refuse_close", true }, { "refuse_remove", Ports.CACHE }, { "refuse_open", true } }) do
			Ports.with(function(repair, world)
				world.db.meta[BUILT_FROM], world.files[Ports.CACHE], world[refusal[1]] = "1:0", "2:1", refusal[2]
				local ok, reason = pcall(repair.renewed_cache, world.db, Ports.PATHS)
				helpers.assert_eq({ ok, reason }, { false, "the cache built from the former history file could not be replaced" })
				helpers.assert_eq(world.count("open"), refusal[1] == "refuse_open" and 1 or 0)
			end)
		end
	end)
end)
