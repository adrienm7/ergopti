--- tests/unit/updater/engine/check/test_manager_a_schedule.lua

--- ==============================================================================
--- MODULE: The Automatic Check Schedule (Linux)
--- DESCRIPTION:
--- When the schedule arms, checks, announces and stays silent, and what a
--- stopped or busy updater never does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.updater.engine.check.manager_a_fixture")
local Installer = require("updater.engine.installer")
local TomlWriter = require("core.text.engine.toml_codec.writer")

local with = Fixture.with

--- A standalone install whose clock and timers the test drives; h.checks holds
--- the completion callback of every check the schedule dispatched.
local function scheduled()
	local timer = Fixture.timer()
	local h, m = Fixture.boot({ timer = timer })
	h.timer, h.clock, h.checks = timer, 1000000, {}
	m._now = function() return h.clock end
	h.real_check = m.check_for_updates
	m.check_for_updates = function(_, callback) h.checks[#h.checks + 1] = callback; return true end
	--- Moves past the boot delay, short of what counts as a wake, and evaluates.
	function h.due()
		h.clock = h.clock + m.BOOT_CHECK_DELAY_SEC
		m._evaluate_schedule()
	end
	return h, m
end

local RELEASE = { tag = "v2.0.0" }

local function said_any(h, level)
	for _, line in ipairs(h.lines) do
		if line:sub(1, #level + 1) == level .. " " then return true end
	end
	return false
end

helpers.describe("starting the automatic checks", function()
	helpers.it("(a-start-quiet) starts a healthy install without changing its settings", function()
		local h, m = scheduled()
		helpers.assert_eq(m.start_background_checks(), true)
		helpers.assert_eq(#h.timer.armed, 1)
		helpers.assert_true(not said_any(h, "warn") and not said_any(h, "error"))
		helpers.assert_true(not h.said("cannot replace itself now"))
		helpers.assert_true(not h.said("clock moved behind startup"))
		m._evaluate_schedule()
		helpers.assert_true(not h.said("clock moved behind startup"), "the same second is not behind")
	end)

	helpers.it("(a-start-channel) takes the channel and interval it is given", function()
		local h, m = scheduled()
		local path = os.tmpname()
		os.remove(path)
		m.init({ config_path = path })
		local other = m.get_channel() == "dev" and "main" or "dev"
		m.start_background_checks(other, 1)
		helpers.assert_eq({ m.get_channel(), m.get_check_interval() }, { other, 1 })
		helpers.assert_true(h.timer.armed[#h.timer.armed] ~= nil, "a one-second interval is checked")
		os.remove(path)
	end)

	helpers.it("(a-start-never) arms nothing when checks are off or the build is local", function()
		local h, m = scheduled()
		local path = os.tmpname()
		os.remove(path)
		m.init({ config_path = path })
		m.set_check_interval(0)
		local armed = #h.timer.armed
		helpers.assert_eq(m.start_background_checks(), true)
		helpers.assert_eq(#h.timer.armed, armed)
		helpers.assert_true(h.said("debug Check interval 0 — background checks disabled."))
		m.set_check_interval(86400)
		m.current_version = function() return "local" end
		helpers.assert_eq(m.start_background_checks(), true)
		helpers.assert_eq(#h.timer.armed, armed)
		helpers.assert_true(h.said("debug Local source — background checks disabled."))
		os.remove(path)
	end)
end)

helpers.describe("a stopped schedule", function()
	helpers.it("(a-stop-idle) evaluates nothing before a start or after a stop", function()
		local h, m = scheduled()
		m._evaluate_schedule()
		helpers.assert_eq(#h.timer.armed, 0)
		m.start_background_checks()
		m.stop_background_checks()
		h.due()
		helpers.assert_eq({ #h.timer.armed, #h.checks }, { 1, 0 })
	end)

	helpers.it("(a-stop-once) releases its timer once", function()
		local h, m = scheduled()
		m.start_background_checks()
		m.stop_background_checks()
		m.stop_background_checks()
		helpers.assert_eq(h.timer.cancelled, 1)
	end)

	helpers.it("(a-stop-fired) has no timer to release once it fired for nothing", function()
		local h, m = scheduled()
		local path = os.tmpname()
		os.remove(path)
		m.init({ config_path = path })
		m.start_background_checks()
		m.set_check_interval(0)
		local armed, cancelled = #h.timer.armed, h.timer.cancelled
		h.timer.armed[armed].fire()
		helpers.assert_eq(#h.timer.armed, armed)
		helpers.assert_true(h.said("debug Automatic update checks are off ("))
		m.stop_background_checks()
		helpers.assert_eq(h.timer.cancelled, cancelled)
		os.remove(path)
	end)
end)

helpers.describe("a due check", function()
	helpers.it("(a-due) is dispatched and logged", function()
		local h, m = scheduled()
		m.start_background_checks()
		h.due()
		helpers.assert_eq(#h.checks, 1)
		helpers.assert_true(h.said("info Background update check due ("))
	end)

	helpers.it("(a-due-unreadable) tries again later when the record cannot be read", function()
		local h, m = scheduled()
		h.storage.read_exact = function() return false end
		helpers.assert_eq(m.start_background_checks(), true)
		h.due()
		helpers.assert_eq({ #h.timer.armed, #h.checks, h.timer.armed[2].delay }, { 2, 0, m.TIMING.reevaluate_sec })
	end)

	helpers.it("(a-due-checking) waits while a check is running", function()
		local h, m = scheduled()
		m.start_background_checks()
		h.real_check()
		h.due()
		helpers.assert_eq(#h.checks, 0)
		helpers.assert_true(h.said("the updater is busy (checking)."))
	end)

	helpers.it("(a-due-downloading) waits while an update is downloading", function()
		local h, m = scheduled()
		m._resolve_installation = function() return { kind = "appimage", appimage = "/nowhere/x.AppImage" } end
		m._appimage_flow = { stage = function() return true end, refusal = function() return nil end }
		m.start_background_checks()
		m.download_release({ tag = "v2.0.0", download_url = "https://x/a", checksum_url = "https://x/a.sha256" })
		h.due()
		helpers.assert_eq(#h.checks, 0)
		helpers.assert_true(h.said("the updater is busy (downloading)."))
	end)

	helpers.it("(a-due-installing) waits while an update is being installed", function()
		local h, m = scheduled()
		m.start_background_checks()
		local path = os.tmpname()
		m._test_set_verified_archive(path)
		with(Installer, "install", function()
			h.due()
			return true
		end, function() m.install_update(path) end)
		os.remove(path)
		helpers.assert_eq(#h.checks, 0)
		helpers.assert_true(h.said("the updater is busy (installing)."))
	end)

	helpers.it("(a-due-switching) waits while the channel is being changed", function()
		local h, m = scheduled()
		local path = os.tmpname()
		os.remove(path)
		m.init({ config_path = path })
		m.start_background_checks()
		with(TomlWriter, "batch_write", function() h.due(); return true end, function()
			m.set_channel(m.get_channel() == "dev" and "main" or "dev")
		end)
		helpers.assert_eq(#h.checks, 0)
		helpers.assert_true(h.said("the updater is busy ("))
		os.remove(path)
	end)
end)

helpers.describe("the end of a background check", function()
	local function running(options)
		local h, m = scheduled()
		local path = os.tmpname()
		os.remove(path)
		options = options or {}
		options.config_path = path
		h.announced = {}
		options.on_available = options.on_available or function(release)
			h.announced[#h.announced + 1] = release.tag
			return true
		end
		m.init(options)
		m.start_background_checks()
		h.due()
		os.remove(path)
		return h, m
	end

	helpers.it("(a-end-announce) announces and logs a new release, quietly without a listener", function()
		local h = running()
		h.checks[1](true, RELEASE, nil)
		helpers.assert_eq(h.announced, { "v2.0.0" })
		helpers.assert_true(h.said("info New release available: v2.0.0."))
		helpers.assert_true(not said_any(h, "error"))
	end)

	helpers.it("(a-end-checked) says nothing when the listener of the end worked", function()
		local ended = 0
		local h = running({ on_checked = function() ended = ended + 1 end })
		h.checks[1](false, nil, nil)
		helpers.assert_eq(ended, 1)
		helpers.assert_true(not said_any(h, "error"))
	end)

	helpers.it("(a-end-stopped) announces nothing once the end stopped the schedule", function()
		local h, m
		h, m = running({ on_checked = function() m.stop_background_checks() end })
		h.checks[1](true, RELEASE, nil)
		helpers.assert_eq(h.announced, {})
		helpers.assert_true(not h.said("New release available"))
	end)

	helpers.it("(a-end-unreadable) overwrites no record it can no longer read", function()
		local h, m = running()
		h.storage.read_exact = function() return false end
		local writes, set = 0, h.storage.set
		h.storage.set = function(...) writes = writes + 1; return set(...) end
		local Installation = require("core.lifecycle.engine.installation")
		with(Installation, "is_source_run", function() return true end, function()
			m.init({ config_path = os.tmpname() .. ".absent", on_available = function() return true end })
		end)
		h.checks[1](true, RELEASE, nil)
		helpers.assert_eq(writes, 0)
		helpers.assert_true(not h.said("Background check recorded"))
	end)
end)
