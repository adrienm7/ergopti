--- tests/unit/ai/ui/menu/backend/test_panel_rollback.lua

--- ==============================================================================
--- MODULE: Backend Panel Refusals And Compensation
--- DESCRIPTION:
--- Every boundary of a backend transition can refuse. These cases pin what is
--- compensated, in which order, what is retained for a retry and what the log
--- says about it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.backend_panel_world")

local ROW = World.ROW
local SUCCESSOR = "Backend successor transaction refused: false."

--- Runs a scenario over built rows starting on one backend.
local function from(backend, scenario)
	World.run({ backend = backend }, function(world, panel)
		world.build()
		scenario(world, panel)
	end)
end

--- Asserts that a refused selection left the previous backend everywhere.
local function unchanged(world, panel, backend)
	helpers.assert_eq(world.state.llm_backend, backend)
	helpers.assert_eq(world.runtime, backend)
	helpers.assert_eq(world.persisted, backend)
	helpers.assert_eq(panel.scope_idle(), true)
end

--- Refuses the API publication at the menu, with a queued rollback refusal.
local function refuse(world, results)
	for port, queue in pairs(results) do world.results[port] = queue end
	helpers.assert_eq(world.rows[ROW.api].action(), false)
end





-- ================================
-- ================================
-- ======= 1/ Preflight ===========
-- ================================
-- ================================

helpers.describe("backend panel preflight", function()
	helpers.it("refuses without a readable core backend", function()
		local shown = { [""] = "", [7] = "7", throw = "injected get_backend", ["nil"] = "nil" }
		for _, answer in ipairs({ "", 7, "throw", "nil" }) do
			from("ollama", function(world)
				world.results.get_backend = { answer }
				helpers.assert_eq(world.click("api"), false)
				helpers.assert_eq(world.journal, { "get_backend" })
				local message = world.logged("error")[1]
				if answer == "throw" then
					helpers.assert_true(message:find(shown[answer], 1, true) ~= nil)
				else
					helpers.assert_eq(message, "Cannot snapshot the core backend: " .. shown[answer] .. ".")
				end
			end)
		end
		from("ollama", function(world)
			world.engine.get_backend = nil
			helpers.assert_eq(world.click("api"), false)
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.logged("error"),
				{ "Cannot snapshot the core backend: getter is unavailable." })
		end)
	end)

	helpers.it("restores the state a preference writer rewrote, accepted or not", function()
		for _, verdict in ipairs({ true, false }) do
			from("ollama", function(world, panel)
				local rewritten = false
				world.hooks.save = function()
					if not rewritten then
						rewritten = true
						world.state.llm_backend = "scribbled"
					end
				end
				local seen
				world.hooks.set_backend = function() seen = seen or world.state.llm_backend end
				world.results.save = { verdict }
				helpers.assert_eq(world.click("api"), verdict)
				helpers.assert_eq(seen, verdict and "ollama" or nil)
				helpers.assert_eq(world.state.llm_backend, verdict and "api" or "ollama")
				helpers.assert_eq(panel.scope_idle(), true)
			end)
		end
	end)

	helpers.it("names a missing preference writer", function()
		World.run({ backend = "ollama" }, function(world)
			world.ctx.save_prefs = nil
			world.build()
			helpers.assert_eq(world.click("api"), false)
			helpers.assert_eq(world.journal, { "get_backend" })
			helpers.assert_eq(world.logged("error"),
				{ "Backend preference preflight refused because its callback is unavailable." })
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 2/ Publication Refusals ===========
-- ===========================================
-- ===========================================

helpers.describe("backend panel publication refusals", function()
	helpers.it("compensates runtime, then preferences, after a refused save", function()
		from("ollama", function(world, panel)
			world.results.save = { "ok", false }
			helpers.assert_eq(world.click("api"), false)
			helpers.assert_eq(world.journal, {
				"get_backend", "save:ollama", "set_backend:api", "save:api",
				"set_backend:ollama", "save:ollama", "set_backend:ollama",
			})
			unchanged(world, panel, "ollama")
		end)
	end)

	helpers.it("restores label and menu after a refused menu publication", function()
		from("ollama", function(world, panel)
			world.results.update_menu = { false }
			helpers.assert_eq(world.click("api"), false)
			helpers.assert_eq(world.journal, {
				"get_backend", "save:ollama", "set_backend:api", "save:api", "get_backend",
				"reset_health", "get_backend", "set_label:API 🌐", "load_api_entries",
				"update_menu:api", "set_backend:ollama", "save:ollama", "set_backend:ollama",
				"set_label:Ollama 🦙", "update_menu:ollama",
			})
			unchanged(world, panel, "ollama")
		end)
	end)

	helpers.it("compensates when the identity or the state moves under the save", function()
		local drifts = {
			{ at = "save", drift = function(world) world.runtime = "mlx" end },
			{ at = "save", drift = function(world) world.state.llm_backend = "mlx" end },
			{ at = "reset_health", drift = function(world) world.runtime = "mlx" end },
			{ at = "reset_health", drift = function(world) world.state.llm_backend = "mlx" end },
		}
		for _, case in ipairs(drifts) do
			from("ollama", function(world, panel)
				local saves = 0
				world.hooks.save = function() saves = saves + 1 end
				local hook = world.hooks[case.at]
				local done = false
				world.hooks[case.at] = function()
					if hook then hook() end
					if not done and (case.at ~= "save" or saves == 2) then
						done = true
						case.drift(world)
					end
				end
				helpers.assert_eq(world.click("api"), false)
				unchanged(world, panel, "ollama")
				if case.at == "save" then
					for _, entry in ipairs(world.journal) do
						helpers.assert_true(entry ~= "reset_health",
							"a drift seen after the save stops before the health reset")
					end
				end
				for _, entry in ipairs(world.journal) do
					helpers.assert_true(entry ~= "load_api_entries", "no successor may run")
				end
			end)
		end
	end)
end)

helpers.describe("backend panel publication refusals, part 2", function()
	helpers.it("compensates when the identity becomes unreadable after a publication step", function()
		for _, answers in ipairs({ { "ok", "throw" }, { "ok", "ok", "throw" } }) do
			from("ollama", function(world, panel)
				local queue = {}
				for i, value in ipairs(answers) do queue[i] = value end
				world.results.get_backend = queue
				helpers.assert_eq(world.click("api"), false)
				unchanged(world, panel, "ollama")
				for _, entry in ipairs(world.journal) do
					helpers.assert_true(entry ~= "load_api_entries", "no successor may run")
				end
			end)
		end
	end)

	helpers.it("requires the health reset hook and its literal true", function()
		World.run({ backend = "ollama" }, function(world, panel)
			world.ctx.reset_llm_health_status = nil
			world.build()
			helpers.assert_eq(world.click("api"), false)
			helpers.assert_eq(world.logged("error"),
				{ "Cannot invalidate LLM health status: reset hook is unavailable." })
			unchanged(world, panel, "ollama")
		end)
		from("ollama", function(world)
			world.results.reset_health = { false }
			helpers.assert_eq(world.click("api"), false)
			helpers.assert_eq(world.logged("error"), { "Cannot invalidate LLM health status: false." })
			helpers.assert_eq(world.journal, {
				"get_backend", "save:ollama", "set_backend:api", "save:api", "get_backend",
				"reset_health", "set_backend:ollama", "save:ollama", "set_backend:ollama",
			})
		end)
	end)
end)

helpers.describe("backend panel publication refusals, part 3", function()
	helpers.it("names the refused successor of each backend", function()
		local cases = {
			{ from = "api", to = "mlx", port = "switch_model", text = "MLX model successor" },
			{ from = "api", to = "mlx", port = "select_mlx", text = "MLX runtime selection" },
			{ from = "api", to = "mlx", port = "set_label", text = "Backend label publication" },
			{ from = "api", to = "ollama", port = "switch_model", text = "Ollama model successor" },
			{ from = "api", to = "ollama", port = "select_ollama", text = "Ollama runtime selection" },
			{ from = "ollama", to = "api", port = "load_api_entries", text = "API entries reload" },
			{ from = "ollama", to = "api", port = "update_menu", text = "Backend menu publication" },
			{ from = "ollama", to = "api", port = "warmup", text = "API backend warmup" },
			{ from = "ollama", to = "api", port = "save", text = "Backend preference preflight" },
		}
		for _, case in ipairs(cases) do
			from(case.from, function(world, panel)
				world.results[case.port] = { false }
				helpers.assert_eq(world.click(case.to), false)
				local expected = { case.text .. " refused: false." }
				if case.port ~= "save" then expected[2] = SUCCESSOR end
				helpers.assert_eq(world.logged("error"), expected)
				unchanged(world, panel, case.from)
			end)
		end
		for _, target in ipairs({ "mlx", "ollama" }) do
			from("api", function(world)
				world.state["llm_model_" .. target] = ""
				world.results.disable_model = { false }
				helpers.assert_eq(world.click(target), false)
				helpers.assert_eq(world.logged("error"), {
					(target == "mlx" and "MLX" or "Ollama") .. " No Model successor refused: false.",
					SUCCESSOR,
				})
			end)
		end
		from("ollama", function(world)
			world.results.save = { "ok", false }
			world.click("api")
			helpers.assert_eq(world.logged("error"), { "Backend preference publication refused: false." })
		end)
		from("ollama", function(world, panel)
			world.results.set_backend = { false }
			helpers.assert_eq(world.click("api"), false)
			unchanged(world, panel, "ollama")
			helpers.assert_eq(world.logged("error"), { "Backend runtime publication refused: false." })
		end)
	end)

	helpers.it("requires a model resolver that answers a name", function()
		for _, target in ipairs({ "mlx", "ollama" }) do
			World.run({ backend = "api" }, function(world, panel)
				world.ctx.get_display_model_name = nil
				world.build()
				helpers.assert_eq(world.click(target), false)
				helpers.assert_eq(world.logged("error"),
					{ "Backend model identity resolver is unavailable.", SUCCESSOR })
				unchanged(world, panel, "api")
			end)
			from("api", function(world, panel)
				world.results.resolve = { 42 }
				helpers.assert_eq(world.click(target), false)
				helpers.assert_eq(world.logged("error"),
					{ "Backend model identity resolution was refused: 42.", SUCCESSOR })
				unchanged(world, panel, "api")
				for _, entry in ipairs(world.journal) do
					helpers.assert_true(entry:find("switch_model", 1, true) == nil)
				end
			end)
		end
	end)
end)

helpers.describe("backend panel publication refusals, part 4", function()
	helpers.it("requires a label setter, a menu refresher and a warmup", function()
		local cases = {
			{ key = "keymap", text = "Backend label publication" },
			{ key = "update_menu", text = "Backend menu publication" },
			{ key = "WarmupCtrl", text = "API backend warmup" },
		}
		for _, case in ipairs(cases) do
			World.run({ backend = "ollama" }, function(world, panel)
				world.ctx[case.key] = nil
				world.build()
				helpers.assert_eq(world.click("api"), false)
				helpers.assert_eq(world.logged("error"),
					{ case.text .. " refused because its callback is unavailable.", SUCCESSOR })
				unchanged(world, panel, "ollama")
			end)
		end
		for _, target in ipairs({ "mlx", "ollama" }) do
			World.run({ backend = "api" }, function(world)
				world.ctx.keymap = nil
				world.build()
				helpers.assert_eq(world.click(target), false)
				helpers.assert_eq(world.logged("error"),
					{ "Backend label publication refused because its callback is unavailable.", SUCCESSOR })
			end)
		end
	end)

	helpers.it("restores no label when the previous backend has none", function()
		from("weird", function(world)
			world.results.load_api_entries = { false }
			helpers.assert_eq(world.click("api"), false)
			local labels = {}
			for _, entry in ipairs(world.journal) do
				if entry:find("set_label", 1, true) then labels[#labels + 1] = entry end
			end
			helpers.assert_eq(labels, { "set_label:API 🌐" })
			helpers.assert_eq(world.state.llm_backend, "weird")
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Retained Debt ============
-- =====================================
-- =====================================

helpers.describe("backend panel retained compensation", function()
	local cases = {
		{
			name = "label", results = { update_menu = { false }, set_label = { "ok", false } },
			unsettled = "backend label", retry = { "set_label:Ollama 🦙" },
			error = "Backend label rollback refused: false.",
		},
		{
			name = "menu", results = { update_menu = { false, false } },
			unsettled = "menu", retry = { "update_menu:ollama" },
			error = "Backend menu rollback refused: false.",
		},
		{
			name = "preferences", results = { update_menu = { false }, save = { "ok", "ok", false } },
			unsettled = "preferences", retry = { "save:ollama", "set_backend:ollama" },
			error = "Backend preference rollback refused: false.",
		},
		{
			name = "runtime", results = { update_menu = { false }, set_backend = { "ok", false } },
			unsettled = "Backend runtime rollback", retry = { "set_backend:ollama" },
			error = "Backend runtime rollback refused: false.",
		},
		{
			name = "reassertion", results = { update_menu = { false }, set_backend = { "ok", "ok", false } },
			unsettled = "Backend post-preference runtime reassertion", retry = { "set_backend:ollama" },
			error = "Backend post-preference runtime reassertion refused: false.",
		},
	}
	for _, case in ipairs(cases) do
		helpers.it("retries only the refused " .. case.name .. " step before the next selection", function()
			from("ollama", function(world, panel)
				refuse(world, case.results)
				helpers.assert_eq(panel.scope_idle(), false)
				helpers.assert_true(world.has_log("error", case.error))
				local errors = world.logged("error")
				local unsettled = "Backend rollback remains unsettled at: " .. case.unsettled .. "."
				local found = false
				for _, message in ipairs(errors) do found = found or message == unsettled end
				helpers.assert_true(found, table.concat(errors, " | "))
				world.forget()
				-- The retry settles, then the next selection stops at its own snapshot.
				world.results.get_backend = { "" }
				helpers.assert_eq(world.rows[ROW.api].action(), false)
				local expected = {}
				for _, entry in ipairs(case.retry) do expected[#expected + 1] = entry end
				expected[#expected + 1] = "get_backend"
				helpers.assert_eq(world.journal, expected)
				helpers.assert_eq(panel.scope_idle(), true)
				helpers.assert_eq(world.logged("warn"),
					{ "Retrying retained backend rollback before a new selection." })
			end)
		end)
	end

	helpers.it("lists every refused step and keeps the previous backend", function()
		from("ollama", function(world)
			refuse(world, {
				update_menu = { false, false },
				set_label = { "ok", false },
				save = { "ok", "ok", false },
			})
			helpers.assert_true(world.has_log("error",
				"Backend rollback remains unsettled at: preferences, backend label, menu."))
			helpers.assert_eq(world.state.llm_backend, "ollama")
		end)
	end)
end)

helpers.describe("backend panel retained compensation, part 2", function()
	helpers.it("keeps the runtime owed when the first rollback refused and the reassertion passed", function()
		from("ollama", function(world, panel)
			refuse(world, { update_menu = { false }, set_backend = { "ok", false } })
			helpers.assert_eq(panel.scope_idle(), false)
			world.forget()
			world.results.set_backend = { false }
			helpers.assert_eq(world.rows[ROW.api].action(), false)
			helpers.assert_eq(world.journal, { "set_backend:ollama" },
				"a refused retry blocks the selection")
			helpers.assert_eq(panel.scope_idle(), false)
		end)
	end)

	helpers.it("reasserts the previous state over a rollback writer that rewrites it", function()
		from("ollama", function(world, panel)
			local saves = 0
			local seen = {}
			world.hooks.save = function()
				saves = saves + 1
				if saves == 3 then world.state.llm_backend = "scribbled" end
			end
			world.hooks.set_backend = function() seen[#seen + 1] = world.state.llm_backend end
			refuse(world, { load_api_entries = { false } })
			helpers.assert_eq(seen[#seen], "ollama")
			unchanged(world, panel, "ollama")
		end)
	end)

	helpers.it("reasserts the previous state after label and menu compensation", function()
		from("ollama", function(world)
			local menus = 0
			world.hooks.update_menu = function()
				menus = menus + 1
				if menus == 2 then world.state.llm_backend = "scribbled" end
			end
			refuse(world, { update_menu = { false } })
			helpers.assert_eq(world.state.llm_backend, "ollama")
		end)
	end)

	helpers.it("refuses a selection made from inside a transition", function()
		from("ollama", function(world, panel)
			local nested
			world.hooks.load_api_entries = function()
				helpers.assert_eq(panel.scope_idle(), false)
				local before = #world.journal
				nested = world.rows[ROW.mlx].action()
				helpers.assert_eq(#world.journal, before, "a fenced selection touches no port")
			end
			helpers.assert_eq(world.click("api"), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(world.logged("warn"),
				{ "Refusing a reentrant backend selection inside a boundary." })
			helpers.assert_eq(world.state.llm_backend, "api")
			helpers.assert_eq(panel.scope_idle(), true)
		end)
	end)
end)
