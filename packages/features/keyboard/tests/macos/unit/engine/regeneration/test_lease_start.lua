--- tests/unit/keyboard/engine/regeneration/test_lease_start.lua

--- ==============================================================================
--- MODULE: Regeneration Lease Start Tests
--- DESCRIPTION:
--- Pins what follows a successful deploy: the lease is started from the phases
--- that allow it, the caller hears the worker's answer once and with its reason,
--- a stop that overtook the start is no error, and a listener that raises stops
--- neither the others nor the activation.
--- ==============================================================================

local helpers = require("tests.helpers")
local LeaseContract = require("keyboard.adapters.karabiner.lease_contract")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local acknowledge = Fixture.acknowledge
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

--- Runs a scenario whose lease moves right after the deploy.
--- @param status function|nil Replaces the lease status from the deploy on.
--- @param phase string|nil Phase the lease shows from the deploy on.
--- @param body function Receives (remap, calls, ports).
local function with_lease_moved_by_deploy(status, phase, body)
	with_remap(nil, function(remap, calls, ports)
		local deploy = ports.generator.merge_and_deploy_config
		ports.generator.merge_and_deploy_config = function(...)
			if status then ports.lease.status = status end
			if phase then calls.phase = phase end
			return deploy(...)
		end
		body(remap, calls, ports)
	end)
end





-- ============================================
-- ============================================
-- ======= 1/ Phases That Allow A Start =======
-- ============================================
-- ============================================

helpers.describe("starting the lease after a deploy", function()
	helpers.it("brings a prepared generation to active and answers its caller", function()
		with_remap(nil, function(remap, calls, ports)
			local notified = 0
			ports.lifecycle.notify_ready = function() notified = notified + 1 end
			local on_done, answers = recorder()
			helpers.assert_eq(remap.regenerate(on_done), true)
			helpers.assert_eq(#answers, 0, "nothing is answered before the worker is ready")
			helpers.assert_eq(calls.phase, "starting")
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
			helpers.assert_eq(notified, 1, "the Karabiner lifecycle hears that the rules are live")
			helpers.assert_eq(calls.log_count("success", "lease activated after local input preparation"), 1)
			helpers.assert_eq(calls.log_count("error"), 0)
			helpers.assert_eq(calls.log_count("warn"), 0)
		end)
	end)

	helpers.it("keeps an active generation in force instead of starting another", function()
		with_remap(nil, function(remap, calls, ports)
			local token = activate(remap, calls)
			ports.lease.start_paused = function() error("a live generation must not be started again") end
			local on_done, answers = recorder()
			helpers.assert_eq(remap.regenerate(on_done), true)
			assert_answered(answers, true, "already-active")
			helpers.assert_eq(calls.current_token, token)
			helpers.assert_eq(#calls.deploy_tokens, 2)
		end)
	end)

	helpers.it("joins a paused or already starting generation", function()
		for _, phase in ipairs({ "paused", "starting" }) do
			with_remap({ initial_phase = phase }, function(remap, calls)
				local on_done, answers = recorder()
				helpers.assert_eq(remap.regenerate(on_done), true, phase)
				acknowledge(calls)
				assert_answered(answers, true, "resumed", phase)
			end)
		end
	end)

	helpers.it("refuses a phase that can start nothing, or no phase at all", function()
		for _, phase in ipairs({ "failed", "idle", "stopping", "resuming" }) do
			with_lease_moved_by_deploy(nil, phase, function(remap, calls)
				local on_done, answers = recorder()
				helpers.assert_eq(remap.regenerate(on_done), false, phase)
				assert_answered(answers, false, "invalid-lease-phase", phase)
				helpers.assert_eq(calls.log_count("error", "from phase '" .. phase .. "'"), 1, phase)
			end)
		end
		with_lease_moved_by_deploy(function() error("status lost") end, nil, function(remap, calls)
			local on_done, answers = recorder()
			helpers.assert_eq(remap.regenerate(on_done), false)
			assert_answered(answers, false, "lease-status-unavailable")
			helpers.assert_eq(#calls.start_callbacks, 0)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Refused Start =======
-- ================================
-- ================================

helpers.describe("a lease start that fails", function()
	helpers.it("tells its caller why, at the severity its cause deserves", function()
		for label, case in pairs({
			["a stop"] = { reason = LeaseContract.STOPPED_BEFORE_READY, level = "info", logged = "superseded by its exact stop" },
			["the user"] = { reason = "owned-runtime-runtime_not_installed", level = "warn", logged = "waits on the user" },
			["a worker"] = { reason = "worker-lost", level = "error", logged = "preparation failed: worker-lost" },
			["no reason"] = { reason = nil, public = "activation-failed", level = "error", logged = "preparation failed: nil" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				ports.lease.start_paused = function(on_ready)
					on_ready(false, case.reason)
					return true
				end
				local on_done, answers = recorder()
				remap.regenerate(on_done)
				assert_answered(answers, false, case.public or case.reason, label)
				for _, level in ipairs({ "info", "warn", "error" }) do
					helpers.assert_eq(calls.log_count(level, "lease"), level == case.level and 1 or 0, label .. ": " .. level)
				end
				helpers.assert_eq(calls.log_count(case.level, case.logged), 1, label)
			end)
		end
	end)

	helpers.it("answers a request the controller rejects or raises on, once", function()
		for label, case in pairs({
			["rejected"] = { start = function() return false end,
				reason = "activation-request-rejected", logged = "could not be requested" },
			["silent"] = { start = function() return nil end,
				reason = "activation-request-rejected", logged = "could not be requested" },
			["raised"] = { start = function() error("no worker") end,
				reason = "activation-request-raised", logged = "no worker" },
			["answered, then rejected"] = { start = function(on_ready) on_ready(false, "invalid-phase"); return false end,
				reason = "invalid-phase", logged = "could not be requested" },
			["answered, then raised"] = { start = function(on_ready) on_ready(false, "worker-lost"); error("late") end,
				reason = "worker-lost", logged = "preparation raised" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				ports.lease.start_paused = case.start
				local on_done, answers = recorder()
				helpers.assert_eq(remap.regenerate(on_done), false, label)
				assert_answered(answers, false, case.reason, label)
				helpers.assert_eq(calls.log_count("error", case.logged), 1, label)
			end)
		end
	end)

	helpers.it("ignores a second READY answer", function()
		with_remap(nil, function(remap, calls, ports)
			local on_ready = nil
			ports.lease.start_paused = function(callback) on_ready = callback; return true end
			local on_done, answers = recorder()
			helpers.assert_eq(remap.regenerate(on_done), true)
			on_ready(false, "worker-lost")
			helpers.assert_eq(calls.log_count("warn", "Duplicate Karabiner lease start"), 0)
			calls.phase = "paused"
			on_ready(true, "late")
			assert_answered(answers, false, "worker-lost")
			helpers.assert_eq(#calls.resume_tokens, 0, "a late READY must not start the rules")
			helpers.assert_eq(calls.log_count("warn", "Duplicate Karabiner lease start"), 1)
		end)
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 3/ Activation Of The Generation =======
-- ===============================================
-- ===============================================

helpers.describe("activating a prepared generation", function()
	helpers.it("reports the failure of its last step with its reason", function()
		for label, case in pairs({
			["a stop"] = { reason = LeaseContract.COMMAND_SUPERSEDED_BY_STOP, level = "info",
				logged = "activation superseded by its exact stop" },
			["a worker"] = { reason = "resume-lost", level = "error", logged = "activation failed: resume-lost" },
		}) do
			with_remap(nil, function(remap, calls, ports)
				ports.lease.resume_prepared = function(_, on_resumed)
					on_resumed(false, case.reason)
					return true
				end
				local on_done, answers = recorder()
				remap.regenerate(on_done)
				calls.deliver_ready(calls.current_token)
				assert_answered(answers, false, case.reason, label)
				helpers.assert_eq(calls.log_count(case.level, case.logged), 1, label)
				helpers.assert_eq(calls.log_count("success", "lease activated"), 0, label)
			end)
		end
	end)

	helpers.it("answers a caller whose activation request raised", function()
		with_remap({ initial_phase = "paused" }, function(remap, calls, ports)
			local on_done, answers = recorder()
			local status = ports.lease.status
			local hostile = false
			ports.lease.start_paused = function(on_ready)
				hostile = true
				on_ready(true, "ready-paused")
				return true
			end
			ports.lease.status = function()
				local phase, snapshot = status()
				if not hostile then return phase, snapshot end
				hostile = false
				return phase, setmetatable({}, { __index = function() error("snapshot lost") end })
			end
			remap.regenerate(on_done)
			assert_answered(answers, false, "lease-input-start-failed")
			helpers.assert_eq(calls.log_count("error", "prepared activation callback raised"), 1)
			helpers.assert_eq(#calls.resume_tokens, 0)
		end)
	end)
end)

helpers.describe("the end of an activation", function()
	helpers.it("keeps the rules paused when the user paused meanwhile", function()
		with_remap(nil, function(remap, calls, ports)
			local notified = 0
			ports.lifecycle.notify_ready = function() notified = notified + 1 end
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			calls.script_paused = true
			calls.deliver_ready(calls.current_token)
			assert_answered(answers, true, "ready-paused-by-user-intent")
			helpers.assert_eq(calls.phase, "paused")
			helpers.assert_eq(#calls.resume_tokens, 0)
			helpers.assert_eq(calls.log_count("success", "remained PAUSED for the latest user intent"), 1)
			helpers.assert_eq(calls.log_count("success", "activated after local input preparation"), 0)
			helpers.assert_eq(notified, 1)
		end)
	end)

	helpers.it("succeeds even when the ready notice raises", function()
		with_remap(nil, function(remap, calls, ports)
			ports.lifecycle.notify_ready = function() error("no notifier") end
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
			helpers.assert_eq(calls.log_count("error", "ready notification failed after activation"), 1)
		end)
	end)

	helpers.it("answers every caller although one of them raises", function()
		with_remap(nil, function(remap, calls)
			local on_done, answers = recorder()
			remap.regenerate(function() error("closed window") end)
			remap.regenerate(on_done)
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
			helpers.assert_eq(calls.log_count("error", "regenerate callback failed"), 1)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Owned Runtime =======
-- ================================
-- ================================

helpers.describe("starting Ergopti's own runtime", function()
	--- Runs a scenario on the owned runtime.
	--- @param options table|nil Options of the scenario.
	--- @param body function Receives (remap, calls, ports, owner).
	local function with_owned(options, body)
		with_remap(options, function(remap, calls, ports)
			local owner = { peer_requests = {}, admitted = function() return true end }
			function owner.ensure_peers(on_ready)
				owner.peer_requests[#owner.peer_requests + 1] = on_ready
				owner.written_first = owner.written == true
				return true
			end
			ports.generator.deploy_owned_config = function() owner.written = true; return true, "ok" end
			remap._owned.paths = { RUNTIME_OWNED = "shared" }
			remap._owned.owner = owner
			body(remap, calls, ports, owner)
		end)
	end

	helpers.it("waits for its processes, started once the rules are on disk", function()
		with_owned(nil, function(remap, calls, _, owner)
			local on_done, answers = recorder()
			helpers.assert_eq(remap.regenerate(on_done), true)
			helpers.assert_eq(#owner.peer_requests, 1)
			helpers.assert_true(owner.written_first)
			helpers.assert_eq(#calls.start_callbacks, 0, "no worker starts before its processes")
			owner.peer_requests[1](true)
			acknowledge(calls)
			assert_answered(answers, true, "resumed")
		end)
	end)

	helpers.it("names what its processes lack, and starts no worker", function()
		with_owned(nil, function(remap, calls, _, owner)
			local on_done, answers = recorder()
			remap.regenerate(on_done)
			owner.peer_requests[1](false, "runtime_not_installed")
			assert_answered(answers, false, "owned-runtime-runtime_not_installed")
			helpers.assert_eq(calls.log_count("warn", "waits on the user"), 1)
			helpers.assert_eq(#calls.start_callbacks, 0)
		end)
	end)

	helpers.it("answers once when the worker is refused after its processes", function()
		for label, case in pairs({
			["refused"] = { start = function() return false end, reason = "activation-request-rejected", duplicates = 0 },
			["accepted"] = { start = function(on_ready) on_ready(false, "worker-lost"); return true end,
				reason = "worker-lost", duplicates = 0 },
		}) do
			with_owned(nil, function(remap, calls, ports, owner)
				ports.lease.start_paused = case.start
				local on_done, answers = recorder()
				helpers.assert_eq(remap.regenerate(on_done), true, label)
				owner.peer_requests[1](true)
				assert_answered(answers, false, case.reason, label)
				helpers.assert_eq(calls.log_count("warn", "Duplicate"), case.duplicates, label)
			end)
		end
	end)
end)
