--- tests/unit/metrics/engine/capture_engine/test_browser_window_watchers.lua

--- ==============================================================================
--- MODULE: Browser Window Watchers and Engine Construction
--- DESCRIPTION:
--- Without these, a private window opened inside a browser already in front goes
--- unnoticed and what is typed there is stored, watchers of closed windows pile
--- up, or an engine that could not take its owners loads as if it had.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.engine.engine_ports_world")
local Provenance = require("tests.support.metrics.provenance_fixture")

local BROWSERS = { "Safari", "Google Chrome", "Firefox", "Microsoft Edge", "Brave Browser", "Arc", "Opera",
	"Vivaldi" }

--- A browser whose watchers are kept: every watcher made, its events and its stops.
local function browser(pid)
	local made = { window_id = 1, pid = pid }
	local function watcher(kind, callback)
		local handle = { kind = kind, fire = callback, stops = 0 }
		function handle.start(_, events) handle.events = events; return made.refuse_start ~= kind end
		function handle.stop() handle.stops = handle.stops + 1; return made.refuse_stop ~= kind end
		made[#made + 1] = handle
		return handle
	end
	made.app = { pid = function() return made.pid end,
		newWatcher = function(_, callback)
			if made.refuse == "window" then return nil end
			return watcher("window", callback)
		end }
	made.window = function()
		return { application = function() return made.app end, id = function() return made.window_id end,
			newWatcher = function(_, callback)
				if made.refuse == "title" then return nil end
				return watcher("title", callback)
			end }
	end
	return made
end

--- Runs a started engine that counts the private-window checks.
local function it(name, scenario)
	helpers.it(name, function()
		World.run(function(w)
			w.start()
			w.checks = 0
			w.tracker.update_private_status = function() w.checks = w.checks + 1 end
			scenario(w)
		end)
	end)
end

--- Brings a browser to the front.
local function activate(w, name, made)
	w.hs.window.focusedWindow = made.window
	w.activate(name, made.app)
end

--- Kinds and stops of every watcher made, in order.
local function describe(made)
	local out = {}
	for index, handle in ipairs(made) do out[index] = handle.kind .. " " .. handle.stops end
	return out
end

helpers.describe("browser watchers: private windows", function()
	it("watches every known browser, and no other application", function(w)
		for index, name in ipairs(BROWSERS) do
			local made = browser(index)
			activate(w, name, made)
			helpers.assert_eq(describe(made), { "window 0", "title 0" }, name)
		end
		local other = browser(99)
		activate(w, "Notes", other)
		helpers.assert_eq(describe(other), {})
	end)

	it("checks again on a new title and on a new window, until the browser is left", function(w)
		local made = browser(7)
		activate(w, "Safari", made)
		made[2].fire()
		helpers.assert_eq(w.checks, 1, "a new title")
		made.window_id = 2
		made[1].fire()
		helpers.assert_eq(w.checks, 2, "a new window")
		helpers.assert_eq(describe(made), { "window 0", "title 1", "title 0" })
		made[2].fire()
		helpers.assert_eq(w.checks, 2, "the window left behind")
		made[1].fire()
		helpers.assert_eq({ w.checks, #made }, { 3, 3 }, "the same window keeps its watcher")
		activate(w, "Notes", browser(99))
		helpers.assert_eq(describe(made), { "window 1", "title 1", "title 1" })
		made[1].fire()
		made[3].fire()
		helpers.assert_eq(w.checks, 3, "nothing is checked once it is left")
	end)

	it("follows the browser that restarted, not the one that quit", function(w)
		local first, second = browser(7), browser(8)
		activate(w, "Safari", first)
		activate(w, "Safari", first)
		helpers.assert_eq(describe(first), { "window 0", "title 0" }, "coming back makes nothing new")
		first.window_id = 2
		activate(w, "Safari", first)
		helpers.assert_eq(describe(first), { "window 0", "title 1", "title 0" }, "coming back to another window")
		activate(w, "Safari", second)
		helpers.assert_eq({ describe(first), describe(second) },
			{ { "window 1", "title 1", "title 1" }, { "window 0", "title 0" } })
	end)

	it("stops watching a title when the browser has no window in front", function(w)
		local made = browser(7)
		activate(w, "Safari", made)
		w.hs.window.focusedWindow = function() return nil end
		made[1].fire()
		helpers.assert_eq(describe(made), { "window 0", "title 1" })
		w.hs.window.focusedWindow = made.window
		made[1].fire()
		helpers.assert_eq(describe(made), { "window 0", "title 1", "title 0" }, "the same window, back in front")
	end)
end)

helpers.describe("browser watchers: refusals and names", function()
	it("forgets a title it no longer watches, not one it could not stop", function(w)
		local made = browser(7)
		activate(w, "Safari", made)
		made.window_id, made.refuse = 2, "title"
		made[1].fire()
		made.window_id, made.refuse = 1, nil
		made[1].fire()
		helpers.assert_eq(describe(made), { "window 0", "title 1", "title 0" }, "back to the first window")
		made.refuse_stop = "title"
		w.hs.window.focusedWindow = function() return nil end
		made[1].fire()
		helpers.assert_eq(w.engine.stop(), false, "the title watcher is still held")
		made.refuse_stop = nil
		helpers.assert_eq(w.engine.stop(), true)
	end)

	it("listens for window and title changes under their native names", function(w)
		local made = browser(7)
		w.hs.uielement = nil
		activate(w, "Safari", made)
		helpers.assert_eq({ made[1].events, made[2].events },
			{ { "AXFocusedWindowChanged" }, { "AXTitleChanged" } })
		local named = browser(8)
		w.hs.uielement = { watcher = { focusedWindowChanged = "window-changed", titleChanged = "title-changed" } }
		activate(w, "Safari", named)
		helpers.assert_eq({ named[1].events, named[2].events }, { { "window-changed" }, { "title-changed" } })
	end)

	it("starts no second browser and no clean stop while an old watcher refuses to stop", function(w)
		for _, kind in ipairs({ "title", "window" }) do
			local first, second = browser(7), browser(8)
			activate(w, "Safari", first)
			first.refuse_stop = kind
			activate(w, "Firefox", second)
			helpers.assert_eq(describe(second), {}, kind)
			helpers.assert_eq(w.engine.stop(), false, kind)
			first.refuse_stop = nil
			helpers.assert_eq(w.engine.stop(), true, kind)
			w.engine.start({ is_paused = function() return false end })
		end
	end)

	it("names the watcher that could not be made", function(w)
		for kind, name in pairs({ window = "browser window watcher", title = "browser title watcher" }) do
			for port, failure in pairs({ refuse = " construction returned nil", refuse_start = " start refused" }) do
				local made = browser(7)
				made[port] = kind
				w.lines = {}
				activate(w, "Safari", made)
				helpers.assert_true(w.logged("Browser window watcher update failed: " .. name .. failure),
					table.concat(w.lines, "\n"))
				activate(w, "Notes", browser(99))
			end
		end
	end)
end)

helpers.describe("engine: construction", function()
	--- Loads an engine whose collaborator is changed first; returns its failure.
	local function load_with(change)
		local answer
		helpers.with_stub_scope({ "metrics.engine.init", "metrics.adapters.kc_bridge" }, function()
			local load = helpers.load_with_stubs
			helpers.load_with_stubs = function(...) change(); return load(...) end
			local ok, failure = pcall(Provenance.load_keystats)
			helpers.load_with_stubs = load
			answer = { ok, tostring(failure) }
		end)
		return answer[1], answer[2]
	end

	helpers.it("does not load over key drains it was refused", function()
		local ok, failure = load_with(function()
			package.loaded["metrics.adapters.kc_bridge"].init = function() return false end
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(failure:find("KC bridge failed to acquire its always-on drain producers", 1, true) ~= nil,
			failure)
	end)

	helpers.it("does not load twice over the same physical accounting", function()
		World.run(function()
			package.loaded["metrics.engine.init"] = nil
			local ok, failure = pcall(require, "metrics.engine.init")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("Physical accounting refused its keystats settlement owner", 1,
				true) ~= nil, tostring(failure))
		end)
	end)

	helpers.it("lets no physical key be stored while it is still loading", function()
		local during
		local ok = load_with(function()
			package.loaded["metrics.adapters.kc_bridge"].init = function(_, _, _, _, may_persist)
				during = { pcall(may_persist) }
				return true
			end
		end)
		helpers.assert_eq({ ok, during }, { true, { true, false } })
	end)
end)
