--- tests/unit/metrics/engine/keystats/test_keystats_first_start.lua

--- ==============================================================================
--- MODULE: Keystats Start on an Unusual Machine (Linux)
--- DESCRIPTION:
--- A machine without a readable name, a store that does not open, a shared
--- folder that refuses this computer, a part of the driver that cannot load:
--- the collector must still start, say which computer it is, and keep what it
--- can keep.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")
local Consent = require("tests.support.metrics.consent_fixture")

local APP = "editor"
local KEYSTATS, WRITER = "metrics.engine.keystats", "metrics.engine.journal.sqlite_writer"
local LEDGER = "metrics.engine.journal.device_ledger"
local HOSTNAME_FILE = "/proc/sys/kernel/hostname"

--- Runs a body with one member of a module replaced.
local function with(module, name, replacement, body)
	local owner = type(module) == "table" and module or require(module)
	local previous = owner[name]
	owner[name] = replacement
	local ok, failure = pcall(body)
	owner[name] = previous
	if not ok then error(failure, 0) end
end

helpers.describe("keystats names this computer", function()
	--- Starts with a kernel name file holding `line`, or none; returns the name
	--- registered and whether the file was closed.
	local function registered_name(w, line)
		local open, closed, name = io.open, false, nil
		w.on_register = function(_, hostname) name = hostname end
		with(io, "open", function(path, mode)
			if path ~= HOSTNAME_FILE then return open(path, mode) end
			if line == nil then return nil end
			return { read = function() return line ~= "" and line or nil end, close = function() closed = true end }
		end, function() w.kl.init(Home.options()) end)
		return name, closed
	end

	World.it("by the kernel's name, without its spaces", function(w)
		local name, closed = registered_name(w, "my laptop ")
		helpers.assert_eq(name, "mylaptop")
		helpers.assert_eq(closed, true, "the name file is closed")
	end)

	World.it("by a plain name when the kernel gives none", function(w)
		helpers.assert_eq(registered_name(w, ""), "linux")
		helpers.assert_eq(registered_name(w, nil), "linux")
	end)
end)

helpers.describe("keystats keeps its own store when the shared folder refuses this computer", function()
	for label, resolve in pairs({
		["says why"] = function() return "share not mounted" end,
		["fails"] = function() error("share not mounted", 0) end,
	}) do
		World.it("and the folder " .. label, function(w)
			local swept
			with(LEDGER, "resolve", resolve, function()
				with("metrics.engine.left_files", "sweep", function(options) swept = options; return true end, function()
					helpers.assert_eq(w.kl.init(Home.options()), true)
				end)
			end)
			local status = w.kl.ledger_status()
			helpers.assert_eq({ status.available, status.refusal }, { false, "share not mounted" })
			helpers.assert_nil(swept.ledger, "no folder of this computer is known to sweep")
			w.type(APP, "a")
			helpers.assert_eq(w.kl.flush(), true)
		end)
	end

	World.it("sweeps its own folder of the user's metrics when it is known", function(w)
		local swept, device
		w.on_register = function(registered) device = registered end
		with("metrics.engine.left_files", "sweep", function(options) swept = options; return true end, function()
			w.kl.init(Home.options())
		end)
		w.kl.flush()
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(swept.ledger,
			require("settings.engine.paths").config("metrics") .. "/by_device/" .. device)
	end)

	World.it("claims no folder for a store that did not open", function(w)
		local asked = 0
		require(WRITER).open_db = function() return false, "sqlite_unavailable" end
		with(LEDGER, "resolve", function() asked = asked + 1; return "unused" end, function()
			w.kl.init(Home.options())
		end)
		helpers.assert_eq(asked, 0)
	end)
end)

helpers.describe("keystats numbers and separates its runs", function()
	World.it("neither reads nor writes a store before it is started", function(w)
		local restore = helpers.keep_loaded({ KEYSTATS })
		package.loaded[KEYSTATS] = nil
		local ok, failure = pcall(function()
			local unstarted = require(KEYSTATS)
			helpers.assert_eq(unstarted.flush(), false)
			helpers.assert_eq(unstarted.get_dashboard_payload().metrics_manifest_incomplete, true)
		end)
		restore()
		if not ok then error(failure, 0) end
		helpers.assert_eq({ #w.operations, w.reads.manifest, w.reads.range }, { 0, 0, 0 })
	end)

	World.it("counts each start as a new generation", function(w)
		local first = w.kl.get_flush_status().generation
		helpers.assert_eq(first, 1)
		w.kl.init(Home.options())
		helpers.assert_eq(w.kl.get_flush_status().generation, first + 1)
	end)

	World.it("calls nothing committed before the first write", function(w)
		helpers.assert_eq(w.kl.get_flush_status().committed, false)
	end)

	World.it("tells a waiting reader at the next look, but never in the next run", function(w)
		local told = 0
		local function wait_in_a_refused_write()
			w.on_start = function()
				w.on_start = nil
				w.kl.when_flush_settled(function() told = told + 1 end)
			end
			w.mode = "refuse"
			w.type(APP, "a")
			w.kl.flush()
			helpers.assert_eq(told, 0, "the write it waits for is still being asked for")
		end
		wait_in_a_refused_write()
		w.kl.init(Home.options())
		w.kl.pump_flush()
		helpers.assert_eq(told, 0, "the run it asked is over")
		Consent.enable(w.kl)
		wait_in_a_refused_write()
		w.kl.pump_flush()
		helpers.assert_eq(told, 1)
		w.kl.pump_flush()
		helpers.assert_eq(told, 1, "a reader is told once")
	end)
end)

helpers.describe("keystats works without a part that cannot load", function()
	--- Runs a body on a collector loaded while `module` cannot be.
	local function without(module, body)
		local loaded, collector = package.loaded[module], package.loaded[KEYSTATS]
		package.loaded[module], package.loaded[KEYSTATS] = nil, nil
		package.preload[module] = function() error("this part cannot load") end
		local ok, failure = pcall(function()
			local kl = require(KEYSTATS)
			local started = kl.init(Home.options())
			Consent.enable(kl)
			body(kl, started)
		end)
		package.preload[module], package.loaded[module], package.loaded[KEYSTATS] = nil, loaded, collector
		if not ok then error(failure, 0) end
	end

	World.it("types on without the machine's state", function(w)
		without("metrics.engine.system.metrics", function(kl, started)
			helpers.assert_eq(started, true)
			kl.on_keydown("a", w.advance(100), APP)
			helpers.assert_eq(kl.flush(), true)
			helpers.assert_eq(w.texts(), { "a" })
			helpers.assert_eq(kl.unmeasured_kpis(), {})
		end)
	end)

	World.it("writes the history without its reader, and says it cannot be shown", function(w)
		without("metrics.engine.reader.sqlite_reader", function(kl, started)
			helpers.assert_eq(started, true)
			kl.on_keydown("a", w.advance(100), APP)
			helpers.assert_eq(kl.flush(), true)
			helpers.assert_eq(w.texts(), { "a" })
			for _, read in ipairs({ "get_dashboard_payload", "get_range_payload", "get_today_payload",
				"open_hotstring_usage" }) do
				local payload, reason = kl[read]()
				helpers.assert_nil(payload, read)
				helpers.assert_eq(reason, "SQLite projection unavailable", read)
			end
		end)
	end)

	World.it("keeps a summary without the writer of the history", function(w)
		local path = Home.path("logs/keystrokes_" .. os.date("%Y-%m-%d") .. ".json")
		os.remove(path)
		without(WRITER, function(kl, started)
			helpers.assert_eq(started, true, "a missing SQLite blocks nothing")
			helpers.assert_eq(kl.get_privacy_state().storage_blocked, false)
			kl.on_keydown("a", w.advance(100), APP)
			helpers.assert_eq(kl.flush(), false, "a summary is not the history")
			local file = assert(io.open(path, "rb"), "the summary is written")
			file:close()
			helpers.assert_eq(kl.stop(), true)
		end)
	end)
end)
