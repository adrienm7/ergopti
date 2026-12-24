--- tests/unit/ai/ui/menu/root/test_switch_requirements.lua

--- ==============================================================================
--- MODULE: AI Switch Runtime And Requirements
--- DESCRIPTION:
--- Once the AI is on, MLX settles its runtime first, then the model is checked.
--- The user is told once, a refusal turns the AI back off, and a pause keeps the
--- work for the resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

local STOPPED = "LLM activation failed (%s); restoring disabled state."

--- Raises a plain message, without a source position.
local function raising(message)
	return function() error(message, 0) end
end

--- Runs a case over a switched-off menu, built once.
--- @param backend string
--- @param callback function Receives the world.
--- @param options table|nil Further with_root options.
local function with_backend(backend, callback, options)
	options = options or {}
	options.state = options.state or {}
	options.state.llm_backend = backend
	with_root(options, function(world)
		world.build()
		world.forget()
		callback(world)
	end)
end

--- Asserts that the AI is on and that the user was told once.
local function assert_published(world)
	helpers.assert_eq(world.state.llm_enabled, true)
	helpers.assert_eq(world.calls("notify"), { { "notify.llm_enabled", "notify.llm_suggestions", n = 2 } })
	helpers.assert_eq(world.logged("error"), {})
end

--- Asserts that the AI went back off for one reason, without telling it was on.
local function assert_compensated(world, reason, before)
	helpers.assert_eq(world.state.llm_enabled, false)
	helpers.assert_eq(world.count("notify"), 0)
	helpers.assert_eq(world.order({ "save_prefs", "update_menu" }), { "save_prefs", "save_prefs", "update_menu" })
	local errors = { STOPPED:format(reason) }
	if before then table.insert(errors, 1, before) end
	helpers.assert_eq(world.logged("error"), errors)
	helpers.assert_eq(world.idle(), true)
end





-- ==============================
-- ==============================
-- ======= 1/ MLX Runtime =======
-- ==============================
-- ==============================

helpers.describe("AI switch MLX runtime", function()
	helpers.it("settles the runtime, checks the model, then tells the user", function()
		with_backend("mlx", function(world)
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.last("install.select")[1], "mlx")
			helpers.assert_eq(world.count("models.check_requirements"), 0)
			helpers.assert_eq(world.count("notify"), 0)
			helpers.assert_eq(world.count("probe.request"), 0)
			helpers.assert_eq(world.logged("info")[3], "Activating LLM — settling the mlx runtime first.")
			helpers.assert_eq(world.last("install.select")[2](true), true)
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			assert_published(world)
			helpers.assert_eq(world.count("install.select"), 1)
			helpers.assert_eq(world.last("install.select")[2](false), false, "a second settlement changes nothing")
			assert_published(world)
		end)
	end)

	helpers.it("answers with a runtime that settles at once", function()
		with_backend("mlx", function(world)
			world.answers["install.select"] = function(_, on_complete)
				helpers.assert_eq(on_complete(true), true)
				helpers.assert_eq(world.count("models.check_requirements"), 0, "the runtime is not accepted yet")
				return true
			end
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			assert_published(world)
		end)
	end)

	helpers.it("turns the AI back off when the runtime fails", function()
		with_backend("mlx", function(world)
			world.toggle()
			helpers.assert_eq(world.last("install.select")[2]("installed"), false)
			assert_compensated(world, "runtime bootstrap reported failure")
			helpers.assert_eq(world.count("models.check_requirements"), 0)
		end)
		with_backend("mlx", function(world)
			world.answers["install.select"] = function(_, on_complete) on_complete(false); return true end
			helpers.assert_eq(world.toggle(), false)
			assert_compensated(world, "runtime bootstrap reported failure")
		end)
	end)

	helpers.it("turns the AI back off when the runtime is refused or declined", function()
		for _, case in ipairs({ { false }, { "queued" }, { function(_, on_complete) on_complete(true); return nil end },
			{ raising("no uv"), "pcall 'runtime_install_offer.select' failed: no uv" } }) do
			with_backend("mlx", function(world)
				world.answers["install.select"] = case[1]
				helpers.assert_eq(world.toggle(), false)
				assert_compensated(world, "runtime selection refused or declined", case[2])
				helpers.assert_eq(world.count("models.check_requirements"), 0)
			end)
		end
	end)

	helpers.it("says when the AI cannot be stored as off again", function()
		with_backend("mlx", function(world)
			local saves = 0
			world.answers["save_prefs"] = function() saves = saves + 1; return saves == 1 end
			world.answers["install.select"] = false
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.logged("error"), { STOPPED:format("runtime selection refused or declined"),
				"LLM preference persistence was refused; previous state restored.",
				"Could not persist the compensating LLM disable after activation failure." })
			helpers.assert_eq(world.count("update_menu"), 1)
		end)
	end)

	helpers.it("drops a runtime that settles for another state", function()
		for _, change in ipairs({ function(world) world.state.llm_backend = "ollama" end,
			function(world) world.state.llm_enabled = false end,
			function(world) world.toggle() end }) do
			with_backend("mlx", function(world)
				world.toggle()
				local settle = world.last("install.select")[2]
				change(world)
				world.forget()
				helpers.assert_eq(settle(true), true)
				helpers.assert_eq(world.order({ "models.check_requirements", "save_prefs", "notify" }), {})
				helpers.assert_eq(world.logged("error"), {})
			end)
		end
	end)

	helpers.it("needs no check without a model", function()
		for _, model in ipairs({ "", false }) do
			with_backend("mlx", function(world)
				world.state.llm_model = model or nil
				world.toggle()
				helpers.assert_eq(world.last("install.select")[2](true), true)
				helpers.assert_eq(world.count("models.check_requirements"), 0)
				assert_published(world)
				helpers.assert_eq(world.idle(), true)
			end)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Requirements =======
-- ===============================
-- ===============================

helpers.describe("AI switch model requirements", function()
	helpers.it("checks the stored model and tells the user without waiting for it", function()
		with_backend("api", function(world)
			helpers.assert_eq(world.toggle(), true)
			local check = world.last("models.check_requirements")
			helpers.assert_eq(check[1], "gemma")
			helpers.assert_true(check[4].requirement_owner == world.requirement_owner)
			helpers.assert_eq(check[4].reports_unreachable, true)
			helpers.assert_eq(check[4].is_current(), true)
			assert_published(world)
			helpers.assert_eq(world.idle(), false)
			helpers.assert_eq(check[2](), true)
			helpers.assert_eq(check[4].is_current(), false)
			helpers.assert_eq(world.idle(), true)
			assert_published(world)
			helpers.assert_eq(check[2](), false)
			helpers.assert_eq(check[3]("late"), false)
			assert_published(world)
		end)
	end)

	helpers.it("ends on a check that settles at once", function()
		with_backend("api", function(world)
			world.answers["models.check_requirements"] = function(_, on_success)
				helpers.assert_eq(on_success(), true)
				helpers.assert_eq(world.count("notify"), 0, "the check is not accepted yet")
				return true
			end
			helpers.assert_eq(world.toggle(), true)
			assert_published(world)
			helpers.assert_eq(world.idle(), true)
		end)
	end)

	helpers.it("keeps the AI on, untold, when the check is cancelled", function()
		with_backend("api", function(world)
			world.answers["models.check_requirements"] = function(_, _, on_cancel)
				helpers.assert_eq(on_cancel("declined"), true)
				return true
			end
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.count("notify"), 0)
			helpers.assert_eq(world.idle(), true)
		end)
		with_backend("api", function(world)
			world.toggle()
			helpers.assert_eq(world.last("models.check_requirements")[3]("declined"), true)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.idle(), true)
			helpers.assert_eq(world.count("unreachable.offer"), 0)
		end)
	end)

	helpers.it("turns the AI back off when the check is refused or raises", function()
		for _, case in ipairs({ { false }, { "queued" }, { function(_, on_success) on_success(); return nil end },
			{ function(_, _, on_cancel) on_cancel("stale"); return nil end },
			{ raising("no disk"), "pcall 'models_mgr.check_requirements' failed: no disk" } }) do
			with_backend("api", function(world)
				world.answers["models.check_requirements"] = case[1]
				helpers.assert_eq(world.toggle(), false)
				assert_compensated(world, "requirements dispatch refused", case[2])
			end)
		end
	end)

	helpers.it("logs a refresh that raises after turning the AI back off", function()
		with_backend("api", function(world)
			world.answers["models.check_requirements"] = false
			world.answers["update_menu"] = raising("no tray")
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.logged("error")[2],
				"pcall 'update_menu after activation compensation' failed: no tray")
		end)
	end)

	helpers.it("offers the fixes, as a notice, for a server that never answered", function()
		for _, sync in ipairs({ true, false }) do
			with_backend("api", function(world)
				if sync then
					world.answers["models.check_requirements"] = function(_, _, on_cancel)
						on_cancel("ollama-unreachable")
						return true
					end
				end
				helpers.assert_eq(world.toggle(), true)
				if not sync then
					helpers.assert_eq(world.last("models.check_requirements")[3]("ollama-unreachable"), true)
				end
				helpers.assert_eq(world.state.llm_enabled, false)
				helpers.assert_eq(world.logged("warn"), { "LLM activation stopped (Ollama does not answer at its "
					.. "endpoint); restoring disabled state." })
				helpers.assert_eq(world.logged("error"), {})
				helpers.assert_eq(world.count("unreachable.offer"), 1)
				local request = world.last("unreachable.offer")[1]
				helpers.assert_eq({ request.automatic, request.unconfirmed }, { true, false })
				helpers.assert_eq(world.idle(), true)
			end)
		end
	end)

	helpers.it("leaves the state alone when a check settles for another one", function()
		for _, settle in ipairs({ function(check) return check[2]() end,
			function(check) return check[3]("ollama-unreachable") end }) do
			with_backend("api", function(world)
				world.toggle()
				local check = world.last("models.check_requirements")
				world.state.llm_backend = "ollama"
				world.forget()
				helpers.assert_eq(check[4].is_current(), false)
				helpers.assert_eq(settle(check), true)
				helpers.assert_eq(world.order({ "save_prefs", "notify", "unreachable.offer" }), {})
				helpers.assert_eq(world.state.llm_enabled, true)
			end)
		end
	end)

	helpers.it("leaves a check refused for another state alone", function()
		with_backend("api", function(world)
			world.answers["models.check_requirements"] = function() world.state.llm_enabled = false; return false end
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.count("save_prefs"), 1)
			helpers.assert_eq(world.count("notify"), 0)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("waits for a fresh check when the current one went stale", function()
		with_backend("api", function(world)
			world.toggle()
			helpers.assert_eq(world.last("models.check_requirements")[3]("stale"), true)
			helpers.assert_eq(world.idle(), false)
			world.forget()
			world.pause_owner.pause()
			helpers.assert_eq(world.pause_owner.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			world.last("models.check_requirements")[2]()
			helpers.assert_eq(world.idle(), true)
		end)
		with_backend("api", function(world)
			world.answers["models.check_requirements"] = function(_, _, on_cancel) on_cancel("stale"); return true end
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.count("notify"), 0)
			helpers.assert_eq(world.idle(), false)
			world.answers["models.check_requirements"] = nil
			world.pause_owner.pause()
			helpers.assert_eq(world.pause_owner.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 2)
			assert_published(world)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Pause And Resume =======
-- ===================================
-- ===================================

helpers.describe("AI switch work across a pause", function()
	helpers.it("continues after the resume with a runtime that settled", function()
		with_backend("mlx", function(world)
			world.toggle()
			world.pause()
			helpers.assert_eq(world.last("install.select")[2](true), true)
			helpers.assert_eq(world.count("models.check_requirements"), 0)
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			helpers.assert_eq(world.count("install.select"), 1)
			assert_published(world)
		end)
	end)

	helpers.it("turns the AI off after the resume for a runtime that failed", function()
		with_backend("mlx", function(world)
			world.toggle()
			world.pause()
			world.last("install.select")[2](false)
			helpers.assert_eq(world.state.llm_enabled, true)
			world.resume()
			helpers.assert_eq(world.state.llm_enabled, false)
			helpers.assert_true(world.has_log("error", STOPPED:format("runtime bootstrap reported failure")))
		end)
	end)

	helpers.it("keeps waiting for a runtime that is still installing", function()
		with_backend("mlx", function(world)
			world.toggle()
			world.pause()
			world.resume()
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.logged("error"), {})
			helpers.assert_eq(world.count("models.check_requirements"), 0)
			helpers.assert_eq(world.last("install.select")[2](true), true)
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			assert_published(world)
		end)
	end)

	helpers.it("checks the model again after the resume, telling the user once", function()
		with_backend("api", function(world)
			world.toggle()
			world.pause()
			local first = world.last("models.check_requirements")
			helpers.assert_eq(first[4].is_current(), false)
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 2)
			helpers.assert_eq(first[2](), false, "the check from before the pause is over")
			helpers.assert_eq(first[3]("ollama-unreachable"), false)
			helpers.assert_eq(world.idle(), false)
			world.last("models.check_requirements")[2]()
			helpers.assert_eq(world.idle(), true)
			assert_published(world)
		end)
	end)

	helpers.it("ends after the resume on a check that settled during the pause", function()
		with_backend("api", function(world)
			world.toggle()
			world.pause()
			helpers.assert_eq(world.last("models.check_requirements")[2](), true)
			helpers.assert_eq(world.idle(), false)
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			helpers.assert_eq(world.idle(), true)
			assert_published(world)
		end)
	end)

	helpers.it("ends after the resume on a check that was cancelled during the pause", function()
		with_backend("api", function(world)
			world.toggle()
			world.pause()
			helpers.assert_eq(world.last("models.check_requirements")[3]("declined"), true)
			world.resume()
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.idle(), true)
			helpers.assert_eq(world.count("unreachable.offer"), 0)
		end)
	end)

	helpers.it("offers the fixes after the resume for a server found silent during the pause", function()
		with_backend("api", function(world)
			world.toggle()
			world.pause()
			world.last("models.check_requirements")[3]("ollama-unreachable")
			helpers.assert_eq(world.count("unreachable.offer"), 0)
			helpers.assert_eq(world.state.llm_enabled, true)
			world.resume()
			helpers.assert_eq(world.state.llm_enabled, false)
			helpers.assert_eq(world.last("unreachable.offer")[1].automatic, true)
		end)
	end)

	helpers.it("checks again after the resume when the pause made the check stale", function()
		with_backend("api", function(world)
			world.toggle()
			world.pause()
			world.last("models.check_requirements")[3]("stale")
			helpers.assert_eq(world.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 2)
		end)
	end)

	helpers.it("keeps the running check when the pause was given up", function()
		with_backend("api", function(world)
			world.toggle()
			local check = world.last("models.check_requirements")
			world.pause_owner.pause()
			helpers.assert_eq(world.pause_owner.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 1)
			helpers.assert_eq(check[4].is_current(), true)
			world.answers["models.pause_requirements"] = function() return true, true end
			world.pause_owner.pause()
			helpers.assert_eq(world.pause_owner.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 2, "a check the pause stopped runs again")
		end)
	end)

	helpers.it("forgets the work of an AI that was turned off or moved to another backend", function()
		for key, value in pairs({ llm_enabled = false, llm_backend = "mlx" }) do
			with_backend("api", function(world)
				world.toggle()
				world.pause()
				world.state[key] = value
				helpers.assert_eq(world.resume(), true)
				helpers.assert_eq(world.count("models.check_requirements"), 1)
				helpers.assert_eq(world.count("save_prefs"), 1)
				helpers.assert_eq(world.idle(), true)
			end)
			with_backend("api", function(world)
				world.toggle()
				world.pause_owner.pause()
				world.state[key] = value
				helpers.assert_eq(world.pause_owner.resume(), true, "a pause given up accepts it too")
				helpers.assert_eq(world.idle(), true)
			end)
		end
	end)

	helpers.it("checks again when a pause arrives inside a refused check", function()
		for _, committed in ipairs({ true, false }) do
			with_backend("api", function(world)
				world.answers["models.check_requirements"] = function(_, on_success)
					on_success()
					if committed then world.pause() else world.pause_owner.pause() end
					return false
				end
				helpers.assert_eq(world.toggle(), true)
				helpers.assert_eq(world.count("notify"), 0)
				helpers.assert_eq(world.state.llm_enabled, true)
				world.answers["models.check_requirements"] = nil
				helpers.assert_eq(committed and world.resume() or world.pause_owner.resume(), true)
				helpers.assert_eq(world.count("models.check_requirements"), 2, "a refused check never counts")
				assert_published(world)
			end)
		end
	end)

	helpers.it("starts no check when the pause arrives while the switch is stored", function()
		with_backend("api", function(world)
			world.answers["save_prefs"] = function() world.pause(); return true end
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.count("models.check_requirements"), 0)
			helpers.assert_eq(world.count("notify"), 0)
			helpers.assert_true(world.has_log("debug", "Discarding stale LLM activation completion."))
		end)
	end)

	helpers.it("answers a pause given up with the state of the work it kept", function()
		with_backend("mlx", function(world)
			world.toggle()
			world.pause_owner.pause()
			helpers.assert_eq(world.pause_owner.resume(), true, "the runtime still installs")
			world.pause_owner.pause()
			world.last("install.select")[2](true)
			helpers.assert_eq(world.pause_owner.resume(), true)
			helpers.assert_eq(world.count("models.check_requirements"), 1)
		end)
		for _, settle in ipairs({ function(check) check[2]() end, function(check) check[3]("declined") end,
			function(check) check[3]("ollama-unreachable") end }) do
			with_backend("api", function(world)
				world.toggle()
				world.pause_owner.pause()
				settle(world.last("models.check_requirements"))
				helpers.assert_eq(world.pause_owner.resume(), true)
				helpers.assert_eq(world.idle(), true)
			end)
		end
	end)
end)
