--- tests/unit/keyboard/engine/runtime_owner/test_owner_capture.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner Capture
--- DESCRIPTION:
--- How keyboard/adapters/runtime/owner.lua explains a capture that is refused, lost
--- or too slow, what it does when a port or a caller raises, and how it stops and
--- restarts.
---
--- ROOT CAUSE ENCODED: the capture's own port, its timer and its callers are all
--- outside the owner. A raise, a late report or a settlement delivered in the
--- middle of a call must neither lose the state nor start a second capture.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.runtime_owner_fixture")
local Scope = require("tests.support.keyboard.engine.runtime_scope")

local LOG = "remap.runtime_owner"
local OPTIONS = { close_other_instances = true }
local PAYLOAD = "/home/user/RemapRuntime/2/payload"

--- Admits a fresh owner on a modelled Mac.
--- @param tweak function|nil Receives the world and the owner before the binding.
--- @return table owner
--- @return table world
local function admitted(tweak)
	local world = Fixture.new_world()
	local owner = require("keyboard.adapters.runtime.owner")
	if tweak then tweak(world, owner) end
	owner.init(world.ports)
	owner.start(OPTIONS)
	helpers.assert_eq(owner.status().state, "admitted")
	return owner, world
end

--- Makes the installed runtime compare as given with the pinned one.
--- @param world table World.
--- @param answer any The comparison's answer.
local function compare(world, answer)
	world.ports.artifact.fetch = function(done) done(true, PAYLOAD) end
	world.ports.artifact.installed_matches = function(_, done) done(answer) end
end

--- Asserts the failure the owner reports and the one log line that tells it.
--- @param owner table Owner.
--- @param logs table Recorded log.
--- @param reason string Stable reason.
--- @param explanation string Sentence of the menu and the field report.
--- @param variant string Expected log variant.
local function assert_failed(owner, logs, reason, explanation, variant)
	local status = owner.status()
	helpers.assert_eq({ status.state, status.reason, status.explanation }, { "failed", reason, explanation })
	helpers.assert_eq(logs.count(variant), 1)
	helpers.assert_eq(logs.count(variant == "warn" and "error" or "warn"), 0)
end





-- ====================================
-- ====================================
-- ======= 1/ A Refused Capture =======
-- ====================================
-- ====================================

local REFUSALS = {
	{ refusal = nil, reason = "capture_start_refused", variant = "error", fact = "refused to start",
		explanation = "The physical capture refused to start." },
	{ refusal = "capture_identity_refused", reason = "capture_identity_refused", variant = "warn", fact = "reinstall is offered",
		explanation = "The installed runtime failed the capture's identity proof; reinstalling it replaces it." },
	{ refusal = "capture_app_identity_refused", reason = "capture_app_identity_refused", variant = "warn",
		fact = "its reinstall is named",
		explanation = "This copy of the app failed the capture's identity proof; only reinstalling the app mends it." },
}

helpers.describe("owned runtime owner: a refused capture", function()
	for _, case in ipairs(REFUSALS) do
		Scope.it("explains " .. case.reason .. " and answers its caller once", function(logs)
			local owner, world = admitted(function(w) w.capture_accepts, w.capture_refusal = false, case.refusal end)
			local record = Fixture.start_peers(owner)
			helpers.assert_eq(record, { accepted = true, calls = { { false, case.reason } } })
			assert_failed(owner, logs, case.reason, case.explanation, case.variant)
			logs.one(case.variant, LOG, case.fact)
			helpers.assert_eq({ #world.calls.capture_start, #world.calls.timers }, { 1, 0 })
			helpers.assert_eq(owner.status().capture_spent, false)
		end)

		Scope.it("ignores " .. case.reason .. " on a start that was accepted", function()
			local owner = admitted(function(w) w.capture_refusal = case.refusal end)
			helpers.assert_eq(Fixture.start_peers(owner), { accepted = true, calls = {} })
			helpers.assert_eq(owner.status().state, "peers_starting")
			helpers.assert_eq(owner.status().capture_spent, true)
		end)
	end

	Scope.it("never starts a capture whose pin disappeared since the admission", function()
		local owner, world = admitted()
		world.pinned = nil
		helpers.assert_eq(Fixture.start_peers(owner), { accepted = true, calls = { { false, "capture_start_refused" } } })
		helpers.assert_eq(#world.calls.capture_start, 0)
	end)

	Scope.it("logs the missing configuration and stays admitted", function(logs)
		local owner, world = admitted()
		world.files = {}
		helpers.assert_eq(Fixture.start_peers(owner), { accepted = true, calls = { { false, "owned_configuration_missing" } } })
		helpers.assert_eq(owner.status().state, "admitted")
		logs.one("error", LOG, "configuration is missing")
	end)

	Scope.it("requires a caller to answer", function()
		local owner = admitted()
		Scope.raises("Missing owned runtime ready callback", function() owner.ensure_peers() end)
		helpers.assert_eq(owner.status().state, "admitted")
	end)
end)





-- =================================
-- =================================
-- ======= 2/ A Lost Capture =======
-- =================================
-- =================================

local OUTDATED = "The installed runtime is not the one this app pins, and reinstalling it replaces it. "
local TIMEOUT = "The physical capture admitted no stream within 30 seconds."
local ENDINGS = {
	{ "it is reported lost", function(w) w.lost_callback("bridge exited") end,
		"capture_lost", "The physical capture was lost: bridge exited.", cancelled = 1 },
	{ "it stops", function(w) w.capture_state = "stopped"; w.tick() end,
		"capture_lost", "The physical capture ended before its first stream was admitted (stopped).", cancelled = 0 },
	{ "its status raises", function(w) w.ports.capture.status = function() error("broke") end; w.tick() end,
		"capture_lost", "The physical capture ended before its first stream was admitted (nil).", cancelled = 0 },
	{ "its status is not a table", function(w) w.ports.capture.status = function() return "admitted" end; w.tick() end,
		"capture_lost", "The physical capture ended before its first stream was admitted (nil).", cancelled = 0 },
	{ "it admits nothing in time", function(w) for _ = 1, 120 do w.tick() end end,
		"capture_start_timeout", TIMEOUT, cancelled = 0 },
}

helpers.describe("owned runtime owner: a capture that ends before its first stream", function()
	for _, case in ipairs(ENDINGS) do
		Scope.it("is explained when " .. case[1], function(logs)
			local owner, world = admitted()
			local record = Fixture.start_peers(owner)
			case[2](world)
			helpers.assert_eq(record.calls, { { false, case[3] } })
			assert_failed(owner, logs, case[3], case[4], "error")
			logs.one("error", LOG, "lost (" .. case[3] .. ")", case[4])
			helpers.assert_eq({ world.calls.capture_stop, world.calls.cancelled }, { 1, case.cancelled })
			helpers.assert_eq(world.tick(), 0)
		end)

		Scope.it("names the reinstall of an outdated runtime when " .. case[1], function(logs)
			local owner, world = admitted(function(w) compare(w, false) end)
			logs.one("info", LOG, "not the pinned one")
			Fixture.start_peers(owner)
			case[2](world)
			assert_failed(owner, logs, "capture_identity_refused", OUTDATED .. case[4], "warn")
			logs.one("warn", LOG, "lost (capture_identity_refused)")
		end)
	end

	Scope.it("asks for no comparison without a download to compare with", function()
		local asked = 0
		admitted(function(w) w.ports.artifact.installed_matches = function() asked = asked + 1 end end)
		helpers.assert_eq(asked, 0)
	end)

	Scope.it("forgets at the next start that an earlier one found an outdated runtime", function(logs)
		local owner, world = admitted(function(w) compare(w, false) end)
		owner.stop()
		compare(world, true)
		logs.clear()
		owner.start(OPTIONS)
		helpers.assert_eq(logs.count("info"), 0)
		Fixture.start_peers(owner)
		world.lost_callback("bridge exited")
		helpers.assert_eq(owner.status().reason, "capture_lost")
	end)
end)

helpers.describe("owned runtime owner: the wait for the first stream", function()
	Scope.it("looks every quarter of a second, up to 30 s and no further", function(logs)
		local owner, world = admitted()
		Fixture.start_peers(owner)
		for _ = 1, 119 do world.tick() end
		helpers.assert_eq(owner.status().state, "peers_starting")
		helpers.assert_eq({ #world.calls.timers, world.calls.timers[120] }, { 120, 0.25 })
		Fixture.admit_stream(world)
		helpers.assert_eq(owner.status().state, "ready")
		logs.one("start", LOG, "Requesting")
		logs.one("success", LOG, "first stream")
	end)

	Scope.it("gives a second capture its whole budget", function()
		local owner, world = admitted()
		Fixture.start_peers(owner)
		for _ = 1, 100 do world.tick() end
		owner.restart(OPTIONS)
		Fixture.start_peers(owner)
		for _ = 1, 100 do world.tick() end
		helpers.assert_eq(owner.status().state, "peers_starting")
	end)

	Scope.it("understands the three capture states its port reports", function()
		local owner = admitted()
		helpers.assert_eq({ owner.CAPTURE_STARTING, owner.CAPTURE_ADMITTED, owner.CAPTURE_STOPPED },
			{ "starting", "admitted", "stopped" })
	end)

	Scope.it("reports a capture whose status cannot be read as unreadable", function()
		local owner, world = admitted()
		for _, status in ipairs({ function() error("broke") end, function() return nil end }) do
			world.ports.capture.status = status
			helpers.assert_eq(owner.status().capture, { state = "unreadable" })
		end
		helpers.assert_eq(owner.status().state, "admitted")
	end)

	Scope.it("ignores a timer that fires after its cancellation", function()
		local owner, world = admitted()
		Fixture.start_peers(owner)
		local late = world.timers[1].callback
		owner.stop()
		world.capture_state = "admitted"
		late()
		helpers.assert_eq(owner.status().state, "stopped")
	end)

	Scope.it("fails on a timer that is not armed", function(logs)
		local owner, world = admitted(function(w) w.timer_commits = false end)
		local record = Fixture.start_peers(owner)
		helpers.assert_eq(record.calls, { { false, "readiness_timer_refused" } })
		assert_failed(owner, logs, "readiness_timer_refused", "The readiness check could not be scheduled.", "error")
		helpers.assert_eq({ world.calls.capture_stop, world.calls.cancelled }, { 1, 0 })
	end)

	Scope.it("cancels its timer once for a loss followed by a stop", function()
		local owner, world = admitted()
		Fixture.start_peers(owner)
		world.lost_callback("bridge exited")
		owner.stop()
		helpers.assert_eq(world.calls.cancelled, 1)
	end)

	Scope.it("answers every caller even when one raises, and answers none twice", function(logs)
		local owner, world = admitted()
		local again
		owner.ensure_peers(function() error("the caller broke") end)
		owner.ensure_peers(function(ok) again = { ok, owner.ensure_peers(function() end) } end)
		local last = Fixture.start_peers(owner)
		Fixture.admit_stream(world)
		logs.one("error", LOG, "ready callback failed", "the caller broke")
		helpers.assert_eq(again, { true, true })
		helpers.assert_eq(last.calls, { { true, "ready" } })
		owner.stop()
		helpers.assert_eq(#last.calls, 1)
	end)
end)

helpers.describe("owned runtime owner: the revocation of a lost capture", function()
	Scope.it("explains the loss of a running stream and revokes it", function(logs)
		local owner, world = admitted()
		Fixture.start_peers(owner)
		Fixture.admit_stream(world)
		world.lost_callback(nil)
		assert_failed(owner, logs, "capture_lost", "The physical capture was lost: nil.", "error")
		helpers.assert_eq(world.calls.capture_stop, 1)
	end)

	Scope.it("logs a capture that cannot be revoked, and still answers its callers", function(logs)
		local owner, world = admitted(function(w) w.ports.capture.stop = function() error("the stop broke") end end)
		local record = Fixture.start_peers(owner)
		world.lost_callback("bridge exited")
		helpers.assert_eq(record.calls, { { false, "capture_lost" } })
		logs.one("error", LOG, "stop after a lost runtime failed", "the stop broke")
	end)

	Scope.it("revokes nothing when the capture is lost before it was accepted", function()
		local owner, world = admitted(function(w)
			w.ports.capture.start = function() w.lost_callback("refused at once"); return false end
		end)
		local record = Fixture.start_peers(owner)
		helpers.assert_eq(record.calls, { { false, "capture_lost" } })
		helpers.assert_eq(world.calls.capture_stop, 0)
	end)

	Scope.it("revokes nothing when the capture already settled", function()
		local owner, world = admitted(function(w) w.capture_settles_sync = false end)
		Fixture.start_peers(owner)
		owner.stop()
		local settle = world.capture_stop_callback
		settle()
		owner.start(OPTIONS)
		Fixture.start_peers(owner)
		settle()
		world.lost_callback("bridge exited")
		helpers.assert_eq(world.calls.capture_stop, 1)
	end)
end)
