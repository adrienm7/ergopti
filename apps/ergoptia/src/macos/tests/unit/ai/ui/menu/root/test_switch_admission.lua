--- tests/unit/ai/ui/menu/root/test_switch_admission.lua

--- ==============================================================================
--- MODULE: AI Switch Ollama Admission
--- DESCRIPTION:
--- Switching the AI on with Ollama first asks the server its version, and only
--- the state that asked may use the answer. A pause keeps the click and asks
--- again after the resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cases = require("tests.support.ai.ui.menu.switch_cases")

local ORIGIN = "http://127.0.0.1:11435"
local GOOD = { ok = true, status = 200, body = '{"version":"0.17.1"}' }
local DOWN = { ok = false, status = 0 }

local raising, assert_off, assert_offered = Cases.raising, Cases.assert_off, Cases.assert_offered

--- Runs a case over a switched-off Ollama menu, built once.
local function with_ollama(callback, options) return Cases.with_backend("ollama", callback, options) end

-- What makes an answer stale: each one changes one identity or busies one owner
local STALE = {
	{ "stored backend", function(world) world.state.llm_backend = "mlx" end },
	{ "stored model", function(world) world.state.llm_model = "other" end },
	{ "stored switch", function(world) world.state.llm_enabled = true end },
	{ "server address", function(world) world.answers["ollama.get_base_url"] = "http://127.0.0.1:9" end },
	{ "live backend", function(world) world.runtime.backend = "mlx" end },
	{ "live model", function(world) world.runtime.model = "other" end },
	{ "unreadable backend", function(world) world.answers["engine.get_backend"] = raising("ollama") end },
	{ "unreadable model", function(world) world.answers["engine.get_current_model"] = raising("gemma") end },
	{ "busy prediction locks", function(world) world.answers["locks.scope_idle"] = false end },
	{ "busy switcher", function(world) world.answers["switcher.scope_idle"] = "idle" end },
	{ "busy backend panel", function(world) world.answers["backend.scope_idle"] = false end },
	{ "busy settings", function(world) world.answers["settings.scope_idle"] = false end },
	{ "unreadable profiles", function(world) world.answers["profiles.scope_idle"] = raising("lost") end },
	{ "busy startup", function(world) world.answers["startup.scope_idle"] = "idle" end },
	{ "unreadable startup", function(world) world.answers["startup.scope_idle"] = raising("lost") end },
	{ "busy engine", function(world) world.answers["engine.configuration_idle"] = "idle" end },
	{ "unreadable engine", function(world) world.answers["engine.configuration_idle"] = raising("lost") end },
}





-- ==================================
-- ==================================
-- ======= 1/ Version Receipt =======
-- ==================================
-- ==================================

helpers.describe("AI switch Ollama admission", function()
	helpers.it("switches on only once the server gave its version", function()
		with_ollama(function(world)
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.last("probe.request")[1], ORIGIN)
			helpers.assert_eq(world.order({ "probe.cancel", "probe.request" }), { "probe.cancel", "probe.request" })
			assert_off(world)
			helpers.assert_eq(world.idle(), false)
			world.last("probe.request")[2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.order({ "save_prefs", "models.check_requirements", "notify" }),
				{ "save_prefs", "models.check_requirements", "notify" })
			helpers.assert_eq(world.count("install.select"), 0, "a server that answers installs nothing")
			helpers.assert_eq(world.count("unreachable.offer"), 0)
		end)
	end)

	helpers.it("answers the click with what a synchronous version led to", function()
		with_ollama(function(world)
			world.answers["probe.request"] = function(_, on_result) on_result(GOOD); return true end
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.state.llm_enabled, true)
		end)
		with_ollama(function(world)
			world.answers["probe.request"] = function(_, on_result) on_result(GOOD); return true end
			world.answers["save_prefs"] = false
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.state.llm_enabled, false)
			helpers.assert_eq(world.idle(), true)
		end)
	end)

	helpers.it("keeps the AI off and offers the fixes for a server that does not answer", function()
		with_ollama(function(world)
			world.toggle()
			world.last("probe.request")[2](DOWN)
			assert_offered(world, "ollama_unreachable")
		end)
		with_ollama(function(world)
			world.answers["probe.request"] = function(_, on_result) on_result(DOWN); return true end
			world.answers["unreachable.offer"] = "offered"
			helpers.assert_eq(world.toggle(), false)
			world.answers["unreachable.offer"] = true
			helpers.assert_eq(world.toggle(), true)
		end)
	end)

	helpers.it("offers the fixes when the version cannot be asked", function()
		with_ollama(function(world)
			world.answers["probe.request"] = "sent"
			helpers.assert_eq(world.toggle(), true, "the offer is what the click led to")
			assert_offered(world, "version request refused")
		end)
	end)

	helpers.it("changes nothing while an earlier probe cannot be cancelled", function()
		with_ollama(function(world)
			world.answers["probe.cancel"] = false
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.count("probe.request"), 0)
			helpers.assert_eq(world.count("unreachable.offer"), 0)
		end)
	end)

	helpers.it("begins nothing while the pause state cannot be read", function()
		with_ollama(function(world)
			world.answers["control.get_pause_epoch"] = "unknown"
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.count("probe.request"), 0)
			helpers.assert_eq(world.idle(), true)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Stale Receipts =======
-- =================================
-- =================================

helpers.describe("AI switch stale admission", function()
	for _, case in ipairs(STALE) do
		helpers.it("drops an answer after a change: " .. case[1], function()
			with_ollama(function(world)
				world.toggle()
				local answer = world.last("probe.request")[2]
				case[2](world)
				world.forget()
				answer(GOOD)
				helpers.assert_eq(world.order({ "locks.apply_preference", "save_prefs", "unreachable.offer" }), {})
				helpers.assert_eq(world.logged("warn"), {})
				world.answers = {}
			end)
		end)
	end

	for _, name in ipairs({ "ollama.startup_idle", "ollama.provisioning_idle" }) do
		helpers.it("asks nothing while the Ollama owner is busy: " .. name, function()
			with_ollama(function(world)
				world.answers[name] = false
				helpers.assert_eq(world.toggle(), false)
				helpers.assert_eq(world.count("probe.request"), 0)
				helpers.assert_eq(world.count("unreachable.offer"), 0)
				world.answers[name] = nil
				helpers.assert_eq(world.idle(), true, "the refused click left nothing behind")
			end)
		end)
	end

	helpers.it("asks nothing when the live identity cannot be read at the click", function()
		for name, answer in pairs({ ["engine.get_backend"] = raising("ollama"),
			["engine.get_current_model"] = raising("gemma") }) do
			with_ollama(function(world)
				local reads = 0
				world.answers[name] = function()
					reads = reads + 1
					if reads == 1 then return answer() end
					return name == "engine.get_backend" and "ollama" or "gemma"
				end
				helpers.assert_eq(world.toggle(), false)
				helpers.assert_eq(reads, 2)
				helpers.assert_eq(world.count("probe.request"), 0)
			end)
		end
		with_ollama(function(world)
			world.answers["engine.get_current_model"] = 12
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.count("probe.request"), 0)
		end)
	end)

	helpers.it("frees the switch after a stale answer", function()
		with_ollama(function(world)
			world.toggle()
			world.answers["locks.scope_idle"] = false
			world.last("probe.request")[2](GOOD)
			world.answers["locks.scope_idle"] = nil
			helpers.assert_eq(world.idle(), true)
		end)
	end)

	helpers.it("lets a second click replace the first one's request", function()
		with_ollama(function(world)
			world.toggle()
			world.toggle()
			helpers.assert_eq(world.count("probe.cancel"), 2)
			local requests = world.calls("probe.request")
			requests[1][2](GOOD)
			assert_off(world)
			helpers.assert_eq(world.idle(), false, "the second request still runs")
			requests[2][2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Pause And Resume =======
-- ===================================
-- ===================================

helpers.describe("AI switch admission across a pause", function()
	helpers.it("asks again after the resume and drops the paused answer", function()
		with_ollama(function(world)
			world.toggle()
			world.answers["probe.is_pending"] = true
			helpers.assert_eq(world.pause(), true)
			helpers.assert_eq(world.last("models.pause_requirements"), { world.requirement_owner, n = 1 })
			world.last("probe.request")[2](GOOD)
			assert_off(world)
			helpers.assert_eq(world.idle(), false, "the click is kept for the resume")
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.count("probe.request"), 2)
			world.last("probe.request")[2](GOOD)
			helpers.assert_eq(world.state.llm_enabled, true)
		end)
	end)

	helpers.it("refuses the pause while the probe or the requirement cannot stop", function()
		for _, case in ipairs({
			{ "probe.cancel", false, "false" },
			{ "models.pause_requirements", "stopping", "false" },
			{ "models.pause_requirements", raising("no join"), "false" },
		}) do
			with_ollama(function(world)
				world.toggle()
				world.forget()
				world.answers[case[1]] = case[2]
				helpers.assert_eq(world.pause_owner.pause(), false)
				helpers.assert_eq(world.logged("error"), type(case[2]) == "function"
					and { "LLM activation requirement-task join raised: no join <traceback>" } or {})
			end)
		end
	end)

	helpers.it("needs only the probe to stop when there is no requirement owner", function()
		with_ollama(function(world)
			helpers.assert_eq(world.pause_owner.pause(), true)
			world.answers["probe.cancel"] = "later"
			helpers.assert_eq(world.pause_owner.pause(), false)
			helpers.assert_eq(world.count("models.pause_requirements"), 0)
		end, { answers = { ["models.create_requirement_owner"] = false } })
	end)

	helpers.it("refuses the pause without the requirement join", function()
		with_ollama(function(world)
			world.models.pause_requirements = nil
			helpers.assert_eq(world.pause_owner.pause(), false)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("forgets a click whose backend changed while paused", function()
		with_ollama(function(world)
			world.toggle()
			world.pause()
			world.state.llm_backend = "mlx"
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.count("probe.request"), 1)
			assert_off(world)
			helpers.assert_eq(world.idle(), true)
		end)
	end)
end)

