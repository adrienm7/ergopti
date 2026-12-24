--- _shared/tests/lua/settings_migration/boot_run/companion_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Boot Run Companion Contract
--- DESCRIPTION:
--- The companion files a run imports from and empties afterwards.
--- ==============================================================================

local Fixture = require("tests.lua.settings_migration.boot_run.fixture")
local Engine = require("settings.engine.migration.migrate")

local STAMP = Fixture.STAMP
local SOURCE = Fixture.SOURCE
local registry_of = Fixture.registry_of
local new_path = Fixture.new_path
local sandbox = Fixture.sandbox
local run = Fixture.run





-- ==================================
-- ==================================
-- ======= 1/ Companion Files =======
-- ==================================
-- ==================================

local IMPORT = { { op = "import_companion", file = "keys.toml", section = "s", to_section = "a" } }
local COMPANION = "# mine\n[s]\nk = 1\nn = 2\n[z]\nx = 1\n"
local LEFT = "# mine\n[z]\nx = 1\n"
local STAMPED = "[_meta]\nschema_version = 1\n"

--- A box whose migration imports [s] from keys.toml.
local function importing(companion)
	local box = sandbox(new_path(), STAMPED)
	box.companion = "/virtual/run" .. Fixture.count .. "/keys.toml"
	box.backup = "/virtual/run" .. Fixture.count .. "/keys.pre-v2-" .. STAMP .. ".toml"
	box.files[box.companion] = companion
	box.options.registry = registry_of(IMPORT)
	box.options.companions = { ["keys.toml"] = box.companion }
	return box
end

local function emptying_cases(helpers)
	helpers.it("empties the moved values out of the companion after its own backup", function()
		local box = importing(COMPANION)
		local result = run(box)
		helpers.assert_eq(result.status, "migrated")
		helpers.assert_eq(result.companions, { ["keys.toml"] = { retired = true, detail = box.backup } })
		helpers.assert_eq(box.files[box.path], "[_meta]\nschema_version = 2\n\n[a]\nk = 1\nn = 2\n")
		helpers.assert_eq(box.files[box.backup], COMPANION)
		helpers.assert_eq(box.files[box.companion], LEFT)
		helpers.assert_eq(box.calls[1], { "read", box.path })
		helpers.assert_eq(box.calls[2], { "read", box.companion })
		helpers.assert_eq({ box.calls[6], box.calls[7] }, {
			{ "write", box.backup, COMPANION, "absent" },
			{ "write", box.companion, LEFT, "ok", COMPANION } })
		helpers.assert_eq(#box.calls, 7)
		helpers.assert_eq(box.lines[3], { "success", "config_migrate",
			"Moved 2 value(s) of '" .. box.companion .. "' into the configuration; backup at '" .. box.backup .. "'." })
	end)

	helpers.it("stamps the companion's backup with the time when it is given none", function()
		local box = importing(COMPANION)
		box.options.stamp = nil
		local detail = run(box).companions["keys.toml"].detail
		helpers.assert_true(detail:match("/keys%.pre%-v2%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%.toml$") ~= nil, detail)
	end)

	helpers.it("leaves alone a companion that holds nothing to move", function()
		for _, companion in ipairs({ LEFT, false }) do
			local box = importing(companion or nil)
			helpers.assert_eq(run(box).companions, {})
			helpers.assert_eq(box.files[box.companion], companion or nil)
			helpers.assert_eq(box.files[box.backup], nil)
		end
	end)
end

local function kept_cases(helpers)
	helpers.it("keeps the values, and says so, when the companion cannot be emptied", function()
		local function kept(companion, change, reason)
			local box = importing(companion)
			change(box)
			local result = run(box)
			reason = reason:format(box.backup)
			helpers.assert_eq(result.status, "migrated")
			helpers.assert_eq(result.companions, { ["keys.toml"] = { retired = false, detail = reason } })
			helpers.assert_eq(box.lines[3], { "error", "config_migrate",
				"The values moved into the configuration stay in '" .. box.companion .. "', unread: " .. reason .. "." })
			return box
		end
		local unlined = "[s]\nk = 1\n\"quoted\" = 1\n"
		local box = kept(unlined, function() end, "the moved values cannot be deleted line by line "
			.. "(section [s] holds entries the migration cannot rewrite)")
		helpers.assert_eq(box.files[box.companion], unlined)
		helpers.assert_eq(box.files[box.backup], nil)

		local function after_publish(effect)
			return function(target)
				local publish = target.options.publish
				target.options.publish = function(...) effect(target); return publish(...) end
			end
		end
		local changed = "it changed since the migration read it"
		box = kept(COMPANION, after_publish(function(target) target.files[target.companion] = COMPANION .. "y = 1\n" end), changed)
		helpers.assert_eq(box.files[box.companion], COMPANION .. "y = 1\n")
		kept(COMPANION, after_publish(function(target) target.files[target.companion] = nil end), changed)
		kept(COMPANION, after_publish(function(target)
			target.adapter.read_with_status = function() return COMPANION, "error", "locked" end
		end), changed)

		box = kept(COMPANION, function(target) target.files[target.backup] = "earlier" end,
			"its backup '%s' could not be created: source changed before publication: ok")
		helpers.assert_eq(box.files[box.companion], COMPANION)
		helpers.assert_eq(box.files[box.backup], "earlier")

		box = kept(COMPANION, function(target)
			target.adapter.write_if_unchanged = function(path, text)
				target.files[path] = text .. "#"
				return true
			end
		end, "its backup '%s' does not hold the exact bytes")
		helpers.assert_eq(box.files[box.companion], COMPANION)
		box = kept(COMPANION, function(target)
			target.adapter.write_if_unchanged = function() return true end
		end, "its backup '%s' does not hold the exact bytes")
		helpers.assert_eq(box.files[box.companion], COMPANION)

		box = kept(COMPANION, function(target)
			local write = target.adapter.write_if_unchanged
			target.adapter.write_if_unchanged = function(path, ...)
				if path == target.companion then return false, "locked" end
				return write(path, ...)
			end
		end, "publication failed: locked")
		helpers.assert_eq(box.files[box.companion], COMPANION)
		helpers.assert_eq(box.files[box.backup], COMPANION)
	end)
end

local function context_cases(helpers)
	helpers.it("empties each companion it named, in the order of their names", function()
		local ops = {}
		for _, name in ipairs({ "d", "b", "e", "a", "c" }) do
			ops[#ops + 1] = { op = "import_companion", file = name .. ".toml", section = name, to_section = name }
		end
		local box = sandbox(new_path(), STAMPED)
		local folder, companions, reads, lines = "/virtual/run" .. Fixture.count .. "/", {}, {}, {}
		for _, name in ipairs({ "a", "b", "c", "d", "e" }) do
			companions[name .. ".toml"] = folder .. name .. ".toml"
			box.files[folder .. name .. ".toml"] = "[" .. name .. "]\nk = 1\n"
			reads[#reads + 1] = { "read", folder .. name .. ".toml" }
			lines[#lines + 1] = "Moved 1 value(s) of '" .. folder .. name .. ".toml' into the configuration; backup at '"
				.. folder .. name .. ".pre-v2-" .. STAMP .. ".toml'."
		end
		run(box, { registry = registry_of(ops), companions = companions })
		for index, read in ipairs(reads) do helpers.assert_eq(box.calls[index + 1], read) end
		for index, line in ipairs(lines) do helpers.assert_eq(box.lines[index + 2][3], line) end
	end)

	helpers.it("adds the companions to the driver's own context without changing it", function()
		local box = importing(COMPANION)
		box.options.registry = registry_of({ IMPORT[1],
			{ op = "import_companion", file = "given.toml", section = "g", to_section = "g" },
			{ op = "move_chord_action", section = "a", key = "k", to_section = "slots", action = "copy", conditional_key = "cmd_e",
				disabled_action = "none", platform = "macos" } })
		box.files[box.path] = STAMPED .. "[a]\nk = false\n"
		local context = {
			companions = { ["given.toml"] = { status = "ok", content = "[g]\nv = 1\n" } },
			modifier_chords = { keys = {}, platforms = { macos = { modifiers = {}, shortcut_groups = {} } } },
			assignable_actions = { copy = true, none = true },
		}
		local result = run(box, { context = context })
		helpers.assert_eq(result.status, "migrated")
		helpers.assert_eq(box.files[box.path],
			"[_meta]\nschema_version = 2\n[a]\nn = 2\n\n[g]\nv = 1\n\n[slots]\ncmd_e = \"none\"\n")
		-- A companion handed as text names no file to empty.
		helpers.assert_eq(result.companions, { ["keys.toml"] = { retired = true, detail = box.backup } })
		local names = {}
		for name in pairs(context.companions) do names[#names + 1] = name end
		helpers.assert_eq(names, { "given.toml" })
	end)

	helpers.it("uses the driver's own context when it names no companion", function()
		local box = importing(COMPANION)
		box.options.companions = nil
		local result = run(box, { context = { companions = { ["keys.toml"] = { status = "ok", content = "[s]\nv = 1\n" } } } })
		helpers.assert_eq(box.files[box.path], "[_meta]\nschema_version = 2\n\n[a]\nv = 1\n")
		helpers.assert_eq(result.companions, {})
		box = sandbox(new_path(), SOURCE)
		helpers.assert_eq(run(box, { context = "text" }).companions, {})
		box = importing(COMPANION)
		helpers.assert_eq(run(box, { context = "text" }).status, "migrated")
		box = importing(COMPANION)
		helpers.assert_eq(run(box, { context = { companions = "text" } }).status, "migrated")
	end)
end

local function unread_cases(helpers)
	helpers.it("refuses the migration when a companion is misnamed or unreadable", function()
		local function refused(companions, detail, read)
			local box = importing(COMPANION)
			local original = box.options.read
			Fixture.assert_refused(helpers, box, run(box, { companions = companions, read = read and function(target)
				if target == "/c" then return read() end
				return original(target)
			end or nil }), "failed", detail)
			helpers.assert_eq(box.files[box.path], STAMPED)
		end
		refused("keys.toml", "companions must map bare file names to paths")
		refused(false, "companions must map bare file names to paths")
		for name, path in pairs({ ["a/keys.toml"] = "/c", ["keys"] = "/c", ["keys.toml"] = "", ["other.toml"] = 5, [7] = "/c" }) do
			refused({ [name] = path }, "the companion '" .. tostring(name) .. "' needs a bare file name and a path")
		end
		local named = { ["keys.toml"] = "/c" }
		refused(named, "reading the companion '/c' raised: gone", function() error("gone", 0) end)
		refused(named, "the companion '/c' could not be read (locked)", function() return nil, "error", "locked" end)
		refused(named, "the companion '/c' could not be read (error)", function() return "", "error" end)
		refused(named, "the companion '/c' could not be read (ok)", function() return nil, "ok" end)
	end)

	helpers.it("reads no companion while no migration is due", function()
		local box = importing(COMPANION)
		box.files[box.path] = "[_meta]\nschema_version = 2\n"
		helpers.assert_eq(run(box).status, "current")
		helpers.assert_eq(box.calls, { { "read", box.path } })
		helpers.assert_eq(box.files[box.companion], COMPANION)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("migration run: companion files", function()
		emptying_cases(helpers)
		kept_cases(helpers)
		context_cases(helpers)
		unread_cases(helpers)
	end)
end
