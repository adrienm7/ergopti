--- tests/unit/menu/ui/transactions/test_recoverable_move_compatibility_mut.lua

--- ==============================================================================
--- MODULE: Recoverable Move Compatibility Seam
--- DESCRIPTION:
--- Drives the byte-comparing mode the pure-Lua fixtures use, over a table of
--- files whose every read is journaled and can be scripted by its rank.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local SOURCE, BACKUP = "/config.toml", "/config.toml.bak"
local ERROR = "error|menu_file_moves|"
local INFO = "info|menu_file_moves|"
local OBSERVE = { "read:" .. SOURCE, "read:" .. BACKUP, "read:" .. SOURCE, "read:" .. BACKUP }
local FORWARD, INVERSE = "move:" .. SOURCE .. ">" .. BACKUP, "move:" .. BACKUP .. ">" .. SOURCE

--- Flattens call names and call lists into one expected journal.
local function sequence(...)
	local joined = {}
	for _, part in ipairs({ ... }) do
		if type(part) == "string" then joined[#joined + 1] = part
		else for _, entry in ipairs(part) do joined[#joined + 1] = entry end end
	end
	return joined
end

--- Builds one mover; `world.reads[n]` replaces the n-th read's result.
local function build(world)
	world = world or {}
	world.journal, world.reads = {}, world.reads or {}
	world.files = world.files or { [SOURCE] = "bytes" }
	local reads = 0
	local function log(entry) world.journal[#world.journal + 1] = entry end
	world.read = function(path)
		reads = reads + 1
		log("read:" .. path)
		local scripted = world.reads[reads]
		if type(scripted) == "function" then return scripted() end
		if scripted then return scripted[1], scripted[2], scripted[3] end
		if world.files[path] == nil then return nil, "absent" end
		return world.files[path], "ok"
	end
	world.move = function(source, destination)
		log("move:" .. source .. ">" .. destination)
		local script = world.reply or { value = true, act = true }
		if script.act then world.files[destination], world.files[source] = world.files[source], nil end
		if script.raise then error(script.raise, 0) end
		return script.value, script.detail
	end
	world.module, world.logs = World.load("menu.ui.transactions.recoverable_file_moves",
		{ ["core.fs.adapters.file_system"] = {} })
	world.mover = world.module.create({ read_with_status = world.read,
		[world.alias or "move_no_replace"] = world.move, backup_path = function() return BACKUP end })
	--- Restarts the read ranks and empties both journals.
	function world.clear()
		reads, world.reads = 0, {}
		World.take(world.journal)
		World.take(world.logs)
	end
	return world
end

--- Builds a world whose capture succeeded, with empty journals.
local function captured(world)
	world = build(world)
	world.entry = world.mover.capture(SOURCE)
	world.clear()
	return world
end

--- Builds a world whose file already moved, with empty journals.
local function moved(world)
	world = captured(world)
	helpers.assert_eq(world.mover.move(world.entry), true)
	world.clear()
	return world
end

-- Every refusal of the move primitive, with the detail its log line carries.
local REFUSALS = {
	{ { value = false, detail = "busy" }, "busy." },
	{ { value = false }, "false." },
	{ { value = 1 }, "1." },
	{ { raise = "move raise" }, "move raise <traceback>" },
	-- A port that raises a literal true must not pass for its acknowledgement.
	{ { raise = true }, "true." },
}

helpers.describe("recoverable move compatibility capture", function()
	helpers.it("accepts either name of the primitive and refuses a malformed one", function()
		for _, alias in ipairs({ "move_no_replace", "rename" }) do
			local world = captured({ alias = alias })
			helpers.assert_eq(world.mover.move(world.entry), true, alias)
			helpers.assert_eq(world.files, { [BACKUP] = "bytes" })
			world.clear()
			helpers.assert_eq(world.module.create({ read_with_status = world.read, [alias] = 12 }), nil)
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable file-move dependencies are invalid." })
		end
		local world = build()
		helpers.assert_eq(world.module.create({ rename = world.move }), nil, "the reader stays required")
		helpers.assert_eq(world.module.create({ rename = world.move, read_with_status = world.read,
			backup_path = 12 }), nil)
	end)

	helpers.it("captures the bytes, or the absence, beside an absent backup", function()
		local world = build()
		helpers.assert_eq(world.mover.capture(SOURCE), { path = SOURCE, backup = BACKUP, content = "bytes",
			existed = true, moved = false })
		helpers.assert_eq(world.journal, { "read:" .. SOURCE, "read:" .. BACKUP })
		world = build({ files = {} })
		helpers.assert_eq(world.mover.capture(SOURCE), { path = SOURCE, backup = BACKUP, existed = false, moved = false })
	end)

	helpers.it("refuses a source it cannot classify", function()
		for _, case in ipairs({ { { nil, "error", "denied" }, "denied." }, { { 12, "ok" }, "ok." },
			{ { "partial", "error", "denied" }, "denied." },
			{ {}, "unclassified path." }, { function() error("read raise", 0) end, "read raise <traceback>" } }) do
			local world = build({ reads = { case[1] } })
			local entry, detail = world.mover.capture(SOURCE)
			helpers.assert_eq({ entry, detail }, { nil, "source-classification-failed" })
			helpers.assert_eq(world.journal, { "read:" .. SOURCE })
			helpers.assert_eq(world.logs, { ERROR .. "Cannot classify '" .. SOURCE
				.. "' before recoverable reset: " .. case[2] })
		end
	end)

	helpers.it("refuses a backup that is not provably absent", function()
		for _, case in ipairs({ { { "old", "ok" }, "ok." }, { { nil, "error", "denied" }, "denied." } }) do
			local world = build({ reads = { [2] = case[1] } })
			local entry, detail = world.mover.capture(SOURCE)
			helpers.assert_eq({ entry, detail }, { nil, "backup-not-absent" })
			helpers.assert_eq(world.logs, { ERROR .. "Recovery destination '" .. BACKUP
				.. "' is not provably absent: " .. case[2] })
		end
	end)
end)

helpers.describe("recoverable move compatibility move", function()
	helpers.it("moves once and proves the result", function()
		local world = captured()
		helpers.assert_eq(world.mover.move(world.entry), true)
		helpers.assert_eq(world.journal, sequence(OBSERVE, OBSERVE, FORWARD, OBSERVE))
		helpers.assert_eq(world.entry.moved, true)
		helpers.assert_eq(world.logs, { INFO .. "Configuration moved to recovery path '" .. BACKUP .. "'." })
		world.clear()
		world.entry.moved = false
		helpers.assert_eq(world.mover.move(world.entry), true)
		helpers.assert_eq(world.journal, OBSERVE, "a finished move is not repeated")
		helpers.assert_eq({ world.entry.moved, world.logs }, { true, {} })
	end)

	helpers.it("accepts an absent capture only while both paths stay absent", function()
		local world = captured({ files = {} })
		helpers.assert_eq(world.mover.move(world.entry), true)
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, sequence(OBSERVE, OBSERVE))
		for _, path in ipairs({ SOURCE, BACKUP }) do
			world.files = { [path] = "new" }
			helpers.assert_eq(world.mover.move(world.entry), false)
			helpers.assert_eq(world.mover.restore(world.entry), false)
		end
	end)

	helpers.it("refuses to move over a changed precondition", function()
		for _, files in ipairs({ { [SOURCE] = "other" }, {}, { [SOURCE] = "bytes", [BACKUP] = "old" },
			{ [BACKUP] = "other" }, { [SOURCE] = "other", [BACKUP] = "bytes" } }) do
			local world = captured()
			world.files = files
			helpers.assert_eq(world.mover.move(world.entry), false)
			helpers.assert_eq(world.journal, sequence(OBSERVE, OBSERVE))
			helpers.assert_eq(world.logs, { ERROR .. "Recoverable move precondition changed for '" .. SOURCE .. "'." })
			helpers.assert_eq(world.entry.moved, false)
		end
	end)
end)

helpers.describe("recoverable move compatibility move refusals", function()
	-- Each of the four reads of one observation is the one that differs, so a
	-- split snapshot can never be certified by its other half.
	helpers.it("accepts only two identical observations", function()
		for rank = 1, 4 do
			for _, scripted in ipairs({ { nil, "error", "denied" }, { "split", "ok" }, { nil, "absent" } }) do
				local world = moved()
				local same = (rank % 2 == 1) == (scripted[2] == "absent") and scripted[2] ~= "ok"
					and scripted[2] ~= "error"
				if not same then
					world.reads = { [rank] = scripted }
					helpers.assert_eq(world.mover.move(world.entry), false, "rank " .. rank .. " " .. scripted[2])
					helpers.assert_eq(world.logs, { ERROR .. "Recoverable move precondition changed for '" .. SOURCE .. "'." })
				end
			end
		end
	end)

	helpers.it("refuses an unstable original state", function()
		for rank = 5, 8 do
			for _, scripted in ipairs({ { nil, "error", "denied" }, { "split", "ok" } }) do
				local world = captured()
				world.reads = { [rank] = scripted }
				helpers.assert_eq(world.mover.move(world.entry), false)
				helpers.assert_eq(world.journal, sequence(OBSERVE, OBSERVE), "nothing is moved")
			end
		end
	end)

	helpers.it("reports a refused move and what it left behind", function()
		for _, refusal in ipairs(REFUSALS) do
			for _, act in ipairs({ false, true }) do
				local world = captured()
				world.reply = { value = refusal[1].value, detail = refusal[1].detail, raise = refusal[1].raise, act = act }
				helpers.assert_eq(world.mover.move(world.entry), false)
				helpers.assert_eq(world.entry.moved, act)
				helpers.assert_eq(world.logs, { ERROR .. "Recoverable move did not commit for '" .. SOURCE
					.. "': " .. refusal[2] })
			end
		end
		local world = captured()
		world.reply = { value = true }
		helpers.assert_eq(world.mover.move(world.entry), false, "an unproved acknowledgement is refused")
		helpers.assert_eq(world.entry.moved, false)
		helpers.assert_eq(world.logs, { ERROR .. "Recoverable move did not commit for '" .. SOURCE .. "': true." })
	end)
end)

helpers.describe("recoverable move compatibility restore", function()
	helpers.it("restores once and proves the result", function()
		local world = moved()
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, sequence(OBSERVE, OBSERVE, OBSERVE, INVERSE, OBSERVE))
		helpers.assert_eq({ world.files, world.entry.moved }, { { [SOURCE] = "bytes" }, false })
		helpers.assert_eq(world.logs, { INFO .. "Configuration restored from recovery path '" .. BACKUP .. "'." })
		world.clear()
		world.entry.moved = true
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, OBSERVE, "an exact source needs no inverse")
		helpers.assert_eq({ world.entry.moved, world.logs }, { false, {} })
	end)

	helpers.it("accepts an original state the first observation missed", function()
		local world = captured()
		world.entry.moved = true
		world.reads = { { nil, "error", "denied" } }
		helpers.assert_eq(world.mover.restore(world.entry), true)
		helpers.assert_eq(world.journal, sequence(OBSERVE, OBSERVE))
		helpers.assert_eq({ world.entry.moved, world.logs }, { false, {} })
	end)

	helpers.it("retains the inverse over a changed recovery state", function()
		for _, files in ipairs({ { [SOURCE] = "new", [BACKUP] = "bytes" }, { [BACKUP] = "other" }, {},
			{ [SOURCE] = "bytes", [BACKUP] = "bytes" }, { [SOURCE] = "other" } }) do
			local world = moved()
			world.files = files
			helpers.assert_eq(world.mover.restore(world.entry), false)
			helpers.assert_eq(world.journal, sequence(OBSERVE, OBSERVE, OBSERVE))
			helpers.assert_eq(world.entry.moved, true)
			helpers.assert_eq(world.logs, { ERROR .. "Recovery precondition changed for '" .. SOURCE
				.. "'; inverse retained." })
		end
	end)

	helpers.it("reports a refused inverse and what it left behind", function()
		for _, refusal in ipairs(REFUSALS) do
			for _, act in ipairs({ false, true }) do
				local world = moved()
				world.reply = { value = refusal[1].value, detail = refusal[1].detail, raise = refusal[1].raise, act = act }
				helpers.assert_eq(world.mover.restore(world.entry), false)
				helpers.assert_eq(world.entry.moved, not act)
				helpers.assert_eq(world.logs, { ERROR .. "Recovery move did not commit for '" .. SOURCE
					.. "': " .. refusal[2] })
			end
		end
		local world = moved()
		world.reply = { value = true }
		helpers.assert_eq(world.mover.restore(world.entry), false)
		helpers.assert_eq(world.logs, { ERROR .. "Recovery move did not commit for '" .. SOURCE .. "': true." })
	end)
end)

return true
