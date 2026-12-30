--- tests/unit/settings/preferences/test_disk_agreement.lua

--- ==============================================================================
--- MODULE: Preferences Disk Agreement
--- DESCRIPTION:
--- The physical-shortcut admission no longer reads config.toml on every key; it
--- asks the preferences owner whether the disk was proved to hold the loaded
--- settings. These cases pin how that proof is granted and revoked, against a
--- real file: load grants it, a watcher change event revokes it until a read on
--- a later run-loop turn finds the same bytes, a changed file keeps it revoked,
--- and an exchanged source is unproved until that read.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Writes exact bytes to a path.
--- @param path string
--- @param content string
local function write(path, content)
	local file = assert(io.open(path, "wb"))
	file:write(content)
	file:close()
end

--- Loads a fresh preferences owner over a real temporary config.toml.
--- @return table preferences, string path
local function fresh()
	local logger = helpers.make_logger_stub()
	local warnings = {}
	logger.warn = function(_, message) warnings[#warnings + 1] = message end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.fs.adapters.file_system"] = nil
	-- The scheduler keeps the hs it was loaded with; this test fires the current stub's timers.
	package.loaded["core.events.timer_scheduler"] = nil
	local path = os.tmpname()
	write(path, "[metrics]\nprivate_filter_enabled = false\n")
	local preferences = helpers.load_with_stubs("settings.engine.preferences.preferences")
	local _, status = preferences.load(path)
	helpers.assert_eq(status, "ok", "the fixture file loads")
	return preferences, path, warnings
end

helpers.describe("preferences disk agreement (physical-key-no-io)", function()
	helpers.it("is proved by load and revoked by a change event until a later read agrees", function()
		local preferences, path = fresh()
		helpers.assert_eq(preferences.capture_disk_agreement_guard(path)(), true, "load read the disk")
		local before = preferences.capture_disk_agreement_guard(path)
		helpers.assert_eq(preferences.note_source_event(path), true)
		helpers.assert_eq(before(), false, "a receipt captured before the event is no longer current")
		helpers.assert_eq(preferences.capture_disk_agreement_guard(path)(), false,
			"no proof until the disk is read again")
		hs.timer.__fire_all()
		helpers.assert_eq(preferences.capture_disk_agreement_guard(path)(), true,
			"the unchanged file is proved again off the keystroke")
		os.remove(path)
	end)

	helpers.it("stays revoked when the file no longer holds the loaded bytes", function()
		local preferences, path, warnings = fresh()
		write(path, "[metrics]\nprivate_filter_enabled = true\n")
		preferences.note_source_event(path)
		hs.timer.__fire_all()
		helpers.assert_eq(preferences.capture_disk_agreement_guard(path)(), false,
			"an external edit keeps physical delivery refused")
		helpers.assert_eq(#warnings, 1, "the scheduled read ran and reported the drift once")
		os.remove(path)
	end)

	helpers.it("leaves an exchanged source unproved until the disk holds it", function()
		local preferences, path = fresh()
		local loaded = preferences.source_snapshot(path)
		local candidate = { status = "ok", content = "[metrics]\nprivate_filter_enabled = false\n# staged\n" }
		helpers.assert_eq(preferences.replace_source(path, loaded, candidate), true)
		helpers.assert_eq(preferences.capture_disk_agreement_guard(path)(), false,
			"a staged source is not on disk yet")
		write(path, candidate.content)
		hs.timer.__fire_all()
		helpers.assert_eq(preferences.capture_disk_agreement_guard(path)(), true,
			"the published bytes are proved by the scheduled read")
		os.remove(path)
	end)

	helpers.it("ignores a path it never loaded", function()
		local preferences = fresh()
		helpers.assert_eq(preferences.note_source_event("/nowhere/config.toml"), false)
		helpers.assert_eq(preferences.capture_disk_agreement_guard("/nowhere/config.toml")(), false)
	end)
end)

return true
