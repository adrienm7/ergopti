--- tests/unit/metrics/engine/privacy/test_released_files_update.lua

--- ==============================================================================
--- MODULE: Update Of Released Metrics Files (Linux)
--- DESCRIPTION:
--- Starts the keystats over copies of the store and the ledger that the released
--- 1.2.0 wrote (_shared/tests/corpus/keystats/released_files): never encrypted,
--- encrypted from the start, and stopped inside its own conversion. The daemon is
--- killed after each step of the update; every text is read back each time, and
--- in the end no clear or former value is left in either file.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_folder = require("tests.support.metrics.vault_folder")
local Released = require("tests.lua.metrics.released_files")
local Json = require("core.text.engine.json")

local SHARED = helpers.driver_root() .. "/../_shared"
local FORMER_MARKER = "ergopti-enc-v1:"
-- Rows of one migration batch here, so that a stop also falls inside a table.
local ROWS_PER_BATCH = 4
-- Starts after which an update that does not end is refused.
local MOST_STARTS = 60
local FIELDS = {
	typing = { "text", "events_json" }, hotstring = { "trigger", "replacement" },
	llm = { "context", "prediction", "deleted_text", "predictions_json" },
}

local function read(path)
	local handle = assert(io.open(path, "rb"), path)
	local bytes = handle:read("*a")
	handle:close()
	return bytes
end

local function write(path, bytes)
	local handle = assert(io.open(path, "wb"), path)
	assert(handle:write(bytes))
	handle:close()
end

--- Runs a shell command; os.execute answers 0 or true, as LuaJIT was built.
local function shell(command)
	local status = os.execute(command)
	assert(status == 0 or status == true, "refused: " .. command)
end

--- Lays the released files of one state out as a daemon of this computer left them.
--- @return string ledger Path of data.sql.
local function lay_out(folder, state, content)
	shell("command -v sqlite3 >/dev/null 2>&1")
	write(folder .. "/dump.sql", "PRAGMA auto_vacuum=0;\nBEGIN;\n" .. Released.read(SHARED, "linux/schema.sql")
		.. Released.read(SHARED, "linux/" .. state .. "/rows.sql") .. "COMMIT;\n")
	shell("sqlite3 '" .. folder .. "/metrics.sqlite' < '" .. folder .. "/dump.sql'")
	os.remove(folder .. "/dump.sql")
	-- The folder is this computer's when its device.json carries the machine id
	local device = Json.decode(Released.read(SHARED, "linux/" .. state .. "/identity.txt"))
	local machine = io.open("/etc/machine-id", "rb") or assert(io.open("/var/lib/dbus/machine-id", "rb"))
	device.host_signature = machine:read("*l")
	machine:close()
	local own = folder .. "/metrics/by_device/" .. device.device_id
	shell("mkdir -p '" .. own .. "'")
	write(own .. "/device.json", Json.encode(device))
	write(own .. "/data.sql", Released.read(SHARED, "linux/" .. state .. "/ledger.sql"))
	write(folder .. "/former-id", content.machine_id .. "\n")
	return own .. "/data.sql", device.device_id
end

--- Reads the stored rows of every family, one query per column.
local function stored_rows(writer)
	local rows = {}
	for kind, fields in pairs(FIELDS) do
		rows[kind] = {}
		for _, field in ipairs(fields) do
			local values = writer.query_rows("SELECT hex(" .. field .. ") FROM events_" .. kind .. " ORDER BY id;")
			for index, hex in ipairs(values) do
				rows[kind][index] = rows[kind][index] or {}
				rows[kind][index][field] = (hex:gsub("%x%x", function(pair) return string.char(tonumber(pair, 16)) end))
			end
		end
	end
	return rows
end

--- Runs `steps` turns of the daemon's loop, or until the ledger is sealed.
--- @return boolean finished
local function run(keystats, steps)
	for _ = 1, steps do
		if keystats.is_vault_sealed() then return true end
		keystats.pump_migration()
		keystats.pump_ledger()
		require("luv").run("once")
	end
	return keystats.is_vault_sealed()
end

--- Every file of the folder, those a stopped update leaves beside the real ones included.
local function files_of(folder)
	local pipe = assert(io.popen("find '" .. folder .. "' -type f"))
	local paths = {}
	for path in pipe:lines() do paths[#paths + 1] = path end
	pipe:close()
	return paths
end

--- Starts the daemon over the released files, its statistics on.
local function start_update(start, folder, never_clear)
	local keystats, writer = start(nil, function(cipher)
		cipher._set_machine_id_path(folder .. "/former-id")
		local set = cipher.set_never_clear
		-- The preference the update sets, without the user's configuration file
		cipher.set_never_clear = function() set(never_clear) end
	end)
	require("metrics.engine.transfer.host").attach({ vault_opened = keystats.vault_opened,
		is_vault_sealed = keystats.is_vault_sealed, is_enabled = function() return true end })
	return keystats, writer
end

--- The keys typed, whose JSON no other family holds, are readable in no file.
local function assert_never_clear(folder, content, where)
	for _, path in ipairs(files_of(folder)) do
		local bytes = read(path)
		for index, text in ipairs(content.texts) do
			local keys = '[["' .. text:match("^[^\n'\"]+")
			helpers.assert_nil(bytes:find(keys, 1, true), where .. ": typed text " .. index .. " is in clear in " .. path)
		end
	end
end

local function update_of(state)
	local content = Released.content(SHARED)
	with_folder(function(start, folder)
		local ledger, device = lay_out(folder, state, content)
		require("platform.system.notifier").send = function() return true end
		local starts, finished, keystats, writer = 0, false, nil, nil
		repeat
			starts = starts + 1
			assert(starts <= MOST_STARTS, "the update never ends")
			keystats, writer = start_update(start, folder, state ~= "clear")
			helpers.assert_eq(keystats.ledger_status().device_id, device, "the folder stays this computer's")
			require("metrics.engine.privacy.text_migration_core").DEFAULT_BATCH_SIZE = ROWS_PER_BATCH
			-- One more turn at each start: a stop falls after every step
			finished = run(keystats, starts)
			Released.check(content, #content.texts, stored_rows(writer),
				require("metrics.engine.privacy.text_cipher").decrypt, state .. ", stop " .. starts)
			-- What was sealed never goes back in clear, not even in a stage or a journal
			if state == "v1" then assert_never_clear(folder, content, state .. ", stop " .. starts) end
		until finished
		helpers.assert_true(starts > 3, state .. ": the update is cut into steps")
		for _, path in ipairs({ ledger, folder .. "/metrics.sqlite" }) do
			local bytes = read(path)
			for index, text in ipairs(content.texts) do
				helpers.assert_nil(bytes:find(text:match("[^\n']+$"), 1, true), state .. ": text " .. index .. " is left in clear in " .. path)
			end
			helpers.assert_nil(bytes:find("'" .. FORMER_MARKER, 1, true), "no former value is left in " .. path)
		end
		local _, statements = read(ledger):gsub("INSERT OR IGNORE INTO events_", "")
		helpers.assert_eq(statements, 3 * #content.texts, "the ledger holds every row once")
	end)
end

helpers.describe("update of the released metrics files (Linux)", function()
	for _, state in ipairs(Released.content(SHARED).states) do
		helpers.it("(vault-released) seals the files of 1.2.0 through a stop after every step: " .. state, function() update_of(state) end)
	end

	helpers.it("(never-clear) a computer without a key store goes on under the former encryption, then seals it all", function()
		local content = Released.content(SHARED)
		with_folder(function(start, folder, _, store)
			local ledger, device = lay_out(folder, "v1", content)
			require("platform.system.notifier").send = function() return true end
			store().lock = "locked"
			local keystats, writer = start_update(start, folder, true)
			local added = "tapé sans trousseau"
			assert(writer.insert_typing_events(device, { { text = added, events_json = '[["' .. added .. '",0,{}]]', app = "editor" } }))
			run(keystats, 40)
			helpers.assert_eq(keystats.is_vault_sealed(), false)
			local stored = stored_rows(writer).typing
			helpers.assert_eq(#stored, #content.texts + 1, "the statistics go on")
			helpers.assert_true(stored[#stored].text:sub(1, #FORMER_MARKER) == FORMER_MARKER)
			for _, path in ipairs(files_of(folder)) do
				helpers.assert_nil(read(path):find(added, 1, true), "the new text is in clear in " .. path)
			end
			assert_never_clear(folder, content, "without a key store")
			local rows = require("tests.lua.metrics.open_vault").notices(require("metrics.engine.transfer.host"))
			helpers.assert_eq(rows, { "former" }, "the menu says so")
			store().lock = "unlocked"
			keystats, writer = start_update(start, folder, true)
			helpers.assert_true(run(keystats, 200))
			stored = stored_rows(writer).typing
			helpers.assert_eq(require("metrics.engine.privacy.text_cipher").decrypt(stored[#stored].text), added)
			helpers.assert_nil(read(ledger):find("'" .. FORMER_MARKER, 1, true), "nothing is left under the former key")
		end)
	end)
end)
