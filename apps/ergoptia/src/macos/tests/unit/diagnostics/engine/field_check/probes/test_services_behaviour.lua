--- tests/unit/diagnostics/engine/field_check/probes/test_services_behaviour.lua

--- ==============================================================================
--- MODULE: Field Check Probes, Services Behaviour
--- DESCRIPTION:
--- Drives the launcher role, helper read and local AI probes
--- over scripted ports: whole ordered step lists, exact port calls and both
--- sides of every decision.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")
local Probes = require("diagnostics.engine.field_check.probes")
local Driver = require("tests.support.diagnostics.probe_driver")
local probe_signed = Driver.probe_signed
local probe = Driver.probe
local step = Driver.step
local with = Driver.with
local CODESIGN = "/usr/bin/codesign"





-- =================================
-- =================================
-- ======= 1/ Launcher roles =======
-- =================================
-- =================================

--- @param world table launcher, usage, worker, hits.
--- @return table ports
local function launcher_ports(world)
	world.events = {}
	local function event(text) world.events[#world.events + 1] = text end
	return {
		launcher = function() return world.launcher end,
		exec = function(executable, args, timeout_s, callback)
			event(executable .. " " .. table.concat(args, " ") .. " @" .. timeout_s)
			callback(world.usage)
		end,
		loopback_server = function(path, callback)
			event("serve " .. path)
			callback({
				port = 80,
				hits = function()
					event("hits")
					return world.hits
				end,
				stop = function() event("stop") end,
			})
		end,
		exec_input = function(executable, args, _, timeout_s, callback)
			event(executable .. " " .. table.concat(args, " ") .. " @" .. timeout_s)
			callback(world.worker[1], world.worker[2])
		end,
	}
end

--- World with helper.
local function world_with(code, stdout, hits)
	return { launcher = "/L", usage = 64, worker = { code, stdout }, hits = hits }
end

helpers.describe("field probes: launcher roles steps", function()
	helpers.it("reports every step and stops the server after reading its hits", function()
		local world = world_with(0, "", 1)
		local lines, seen = probe("launcher_roles", launcher_ports(world))
		helpers.assert_eq(lines, {
			"launcher_present|pass|yes", "http_worker_usage|pass|usage_refused",
			"http_worker_request|info|args_4:bytes_" .. #Probes.loopback_request(80),
			"http_worker_loopback|pass|http_unread",
		})
		helpers.assert_eq(world.events, {
			"/L --managed-http-worker @10", "serve " .. Probes.LOOPBACK_PATH, "/L --managed-http-worker 5 5 @10",
			"hits", "stop",
		})
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("decides the loopback verdict from exit, stage and hits", function()
		local stage = '{"native_refusal_stage":"native_x","status":407}'
		for _, case in ipairs({
			{ 0, stage, 1, "pass|http_407" },
			{ 0, "", 2, "fail|exit_0:hits_2" },
			{ 0, "", 0, "fail|exit_0:not_reached" },
			{ 2, "", 1, "fail|exit_2:hits_1" },
			{ 2, stage, 0, "fail|exit_2:native_x" },
			{ 0, stage, 2, "fail|exit_0:native_x" },
		}) do
			local ports = launcher_ports(world_with(case[1], case[2], case[3]))
			helpers.assert_eq(step("launcher_roles", ports, "http_worker_loopback"), case[4], case[4])
		end
	end)

	helpers.it("fails and settles when the loopback server cannot bind", function()
		local ports = launcher_ports(world_with(0, "", 1))
		ports.loopback_server = function(_, callback) callback(nil) end
		helpers.assert_eq(step("launcher_roles", ports, "http_worker_loopback"), "fail|server_refused")
	end)

	helpers.it("skips both role steps without a launcher", function()
		local world = {}
		local lines, seen = probe("launcher_roles", launcher_ports(world))
		helpers.assert_eq(lines, {
			"launcher_present|fail|unresolved", "http_worker_usage|skip|no_launcher",
			"http_worker_loopback|skip|no_launcher",
		})
		helpers.assert_eq(seen.finished, 1)
		helpers.assert_eq(world.events, {})
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Helper reads =======
-- ===============================
-- ===============================

helpers.describe("field probes: helper reads", function()
	helpers.it("ignores the host lines of a helper that exited in error", function()
		local output = ""
		for key in pairs(Identifiers.hosts) do
			output = output .. "step host_" .. key .. " pass http_200\n"
		end
		local lines, seen = probe("network_hosts", { host_heads = function(callback) callback(1, output) end })
		helpers.assert_true(#lines > 0)
		for _, line in ipairs(lines) do helpers.assert_true(line:find("|fail|no_answer", 1, true) ~= nil, line) end
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("ignores the blob lines of a helper that exited in error", function()
		local lines, seen = probe("ollama_blob_host", {
			smallest_ollama_model = function() return { runtime_name = "m" } end,
			blob_host = function(_, callback) callback(1, "step blob_host pass x\nstep blob_range info y\n") end,
		})
		helpers.assert_eq(lines, { "blob_manifest|fail|no_answer", "blob_host|fail|no_answer" })
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("skips both blob steps without a model and settles", function()
		local lines, seen = probe("ollama_blob_host", { smallest_ollama_model = function() return nil end })
		helpers.assert_eq(lines, { "blob_manifest|skip|no_catalogue_model", "blob_host|skip|no_catalogue_model" })
		helpers.assert_eq(seen.finished, 1)
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Local AI =======
-- ===========================
-- ===========================

--- @param world table facts, codesign, listed, model, answer.
--- @return table ports
local function ai_ports(world)
	return {
		ai_facts = function() return world.facts end,
		exec = function(executable, args, timeout_s, callback)
			world.command = executable .. " " .. table.concat(args, " ") .. " @" .. timeout_s
			callback(world.codesign[1], world.codesign[2], world.codesign[3])
		end,
		ollama_refresh = function(callback) callback(world.listed) end,
		ollama_installed_model = function() return world.model end,
		ollama_predict = function(_, _, callback) callback(world.answer[1], world.answer[2], world.answer[3]) end,
	}
end

--- Runs the local AI probe over a world.
--- @return table lines, table seen, table texts
local function ai(world, cause)
	return probe_signed("ai_local", ai_ports(world), cause)
end

--- Ai world helper.
local function ai_world()
	return { facts = { ollama_path = "/o", mlx_runtime = false, mlx_installed = 0 }, codesign = { 0 },
		listed = true, model = "m", answer = { true } }
end

helpers.describe("field probes: local AI steps", function()
	helpers.it("reports every step in order", function()
		local world = ai_world()
		local lines, seen = ai(world)
		helpers.assert_eq(lines, {
			"mlx_runtime|info|absent", "mlx_models_installed|info|0", "ollama_binary|pass|signature_valid",
			"ollama_listing|pass|listed", "ollama_installed|info|yes", "ollama_prediction|pass|0ms",
		})
		helpers.assert_eq(world.command, CODESIGN .. " --verify --strict --verbose=2 /o @10")
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("names a failed signature from both streams", function()
		local world = ai_world()
		world.codesign = { 2, "out", "err" }
		local _, seen, texts = ai(world, "not_signed")
		helpers.assert_eq(seen.values.ollama_binary, "fail|exit_2:not_signed")
		helpers.assert_eq(texts, { "out\nerr" })
		_, seen = ai(world)
		helpers.assert_eq(seen.values.ollama_binary, "fail|exit_2:unclassified")
		world.codesign = {}
		_, seen = ai(world, "not_signed")
		helpers.assert_eq(seen.values.ollama_binary, "fail|timeout")
	end)

	helpers.it("names an unexplained refused prediction", function()
		local world = ai_world()
		world.answer = { false }
		local _, seen = ai(world)
		helpers.assert_eq(seen.values.ollama_prediction, "fail|failed")
		helpers.assert_eq(seen.finished, 1)
	end)

	helpers.it("skips each unavailable stage with its own reason", function()
		local function tail(change)
			local lines = ai(with(ai_world(), change))
			return { (table.unpack or unpack)(lines, 3) }
		end
		helpers.assert_eq(tail({ facts = {} }), {
			"ollama_binary|skip|not_installed", "ollama_listing|skip|not_installed",
			"ollama_prediction|skip|not_installed",
		})
		helpers.assert_eq(tail({ listed = false }), {
			"ollama_binary|pass|signature_valid", "ollama_listing|skip|not_running",
			"ollama_prediction|skip|not_running",
		})
		helpers.assert_eq(tail({ model = false }), {
			"ollama_binary|pass|signature_valid", "ollama_listing|pass|listed",
			"ollama_installed|info|none_of_the_catalogue", "ollama_prediction|skip|no_installed_model",
		})
	end)

	helpers.it("settles once on each early stop", function()
		for _, change in ipairs({ { listed = false }, { model = false }, { facts = {} } }) do
			local _, seen = ai(with(ai_world(), change))
			helpers.assert_eq(seen.finished, 1)
		end
	end)
end)
