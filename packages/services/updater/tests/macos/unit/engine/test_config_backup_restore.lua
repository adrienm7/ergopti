--- tests/unit/updater/engine/test_config_backup_restore.lua

--- ==============================================================================
--- MODULE: Configuration Backup And Restore Failures (macOS)
--- DESCRIPTION:
--- A whole backup and restore through the macOS binding, and each way the disk
--- or hs.settings can fail on the way: no backup is reported that is not
--- complete, no file is overwritten without its replaced bytes being saved, and
--- a restore that stops halfway says so and names where they are.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.config_backup_world")

local CONFIG, HOTSTRINGS = "/cfg/config.toml", "/cfg/hotstrings/personal.toml"

local function options()
	return { files = { [CONFIG] = "first", [HOTSTRINGS] = "words" },
		store = { llm_api_state_v1 = { version = 1, active_id = "a" } } }
end

--- Makes a backup, then changes everything it holds.
local function backed_up_then_changed(body)
	World.with(options(), function(Backup, world)
		local owner = assert(Backup.owner())
		local record = assert(owner.create("pre_install", { tag = "v1.0.0", from_version = "0.9.0" }))
		world.files[CONFIG], world.files[HOTSTRINGS] = "second", "new words"
		world.store.llm_api_state_v1 = { version = 1, active_id = "b" }
		body(owner, record, world)
	end)
end

--- The manifests of the pre-install backups on the disk.
local function manifests(world)
	local found = 0
	for path in pairs(world.files) do
		if path:match("^/cfg/backups/pre%-install[^/]*/backup%.json$") then found = found + 1 end
	end
	return found
end

local function tells_once(Backup)
	local told = {}
	package.loaded["core.ui.engine.notifications"] = { notify = function(title, body, kind) told[#told + 1] = { title, body or "-", kind }; return true end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
	Backup.tell_undone()
	Backup.tell_undone()
	helpers.assert_eq(told, { { "<dialog.backup.restore_undone>", "-", "warning" } })
end

helpers.describe("macOS configuration backup and restore (mac-backup-restore)", function()
	helpers.it("saves every file and the API entries, and puts them all back", function()
		backed_up_then_changed(function(owner, record, world)
			helpers.assert_eq(owner.latest("pre_install").id, record.id)
			helpers.assert_eq(#record.files, 3)
			helpers.assert_eq(manifests(world), 1)
			local restored, reason, pre = owner.restore(record.id)
			helpers.assert_eq({ restored, reason }, { true })
			helpers.assert_eq(world.files[CONFIG], "first")
			helpers.assert_eq(world.files[HOTSTRINGS], "words")
			helpers.assert_eq(world.store.llm_api_state_v1.active_id, "a")
			helpers.assert_eq(world.files[pre.path .. "/config/config.toml"], "second")
			helpers.assert_eq(world.files[pre.path .. "/config/hotstrings/personal.toml"], "new words")
		end)
	end)

	helpers.it("saves a configuration that never stored API entries", function()
		World.with({ files = { [CONFIG] = "first" } }, function(Backup)
			local record = assert(assert(Backup.owner()).create("pre_install"))
			helpers.assert_eq(record.files, { { root = "config", path = "config.toml" } })
		end)
	end)

	local refusals = {
		{ "a file it cannot read", "read", CONFIG, "cannot read " .. CONFIG .. ": denied" },
		{ "a folder it cannot list", "entries", "/cfg/hotstrings", "cannot list /cfg/hotstrings: denied" },
		{ "a backup folder it cannot create", "ensure_dir", "/cfg/backups", "cannot create /cfg/backups" },
		{ "API entries it cannot read", "settings_read", "llm_api_state_v1",
			"cannot read api_entries: the API entries could not be read from hs.settings" },
	}
	for _, case in ipairs(refusals) do
		helpers.it("publishes no backup over " .. case[1], function()
			World.with(options(), function(Backup, world)
				world.fail[case[2]] = function(path) if path == case[3] then return "denied" end end
				helpers.assert_eq({ assert(Backup.owner()).create("pre_install") }, { nil, case[4] })
				helpers.assert_eq(manifests(world), 0)
			end)
		end)
	end

	helpers.it("publishes no backup when a copy cannot be written", function()
		World.with(options(), function(Backup, world)
			world.fail.create = function(path) if path:find("personal.toml", 1, true) then return "disk full" end end
			local record, reason = assert(Backup.owner()).create("pre_install")
			helpers.assert_nil(record)
			helpers.assert_contains(reason, "cannot write /cfg/backups/")
			helpers.assert_eq(manifests(world), 0)
		end)
	end)
end)

helpers.describe("macOS configuration restore failures (mac-backup-restore-failures)", function()
	helpers.it("restores nothing when the current configuration cannot be saved first", function()
		backed_up_then_changed(function(owner, record, world)
			world.fail.read = function(path) if path == CONFIG then return "denied" end end
			helpers.assert_eq({ owner.restore(record.id) }, { false, "backup" })
			helpers.assert_eq(#world.writes, 0)
			helpers.assert_eq(world.files[HOTSTRINGS], "new words")
			helpers.assert_eq(world.store.llm_api_state_v1.active_id, "b")
		end)
	end)

	local halfway = {
		{ "a file write is refused", "write", HOTSTRINGS },
		{ "hs.settings refuses the API entries", "settings_set", "llm_api_state_v1" },
	}
	for _, case in ipairs(halfway) do
		helpers.it("undoes a restore it cannot finish and keeps the replaced bytes when " .. case[1], function()
			backed_up_then_changed(function(owner, record, world)
				world.fail[case[2]] = function(path) if path == case[3] then return "refused" end end
				local restored, reason, pre = owner.restore(record.id)
				helpers.assert_eq({ restored, reason }, { false, "write" })
				helpers.assert_eq({ world.files[CONFIG], world.files[HOTSTRINGS], world.store.llm_api_state_v1.active_id },
					{ "second", "new words", "b" }, "nothing is half restored")
				helpers.assert_eq(world.files[pre.path .. "/config/config.toml"], "second")
				helpers.assert_eq(world.files[pre.path .. "/config/hotstrings/personal.toml"], "new words")
				helpers.assert_true(world.files[pre.path .. "/api_entries/api_entries.json"] ~= nil)
			end)
		end)
	end

	helpers.it("undoes at the start a restore the power cut (config-cut)", function()
		World.with({ files = { [CONFIG] = "first" }, store = { llm_api_state_v1 = { version = 1, active_id = "a" } } }, function(Backup, world)
			local owner = assert(Backup.owner())
			local record = assert(owner.create("pre_install", {}))
			world.files[CONFIG], world.store.llm_api_state_v1 = "second", nil
			world.fail.remove = function() error("power cut", 0) end
			helpers.assert_eq(pcall(owner.restore, record.id), false)
			world.fail.remove = nil
			helpers.assert_eq(world.files[CONFIG], "first")
			Backup.recover()
			helpers.assert_eq({ world.files[CONFIG], world.store.llm_api_state_v1 }, { "second" })
			world.files[CONFIG] = "third"
			Backup.recover()
			helpers.assert_eq(world.files[CONFIG], "third")
			tells_once(Backup)
		end)
	end)

	helpers.it("finds nothing to undo on a new Mac, and logs nothing (config-cut-new-mac)", function()
		World.with({ files = {}, store = {} }, function(Backup, world)
			for _, folder in ipairs({ false, "/cfg" }) do
				if folder then world.mkdir(folder) end
				Backup.recover()
				helpers.assert_eq(world.lines, {}, "no folder of backups is no error")
			end
		end)
	end)

	helpers.it("leaves a file that turned unreadable after it was saved", function()
		backed_up_then_changed(function(owner, record, world)
			local saved = false
			world.fail.create = function(path)
				if path:find("pre-restore", 1, true) and path:find("backup.json", 1, true) then saved = true end
			end
			world.fail.read = function(path) if saved and path == CONFIG then return "denied" end end
			local restored, reason = owner.restore(record.id)
			helpers.assert_eq({ restored, reason }, { false, "write" })
			helpers.assert_eq(world.files[CONFIG], "second")
		end)
	end)
end)

helpers.describe("macOS configuration code (config-code-here)", function()
	helpers.it("knows what a Mac runs (config-code-here)", function()
		World.with({ files = {}, store = {} }, function(Backup, world)
			local owner = assert(Backup.owner())
			world.mkdir("/work")
			world.files["/work/a.ahk"] = "Windows alone runs it"
			helpers.assert_eq(owner.holds_code("/work"), { code = false, elsewhere = { "windows" }, launchers = 0 })
			world.files["/work/a.lua"] = "a Mac runs it (config-code-here)"
			helpers.assert_eq(owner.holds_code("/work"), { code = true, elsewhere = { "windows" }, launchers = 0 })
		end)
	end)
end)
