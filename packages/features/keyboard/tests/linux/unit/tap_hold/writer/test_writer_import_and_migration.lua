--- tests/unit/keyboard/tap_hold/writer/test_writer_import_and_migration.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Import And Migration Say And Leave (Linux)
--- DESCRIPTION:
--- The first-run import and the migration at boot replace a file of the user's:
--- each says every step it took, answers the exact reason of a refusal, and a
--- refusal leaves the file byte for byte as it was, with no backup beside it.
--- ==============================================================================

local helpers = require("tests.helpers")

local Loader = require("tap_hold.engine.loader")
local TomlCodec = require("core.text.engine.toml_codec")
local TomlWriter = require("core.text.engine.toml_codec.writer")
local RegularWriter = require("core.fs.engine.regular_file_writer")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")
local read, write = Fixture.read, Fixture.write
local Session = require("tests.unit.keyboard.tap_hold.writer.session")
local session, logged, replaced = Session.session, Session.logged, Session.replaced

local PRESET = Loader.preset_keys(require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml"))

local NEWER = "[_meta]\nschema_version = 9999\n"

--- Runs `body` with no file whose name holds `part` able to open for writing.
local function closed_to(part, body)
	local open = RegularWriter.open
	replaced(RegularWriter, "open", function(path, mode)
		if path:find(part, 1, true) then return nil, "full" end
		return open(path, mode)
	end, body)
end

--- The names in the folder of a session, sorted.
local function folder(state)
	local listed, names = assert(io.popen('ls -A "' .. state.dir .. '"')), {}
	for name in listed:lines() do names[#names + 1] = name end
	listed:close()
	return names
end

local function import_success_cases()
	helpers.it("says what it imported, how many keys and where the backup is", function()
		session(function(writer, path, state)
			helpers.assert_eq({ writer.import_recommended(path, { "tab", "caps_lock" }, PRESET, state.config) }, { true })
			helpers.assert_eq(logged(state), {
				"start Importing 2 recommended tap-hold key(s) into '" .. path .. "'…",
				"success Imported 2 recommended tap-hold key(s) into '" .. path .. "' (backup: none, the file is new).",
			})
			local before = read(path)
			local imported, err, backup = writer.import_recommended(path, { "left_alt" }, PRESET, state.config)
			helpers.assert_eq({ imported, err, read(backup) }, { true, nil, before })
			helpers.assert_eq(logged(state)[2], "success Imported 1 recommended tap-hold key(s) into '" .. path
				.. "' (backup: " .. backup .. ").")
			helpers.assert_true(backup:find(path .. ".tap_holds-", 1, true) == 1 and backup:sub(-6) == "-1.bak", backup)
			local _, _, second = writer.import_recommended(path, { "tab" }, PRESET, state.config)
			helpers.assert_eq(second:sub(-6), "-2.bak")
			helpers.assert_eq(state.reloads, 0)
		end)
	end)

	helpers.it("writes the recommendation alone over a key already at it, and switches the config beside the file", function()
		session(function(writer, path, state)
			local tab, lines = { note = "mine" }, { "[tap_hold.keys.tab]", "enabled = true", 'note = "mine"' }
			for field, value in pairs(PRESET.tab) do
				tab[field] = value
				lines[#lines + 1] = field .. ' = "' .. value .. '"'
			end
			write(path, table.concat(lines, "\n") .. "\n")
			helpers.assert_eq(writer.import_recommended(path, { "tab" }, PRESET), true)
			helpers.assert_eq(TomlCodec.decode(read(path)).tap_hold.keys.tab, tab)
			helpers.assert_eq(TomlCodec.decode(read(state.config)).tap_holds, { enabled = true })
		end)
	end)

	helpers.it("imports over a key whose only delay was an earlier build's", function()
		session(function(writer, path, state)
			write(path, "[tap_hold.keys.caps_lock]\ntime_activation_seconds = 0.35\n")
			helpers.assert_eq((writer.import_recommended(path, { "caps_lock" }, PRESET, state.config)), true)
			helpers.assert_eq(TomlCodec.decode(read(path)).tap_hold.keys.caps_lock, PRESET.caps_lock)
		end)
	end)
end

--- Imports `ids` and holds the answer and the last line logged to the refusal
--- given, the file and its folder to what they were.
local function refused_import(writer, path, state, ids, reason, line)
	local text, names = read(path), folder(state)
	local answer = { writer.import_recommended(path, ids, PRESET, state.config) }
	helpers.assert_eq(answer, { false, reason })
	local said = logged(state)
	helpers.assert_eq({ #said, said[2] }, { 2, "error " .. line })
	helpers.assert_eq({ read(path), folder(state) }, { text, names })
end

local function import_refusal_cases()
	helpers.it("answers and logs why it refused, and leaves the folder as it was", function()
		session(function(writer, path, state)
			write(path, "= = =\n")
			refused_import(writer, path, state, { "tab" }, "'" .. path .. "' is malformed",
				"'" .. path .. "' is malformed — the import is refused rather than overwrite it.")
			write(path, "tap_hold = 3\n")
			local reason = "tap_hold is not a table; repair the stored entry before changing it"
			local answer = { writer.import_recommended(path, { "tab" }, PRESET, state.config) }
			helpers.assert_true(answer[1] == false and answer[2]:find(reason, 1, true) ~= nil, tostring(answer[2]))
			helpers.assert_eq(logged(state)[2], "error Tap-hold import into '" .. path .. "' refused: " .. answer[2] .. ".")
			write(path, NEWER)
			reason = "the file was saved by a newer build (schema v9999); update before changing it"
			refused_import(writer, path, state, { "tab" }, reason, "Tap-hold import into '" .. path .. "' refused: " .. reason .. ".")
			write(path, '[tap_hold.keys.tab]\ntap_action = "cut"\n')
			refused_import(writer, path, state, { "caps_lock", "tab" }, "'tab' holds the user's own setting",
				"Tap-hold key 'tab' of '" .. path .. "' holds the user's own setting — the import is refused.")
			closed_to(".bak", function()
				refused_import(writer, path, state, { "caps_lock" }, "'" .. path .. "' could not be backed up",
					"'" .. path .. "' could not be backed up — the import is refused.")
			end)
		end)
	end)

	helpers.it("answers which of its two files could not be written", function()
		session(function(writer, path, state)
			closed_to("tap_hold.toml", function()
				refused_import(writer, path, state, { "tab" }, "'" .. path .. "' could not be written",
					"Cannot write '" .. path .. ".tmp' (full) — the change was not saved.")
			end)
			replaced(TomlWriter, "batch_write", function() return false, "locked" end, function()
				helpers.assert_eq({ writer.import_recommended(path, { "tab" }, PRESET, state.config) },
					{ false, "'" .. state.config .. "' could not be written" })
			end)
			helpers.assert_eq(logged(state)[2], "error The tap-hold keys were imported into '" .. path .. "' but '"
				.. state.config .. "' could not switch them on: locked.")
		end)
	end)

	helpers.it("imports nothing over a file that moved while it was read", function()
		session(function(writer, path, state)
			write(path, "[tap_hold]\n")
			local open = RegularWriter.open
			replaced(RegularWriter, "open", function(target, mode)
				if target == path .. ".tmp" then write(path, "[tap_hold]\nfuture = 1\n") end
				return open(target, mode)
			end, function()
				helpers.assert_eq({ writer.import_recommended(path, { "tab" }, PRESET, state.config) },
					{ false, "'" .. path .. "' could not be written" })
			end)
			helpers.assert_eq(read(path), "[tap_hold]\nfuture = 1\n")
			os.remove(path)
			replaced(RegularWriter, "open", function(target, mode)
				if target == path .. ".tmp" then write(path, "") end
				return open(target, mode)
			end, function() helpers.assert_eq((writer.import_recommended(path, { "tab" }, PRESET, state.config)), false) end)
			helpers.assert_eq(read(path), "", "a file that appeared meanwhile is kept, even empty")
		end)
	end)
end

--- A staging or backup handle whose parts answer what `parts` says, and what
--- was done to it in `seen`.
local function handle(parts, seen)
	return function()
		local function part(name)
			if parts[name] == false then return nil end
			return function(self, ...)
				seen[#seen + 1] = name
				if parts[name] then return parts[name](self, ...) end
				return true
			end
		end
		return { write = part("write"), close = part("close") }, nil, nil, part("remove"), part("image")
	end
end

local function backup_cases()
	helpers.it("removes a backup it could not complete, and trusts none it does not own", function()
		session(function(writer, path, state)
			write(path, "[tap_hold]\n")
			local function broken() error("torn") end
			for _, case in ipairs({
				{ { image = false }, { "close", "remove" } }, { { remove = false }, { "close" } },
				{ { write = broken }, { "write", "close", "remove" } },
				{ { write = function() return nil end }, { "write", "close", "remove" } },
				{ { close = broken }, { "write", "close", "remove" } },
				{ { close = function() return false end }, { "write", "close", "remove" } },
				{ { image = broken }, { "write", "close", "image" } },
				{ { image = function() return false end }, { "write", "close", "image" } },
			}) do
				local seen = {}
				replaced(RegularWriter, "open", handle(case[1], seen), function()
					helpers.assert_eq({ writer.migrate_file(path) }, { "failed", "'" .. path .. "' could not be backed up" })
				end)
				helpers.assert_eq(seen, case[2])
			end
			helpers.assert_eq({ read(path), folder(state) }, { "[tap_hold]\n", { "tap_hold.toml" } })
			logged(state)
		end)
	end)
end

local function migration_cases()
	helpers.it("says where a file it need not migrate stands", function()
		session(function(writer, path, state)
			local checking = "start Checking the tap-hold file version of '" .. path .. "'…"
			helpers.assert_eq({ writer.migrate_file(path) }, { "absent" })
			helpers.assert_eq(logged(state), { checking, "success No tap-hold file at '" .. path .. "' yet; nothing to migrate." })
			write(path, "# old\n")
			local status, backup = writer.migrate_file(path)
			helpers.assert_eq({ status, read(backup) }, { "migrated", "# old\n" })
			helpers.assert_eq(logged(state), { checking, "success Migrated '" .. path .. "' from schema v0 to v1; backup at '"
				.. backup .. "'." })
			local before = read(path)
			helpers.assert_eq({ writer.migrate_file(path) }, { "current" })
			helpers.assert_eq(logged(state), { checking, "success '" .. path .. "' is at schema v1; nothing to migrate." })
			helpers.assert_eq({ read(path), #folder(state) }, { before, 2 })
		end)
	end)

	helpers.it("says why it left a file as it was, with no backup beside it", function()
		session(function(writer, path, state)
			local function refused(text, answer, line)
				write(path, text)
				helpers.assert_eq({ writer.migrate_file(path) }, answer)
				helpers.assert_eq(logged(state)[2], "error " .. line)
				helpers.assert_eq({ read(path), folder(state) }, { text, { "tap_hold.toml" } })
			end
			refused("= = =\n", { "failed", "malformed" }, "'" .. path .. "' is malformed — left untouched, not migrated.")
			refused(NEWER, { "newer", "9999" },
				"'" .. path .. "' cannot be migrated (newer: 9999) — left untouched and never written.")
			refused("_meta = 3\n", { "invalid", "[_meta] is not a table" },
				"'" .. path .. "' cannot be migrated (invalid: [_meta] is not a table) — left untouched and never written.")
			local detail = "independent record operations do not read back as their candidate model"
			refused("_meta = {}\n", { "failed", detail },
				"'" .. path .. "' cannot be edited in place (" .. detail .. ") — left untouched and never written.")
			closed_to(".bak", function()
				refused("# old\n", { "failed", "'" .. path .. "' could not be backed up" },
					"'" .. path .. "' could not be backed up — not migrated.")
			end)
		end)
	end)

	helpers.it("publishes no migrated file over one that moved meanwhile", function()
		session(function(writer, path, state)
			write(path, "# old\n")
			local open = RegularWriter.open
			replaced(RegularWriter, "open", function(target, mode)
				if target:find(".bak", 1, true) then write(path, "# newer words\n") end
				return open(target, mode)
			end, function()
				helpers.assert_eq({ writer.migrate_file(path) }, { "failed", "'" .. path .. "' could not be written" })
			end)
			local said = logged(state)[2]
			helpers.assert_true(said:find("error '" .. path .. "' could not be published (", 1, true) == 1
				and said:find(") — not migrated.", 1, true) ~= nil and not said:find("(nil)", 1, true), said)
			helpers.assert_eq(read(path), "# newer words\n")
		end)
	end)

	helpers.it("blames the caller that names no file", function()
		session(function(writer)
			local call = assert(loadstring("return function(migrate, path) migrate(path) end", "=caller"))()
			for _, path in ipairs({ "", 3 }) do
				local ok, err = pcall(call, writer.migrate_file, path)
				helpers.assert_eq({ ok, err }, { false, "caller:1: tap-hold migration requires a path" })
			end
		end)
	end)
end

helpers.describe("tap-hold import: what it did (writer-import)", import_success_cases)
helpers.describe("tap-hold import: what it refused (writer-import)", import_refusal_cases)
helpers.describe("tap-hold backup: complete or gone (writer-import)", backup_cases)
helpers.describe("tap-hold migration: what it did (writer-import)", migration_cases)
