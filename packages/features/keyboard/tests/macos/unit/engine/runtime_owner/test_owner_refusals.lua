--- tests/unit/keyboard/engine/runtime_owner/test_owner_refusals.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner Refusals
--- DESCRIPTION:
--- The state, stable reason, sentence and log line with which
--- keyboard/adapters/runtime/owner.lua refuses an admission, and what it does with
--- the answers that arrive twice or after a stop.
---
--- ROOT CAUSE ENCODED: the menu and the field report show the reason and its
--- sentence. A refusal without them leaves the user with tap-holds that are off
--- and nothing to act on.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.runtime_owner_fixture")
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local LOG = "remap.runtime_owner"
local PAYLOAD = "/home/user/RemapRuntime/2/payload"

--- Starts a fresh owner on a modelled Mac and records its settlements.
--- @param tweak function|nil Receives the world and the owner before the binding.
--- @param close boolean|nil Whether the user lets other Karabiner be closed (default true).
--- @return table settled One entry per settlement: { admitted, reason, explanation }.
--- @return table owner
--- @return table world
local function start(tweak, close)
	local world = Fixture.new_world()
	local owner = require("keyboard.adapters.runtime.owner")
	if tweak then tweak(world, owner) end
	owner.init(world.ports)
	local settled = {}
	helpers.assert_eq(owner.start({ close_other_instances = close ~= false }, function(...)
		settled[#settled + 1] = { ... }
	end), true)
	return settled, owner, world
end

--- The owned runtime's paths and labels.
--- @return table owned
local function owned() return require("keyboard.adapters.karabiner.ke_paths").OWNED end





-- ==================================
-- ==================================
-- ======= 1/ Named Refusals ========
-- ==================================
-- ==================================

local REFUSALS = {
	{ "a manifest that is not pinned", function(w) w.pinned = nil end,
		"unavailable", "artifact_unpinned", "No pinned runtime artifact is available: manifest absent." },
	{ "a manifest port that answers no reason", function(w) w.ports.artifact.pinned = function() return "text" end end,
		"unavailable", "artifact_unpinned", "No pinned runtime artifact is available: invalid manifest." },
	{ "a pinned driver version that is not a text", function(w) w.pinned.virtual_hid_version = 8 end,
		"unavailable", "artifact_unpinned", "No pinned runtime artifact is available: invalid manifest." },
	{ "an empty pinned driver version", function(w) w.pinned.virtual_hid_version = "" end,
		"unavailable", "artifact_unpinned", "No pinned runtime artifact is available: invalid manifest." },
	{ "an artifact without a capture declaration", function(w) w.pinned.capture = "text" end,
		"unavailable", "capture_unpinned", "The pinned artifact declares no physical capture executable." },
	{ "a refused download", function(w)
		w.ports.artifact.fetch = function(done) done(false, "artifact_digest_mismatch", "the digest is not the pin") end
	end, "unavailable", "artifact_fetch_failed",
		"The pinned runtime artifact could not be fetched (artifact_digest_mismatch): the digest is not the pin." },
	{ "an unreadable system extension listing", function(w) w.listing_text = nil end,
		"failed", "system_extension_listing_failed", "The system extension listing could not be read." },
	{ "an unreadable probe of the other Karabiner", function(w) w.probe_fails = true end,
		"failed", "coexistence_probe_failed", "Another running Karabiner could not be detected." },
	{ "a Karabiner this build cannot close", function(w) w.others = 1; w.ports.coexistence.close = nil end,
		"unavailable", "close_other_unsupported", "Another Karabiner is running and this build cannot close it." },
	{ "a Karabiner that refuses to quit", function(w) w.others, w.close_result = 1, false end,
		"failed", "close_other_failed", "Another Karabiner could not be asked to quit." },
	{ "a Karabiner that survives its quit", function(w) w.others, w.others_after_close = 1, 2 end,
		"unavailable", "other_karabiner_still_running", "Another Karabiner is still running after it was asked to quit." },
}

--- Asserts one refusal: the callback, the status and the log line agree.
--- @param logs table Recorded log.
--- @param settled table Settlements of the start.
--- @param owner table Owner.
--- @param expected table { state, reason, explanation }.
local function assert_refused(logs, settled, owner, expected)
	local state, reason, explanation = expected[1], expected[2], expected[3]
	helpers.assert_eq(settled, { { false, reason, explanation } })
	helpers.assert_eq(owner.status(), { state = state, reason = reason, explanation = explanation,
		capture = { state = "starting" }, capture_spent = false })
	helpers.assert_eq(logs.count("success"), 1, "only the binding succeeded")
	helpers.assert_eq(logs.count("warn") + logs.count("error"), 1)
	logs.one(state == "failed" and "error" or "warn", LOG, reason, explanation)
end

helpers.describe("owned runtime owner: a named refusal", function()
	for _, case in ipairs(REFUSALS) do
		Scope.it("explains " .. case[1], function(logs)
			local settled, owner = start(case[2])
			assert_refused(logs, settled, owner, { case[3], case[4], case[5] })
		end)
	end

	Scope.it("explains a Karabiner the user does not let Ergopti close", function(logs)
		local settled, owner, world = start(function(w) w.others = 1 end, false)
		assert_refused(logs, settled, owner, { "unavailable", "other_karabiner_running",
			"Another Karabiner is running and the option to close other Karabiner instances is off, "
				.. "so the owned runtime will not fight it for the keyboards." })
		helpers.assert_eq(world.calls.close, 0)
	end)

	Scope.it("hands on the driver's own refusal", function(logs)
		local settled, owner = start(function(w) w.listing_text = "0 extension(s)\n" end)
		assert_refused(logs, settled, owner, { "unavailable", "virtual_hid_absent",
			"No VirtualHIDDevice driver is installed; the owned runtime installer provides version 8.5.0." })
	end)
end)

helpers.describe("owned runtime owner: an incomplete install", function()
	for _, name in ipairs({ "CLI", "CORE_SERVICE", "CONSOLE", "CORE_JOB_FILE" }) do
		Scope.it("names the missing " .. name .. " file, and the download that waits for the install", function(logs)
			local path
			local function remove(world) path = owned()[name]; world.files[path] = nil end
			local settled, owner = start(remove)
			assert_refused(logs, settled, owner, { "unavailable", "runtime_not_installed",
				"The owned runtime is not installed: " .. path .. " is missing." })
			helpers.assert_eq(owner.release(), true)
			settled = start(function(world)
				remove(world)
				world.ports.artifact.fetch = function(done) done(true, PAYLOAD) end
			end)
			helpers.assert_eq(settled, { { false, "runtime_not_installed", "The owned runtime is not installed: " .. path
				.. " is missing. The verified artifact waits at " .. PAYLOAD .. " for the administrator install." } })
		end)
	end

	for _, name in ipairs({ "VIRTUAL_HID_LABEL", "CORE_LABEL" }) do
		Scope.it("names the job of " .. name .. " that is not loaded, and the one launchd cannot answer for", function(logs)
			local label = owned()[name]
			local settled, owner = start(function(world) world.jobs[label] = false end)
			assert_refused(logs, settled, owner, { "unavailable", "runtime_job_not_loaded",
				"The launchd job " .. label .. " is not loaded; reinstall the owned runtime." })
			logs.clear()
			helpers.assert_eq(owner.release(), true)
			settled, owner = start(function(world) world.jobs[label] = nil end)
			assert_refused(logs, settled, owner, { "failed", "launchd_unreadable",
				"launchd could not be queried for " .. label .. "." })
		end)
	end

	Scope.it("lets the user act on every block an install, an approval or a quit resolves, and only on those", function()
		local owner = require("keyboard.adapters.runtime.owner")
		local names = {}
		for reason, flag in pairs(owner.USER_BLOCKS) do
			helpers.assert_eq(flag, true, reason)
			names[#names + 1] = reason
		end
		table.sort(names)
		helpers.assert_eq(names, { "artifact_fetch_failed", "capture_app_identity_refused", "capture_identity_refused",
			"capture_start_refused", "close_other_failed", "close_other_unsupported", "other_karabiner_running",
			"other_karabiner_still_running", "runtime_job_not_loaded", "runtime_not_installed", "virtual_hid_absent",
			"virtual_hid_incompatible", "virtual_hid_not_active" })
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Start Arguments ========
-- ===================================
-- ===================================

helpers.describe("owned runtime owner: the start request", function()
	Scope.it("names what is wrong in its arguments", function()
		local owner = require("keyboard.adapters.runtime.owner")
		owner.init(Fixture.new_world().ports)
		for _, options in ipairs({ "text", {}, { close_other_instances = "yes" } }) do
			Scope.raises("Invalid owned runtime start options", function() owner.start(options) end)
		end
		Scope.raises("Invalid owned runtime start options", function() owner.start(nil) end)
		Scope.raises("Invalid owned runtime start callback", function() owner.start({ close_other_instances = true }, "text") end)
		helpers.assert_eq(owner.status().state, "idle")
	end)

	Scope.it("keeps the consent it was given, whatever becomes of the caller's table", function()
		local world = Fixture.new_world()
		world.deferred, world.others = true, 1
		local owner = require("keyboard.adapters.runtime.owner")
		owner.init(world.ports)
		local options = { close_other_instances = false }
		owner.start(options)
		options.close_other_instances = true
		world.flush()
		helpers.assert_eq(world.calls.close, 0)
		helpers.assert_eq(owner.status().reason, "other_karabiner_running")
	end)

	Scope.it("stays admitted when the start callback raises", function(logs)
		local owner = require("keyboard.adapters.runtime.owner")
		owner.init(Fixture.new_world().ports)
		helpers.assert_eq(owner.start({ close_other_instances = true }, function() error("the caller broke") end), true)
		helpers.assert_eq(owner.status().state, "admitted")
		logs.one("error", LOG, "start callback failed", "the caller broke")
	end)

	Scope.it("closes the other Karabiner once, says how many, and logs no failure", function(logs)
		local settled, _, world = start(function(w) w.others = 3 end)
		helpers.assert_eq(settled, { { true } })
		helpers.assert_eq(world.calls.close, 1)
		logs.one("info", LOG, "Closing 3 other")
		helpers.assert_eq(logs.count("warn") + logs.count("error"), 0)
		logs.one("success", LOG, "admitted")
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Stale Answers =======
-- ================================
-- ================================

--- Counts the calls of one port function.
--- @param group table Port group.
--- @param name string Function name.
--- @return function count
local function counting(group, name)
	local original, calls = group[name], 0
	group[name] = function(...)
		calls = calls + 1
		return original(...)
	end
	return function() return calls end
end

helpers.describe("owned runtime owner: an answer that arrives after a stop", function()
	for index, step in ipairs({ "listing", "daemon job", "core job", "coexistence" }) do
		Scope.it("goes no further than the " .. step .. " it was reading", function()
			local jobs, probes
			local settled, owner, world = start(function(w)
				w.deferred, w.others = true, 1
				jobs, probes = counting(w.ports.launchd, "loaded"), counting(w.ports.coexistence, "detect")
			end)
			for _ = 1, index - 1 do table.remove(world.pending, 1)() end
			local before = { jobs(), probes() }
			helpers.assert_eq({ owner.stop() }, { true })
			world.flush()
			helpers.assert_eq({ jobs(), probes() }, before)
			helpers.assert_eq(world.calls.close, 0)
			helpers.assert_eq(settled, {})
			helpers.assert_eq(owner.status().state, "stopped")
		end)
	end

	Scope.it("does not look at the install once a download settles late", function()
		local finish, looks
		local _, owner = start(function(w)
			w.ports.artifact.fetch = function(done) finish = done end
			looks = counting(w.ports.fs, "exists")
		end)
		owner.stop()
		finish(true, PAYLOAD)
		helpers.assert_eq(looks(), 0)
	end)

	Scope.it("stays stopped when the stop comes from the manifest port itself", function(logs)
		local settled, owner = start(function(w, o)
			w.ports.artifact.pinned = function() o.stop(); return nil, "stopped meanwhile" end
		end)
		helpers.assert_eq(settled, {})
		helpers.assert_eq(owner.status().state, "stopped")
		helpers.assert_eq(logs.count("warn"), 0)
	end)
end)

helpers.describe("owned runtime owner: a close of another Karabiner under way", function()
	--- Starts an owner whose closer answers later.
	--- @return table closers The held callbacks, oldest first.
	--- @return table owner
	--- @return table world
	--- @return table settled
	local function closing()
		local closers = {}
		local settled, owner, world = start(function(w)
			w.others = 1
			w.ports.coexistence.close = function(done) closers[#closers + 1] = done end
		end)
		return closers, owner, world, settled
	end

	Scope.it("holds the stop until the close answers", function(logs)
		local closers, owner, _, settled = closing()
		local stopped = 0
		helpers.assert_eq({ owner.stop(function() stopped = stopped + 1 end) }, { false, "coexistence_close_pending" })
		helpers.assert_eq(owner.status().state, "stopping")
		helpers.assert_eq(logs.count("success"), 1, "only the binding succeeded")
		closers[1](true)
		helpers.assert_eq(owner.status().state, "stopped")
		helpers.assert_eq({ stopped, settled }, { 1, {} })
	end)

	Scope.it("ignores a second answer of an earlier close while another is under way", function()
		local closers, owner = closing()
		owner.stop()
		closers[1](true)
		owner.start({ close_other_instances = true })
		owner.stop()
		helpers.assert_eq(#closers, 2)
		closers[1](true)
		helpers.assert_eq(owner.status().state, "stopping", "the second close is still unanswered")
		closers[2](true)
		helpers.assert_eq(owner.status().state, "stopped")
	end)

	Scope.it("does not look again for a start the probe already settled", function()
		local finish, looks = nil, 0
		local settled = start(function(w)
			w.ports.coexistence.detect = function(done) looks = looks + 1; done(1); done(0) end
			w.ports.coexistence.close = function(done) finish = done end
		end)
		helpers.assert_eq(settled, { { true } })
		finish(true)
		helpers.assert_eq(looks, 1)
	end)
end)
