--- tests/unit/metrics/engine/keystats/test_keystats_start_and_midnight.lua

--- ==============================================================================
--- MODULE: Keystats Start Wiring and Day Edges (Linux)
--- DESCRIPTION:
--- What a start connects (vault, cipher choice, device, summary folder) and
--- the narrow cases of a day change and of an exclusion arriving while a part
--- of an interval was already handed over.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local Consent = require("tests.support.metrics.consent_fixture")

local DAY, NEXT_DAY, APP = "2026-03-10", "2026-03-11", "editor"
local TOMORROW = os.time({ year = 2026, month = 3, day = 11, hour = 9 })

--- Runs a body with one member of a module replaced.
local function with(module, name, replacement, body)
	local owner = require(module)
	local previous = owner[name]
	owner[name] = replacement
	local ok, failure = pcall(body)
	owner[name] = previous
	if not ok then error(failure, 0) end
end

--- A store that opens nothing because sqlite3 is absent.
local NO_SQLITE = { writer = { open_db = function() return false, "sqlite_unavailable" end,
	is_available = function() return false end } }

helpers.describe("keystats connects what a start needs", function()
	World.it("opens the vault of the metrics folder and seals once it unlocks", function(w)
		local opened, sealed = {}, 0
		with("metrics.engine.privacy.vault", "keyring", function() return nil end, function()
			with("metrics.engine.privacy.vault", "open", function(folder, cipher, on_state)
				opened[#opened + 1] = { folder = folder, cipher = cipher, on_state = on_state }
			end, function()
				with("metrics.engine.privacy.vault_pass", "request", function() sealed = sealed + 1 end, function()
					w.kl.init(Home.options())
					w.kl.init(Home.options({ metrics_dir = Home.path("elsewhere") }))
					helpers.assert_eq(#opened, 2)
					helpers.assert_eq(opened[1].folder, require("settings.engine.paths").config("metrics"))
					helpers.assert_eq(opened[2].folder, Home.path("elsewhere"))
					helpers.assert_true(opened[1].cipher == require("metrics.engine.privacy.text_cipher"))
					opened[2].on_state("locked")
					helpers.assert_eq(sealed, 0, "a locked vault seals nothing")
					opened[2].on_state("unlocked")
					helpers.assert_eq(sealed, 1)
				end)
			end)
		end)
	end)

	World.it("keeps the vault it already holds", function()
		with("metrics.engine.privacy.vault", "keyring", function() return {} end, function()
			with("metrics.engine.privacy.vault", "open", function() error("opened twice") end, function()
				local logged = {}
				with("core.logger.engine.shim", "error", function(_, message) logged[#logged + 1] = message end, function()
					require("metrics.engine.keystats").init(Home.options())
					helpers.assert_eq(logged, {})
				end)
			end)
		end)
	end)

	World.it("passes the user's choice of never writing in clear to the cipher", function(w)
		local Preferences = require("tests.support.metrics.preferences_fixture")
		local chosen = {}
		with("metrics.engine.privacy.text_cipher", "set_never_clear", function(value) chosen[#chosen + 1] = value end,
			function()
				w.kl.init(Home.options())
				Preferences.with(function() w.kl.init(Home.options()) end,
					{ initial = { ["metrics.never_clear"] = true } })
			end)
		helpers.assert_eq(chosen[#chosen], true)
		helpers.assert_true(chosen[1] ~= true)
	end)

	World.it("lets the transfer service ask the running collector", function(w)
		local ports
		with("metrics.engine.transfer.host", "attach", function(given) ports = given end, function()
			w.kl.init(Home.options())
		end)
		Consent.enable(w.kl)
		helpers.assert_true(ports.vault_opened == w.kl.vault_opened)
		helpers.assert_true(ports.is_vault_sealed == w.kl.is_vault_sealed)
		helpers.assert_eq(ports.is_enabled(), true)
	end)

	World.it("writes the summary in the configuration's log folder when none is named", function(w)
		w.kl.init({ sqlite_path = w.db_path })
		Consent.enable(w.kl)
		w.type(APP, "a")
		local path = require("settings.engine.paths").config("logs") .. "/keystrokes_" .. os.date("%Y-%m-%d") .. ".json"
		os.remove(path)
		w.kl.flush()
		local file = assert(io.open(path, "rb"), "no summary in " .. path)
		file:close()
	end, NO_SQLITE)
end)

helpers.describe("keystats connects what a start needs (2)", function()
	Home.it("names the device after the host when no ledger ever named it", function()
		local file = assert(io.open("/proc/sys/kernel/hostname", "rb"))
		local name = file:read("*l"):gsub("%s+", "")
		file:close()
		with("metrics.engine.journal.device_ledger", "resolve", function() error("no identity") end, function()
			World.run(function(w)
				w.type(APP, "a")
				w.kl.flush()
				helpers.assert_eq(w.device, "linux-" .. name)
			end)
		end)
	end)

	World.it("writes nothing into a database a later start could not admit", function(w)
		w.type(APP, "ab")
		local writer = require("metrics.engine.journal.sqlite_writer")
		local register = writer.register_device
		writer.register_device = function() return false end
		local ok, failure = pcall(function()
			helpers.assert_eq(w.kl.init(Home.options()), false)
			w.kl.flush()
			helpers.assert_eq(#w.operations, 0)
		end)
		writer.register_device = register
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("keystats at a day change", function()
	World.it("writes no empty interval when the day turns at the instant of the focus", function(w)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.on_app_focus(APP, w.now)
		w.set_wall(TOMORROW)
		w.kl.record_shortcut(APP, "caps_word")
		w.kl.flush()
		helpers.assert_eq(#w.raw("switches"), 0)
		helpers.assert_eq(#w.raw("windows"), 0)
		helpers.assert_eq(#w.upserts("title"), 0, "no millisecond is invented for the day that ended")
		helpers.assert_nil(w.app_day(APP, DAY).app_time_ms)
	end)

	World.it("restarts the window's clock at midnight", function(w)
		w.set_wall(os.time({ year = 2026, month = 3, day = 10, hour = 23, min = 59, sec = 50 }))
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.on_app_focus(APP, w.now)
		w.advance(30000)
		w.kl.set_window_title(APP, "b.lua", w.now)
		w.kl.flush()
		local by_day = {}
		for _, args in ipairs(w.upserts("title")) do
			if args[1].title == "a.lua" then by_day[args[1].date] = (by_day[args[1].date] or 0) + args[1].ms end
		end
		helpers.assert_eq(by_day, { [DAY] = 10000, [NEXT_DAY] = 20000 })
		local windows = w.raw("windows")
		helpers.assert_eq({ windows[1].duration_ms, windows[2].duration_ms }, { 10000, 20000 })
	end)
end)

helpers.describe("keystats and an exclusion during a write", function()
	World.it("credits once a part partly written when the pause arrives during the next write", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.advance(5000)
		w.kl.flush()
		w.advance(3000)
		w.on_start = function()
			w.on_start = nil
			w.kl.set_script_paused(true)
		end
		w.kl.flush()
		w.kl.set_script_paused(false)
		w.kl.on_app_focus(APP, w.now)
		w.advance(4000)
		w.kl.flush()
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).app_time_ms, 12000)
	end)

	World.it("never adds the paused time to the application that was in front", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.advance(5000)
		w.kl.flush()
		w.kl.set_script_paused(true)
		w.advance(60000)
		w.kl.set_script_paused(false)
		for _ = 1, 3 do
			w.type("mail", "a")
			w.kl.flush()
		end
		w.kl.on_app_focus(APP, w.now)
		w.advance(1000)
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).app_time_ms, 6000)
	end)
end)


helpers.describe("keystats reports and cleans the ledger folder", function()
	World.it("says why this device has no ledger", function(w)
		with("metrics.engine.journal.device_ledger", "resolve", function() return "no machine identity" end, function()
			w.kl.init(Home.options())
		end)
		helpers.assert_eq(w.kl.ledger_status().available, false)
		helpers.assert_eq(w.kl.ledger_status().refusal, "no machine identity")
	end)

	World.it("removes at start what a killed daemon left in this device's folder", function(w)
		local swept = {}
		with("metrics.engine.journal.device_ledger", "resolve",
			function() return { device_id = "linux-box", os_version = "1", host_signature = "h" } end, function()
			with("metrics.engine.journal.device_ledger", "start", function() end, function()
				with("metrics.engine.left_files", "sweep", function(places) swept[#swept + 1] = places end, function()
					w.kl.init(Home.options())
					w.kl.init(Home.options({ metrics_dir = Home.path("elsewhere") }))
				end)
			end)
		end)
		local configured = require("settings.engine.paths").config("metrics")
		helpers.assert_eq({ swept[1].ledger, swept[2].ledger },
			{ configured .. "/by_device/linux-box", Home.path("elsewhere") .. "/by_device/linux-box" })
		helpers.assert_eq(swept[1].store, w.db_path)
	end)
end)
