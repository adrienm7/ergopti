--- tests/unit/ai/ui/menu/root/test_switch_pause.lua

--- ==============================================================================
--- MODULE: AI Switch Across A Pause
--- DESCRIPTION:
--- A pause suspends the runtime and the model check of an AI that was just
--- switched on. The resume continues from what settled meanwhile, and forgets
--- the work when the switch or the backend changed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cases = require("tests.support.ai.ui.menu.switch_cases")

local with_backend, assert_published = Cases.with_backend, Cases.assert_published





-- ===================================
-- ===================================
-- ======= 1/ Pause And Resume =======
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
			helpers.assert_eq(world.logged("error"), { "LLM activation failed (runtime bootstrap reported failure); restoring disabled state." })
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
end)

helpers.describe("AI switch check settled during a pause", function()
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
end)





-- =================================
-- =================================
-- ======= 2/ Crossed Pauses =======
-- =================================
-- =================================

helpers.describe("AI switch pause given up or crossed", function()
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
end)

helpers.describe("AI switch pause inside the switch", function()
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
