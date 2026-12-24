--- tests/unit/ai/ui/menu/backend/test_panel_deferred.lua

--- ==============================================================================
--- MODULE: Backend Panel Deferred Switches
--- DESCRIPTION:
--- Selections that complete later: a switch waiting for a runtime install, and
--- an MLX departure waiting for the server stop to be proven.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.backend_panel_world")

local ROW = World.ROW

local function count(world, entry)
	local total = 0
	for _, seen in ipairs(world.journal) do
		if seen == entry then total = total + 1 end
	end
	return total
end

--- Runs a scenario from the API backend with one runtime still to install.
local function missing(target, scenario)
	World.run({ backend = "api", mlx_installed = target ~= "mlx",
		ollama_installed = target ~= "ollama" }, function(world, panel)
		world.build()
		scenario(world, panel)
	end)
end





-- ===========================================
-- ===========================================
-- ======= 1/ Switch After An Install ========
-- ===========================================
-- ===========================================

helpers.describe("backend panel switch after a runtime install", function()
	helpers.it("waits for the terminal, then switches without selecting again", function()
		for _, target in ipairs({ "mlx", "ollama" }) do
			missing(target, function(world)
				helpers.assert_eq(world.click(target), true)
				helpers.assert_eq(world.journal, { "select_" .. target })
				local selection = world.selections[1]
				helpers.assert_eq(selection.argc, target == "ollama" and 2 or 1)
				if target == "ollama" then
					helpers.assert_eq(selection.options, { keeps_current_backend = true })
				end
				world.forget()
				helpers.assert_eq(selection.on_complete(true), true)
				helpers.assert_eq(world.state.llm_backend, target)
				helpers.assert_eq(#world.selections, 1, "the settled runtime is not selected twice")
				helpers.assert_eq(world.logged("info")[1],
					"The " .. target .. " runtime is installed; switching the backend now.")
			end)
		end
	end)

	helpers.it("leaves the backend alone unless the install reports exactly true", function()
		for _, outcome in ipairs({ false, "yes" }) do
			missing("mlx", function(world)
				world.click("mlx")
				world.forget()
				helpers.assert_eq(world.selections[1].on_complete(outcome), false)
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(world.logged("warn"),
					{ "The mlx runtime install did not succeed; the backend stays unchanged." })
			end)
		end
	end)

	helpers.it("reports a switch that the transition refused", function()
		for _, target in ipairs({ "mlx", "ollama" }) do
			missing(target, function(world)
				world.click(target)
				world.results.switch_model = { false }
				helpers.assert_eq(world.selections[1].on_complete(true), false)
				helpers.assert_eq(world.state.llm_backend, "api")
			end)
		end
	end)

	helpers.it("yields to any newer selection", function()
		local newer = {
			function(world) world.click("api") end,
			function(world) world.click("mlx") end,
			function(world)
				world.state.llm_backend = "ollama"
				world.click("ollama")
			end,
		}
		for _, choose in ipairs(newer) do
			missing("ollama", function(world)
				world.installed.ollama = false
				world.click("ollama")
				local pending = world.selections[1].on_complete
				choose(world)
				world.forget()
				helpers.assert_eq(pending(true), false)
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(world.logged("info"),
					{ "The ollama runtime settled after a newer backend selection; not switching." })
			end)
		end
	end)
end)

helpers.describe("backend panel switch after a runtime install, part 2", function()
	helpers.it("yields to a reselected current MLX or a direct Ollama selection", function()
		missing("ollama", function(world)
			world.click("ollama")
			world.state.llm_backend = "mlx"
			world.click("mlx")
			helpers.assert_eq(world.selections[1].on_complete(true), false)
		end)
		missing("mlx", function(world)
			world.click("mlx")
			world.click("ollama")
			helpers.assert_eq(world.selections[1].on_complete(true), false)
			helpers.assert_eq(world.state.llm_backend, "ollama")
		end)
	end)

	helpers.it("does not switch when the install offer is refused", function()
		for _, verdict in ipairs({ false, "nil", "throw" }) do
			missing("mlx", function(world)
				world.results.select_mlx = { verdict }
				helpers.assert_eq(world.click("mlx"), false)
				helpers.assert_eq(world.journal, { "select_mlx" })
				helpers.assert_true(world.has_log("error", "mlx runtime selection refused: "))
			end)
		end
	end)

	helpers.it("forgets a synchronous terminal before the next install", function()
		missing("mlx", function(world)
			world.hooks.select_mlx = function()
				world.selections[#world.selections].on_complete(false)
			end
			helpers.assert_eq(world.click("mlx"), false)
			world.hooks.select_mlx = nil
			world.forget()
			helpers.assert_eq(world.click("mlx"), true)
			helpers.assert_eq(world.journal, { "select_mlx" })
			helpers.assert_eq(world.logged("warn"), {}, "no stale verdict is replayed")
		end)
	end)

	helpers.it("replays a synchronous terminal once, after the selection returns", function()
		for _, case in ipairs({ { ok = true, backend = "mlx" }, { ok = false, backend = "api" } }) do
			missing("mlx", function(world)
				local during
				world.hooks.select_mlx = function()
					during = world.selections[#world.selections].on_complete(case.ok)
					helpers.assert_eq(world.state.llm_backend, "api")
				end
				helpers.assert_eq(world.click("mlx"), case.ok)
				helpers.assert_eq(during, true)
				helpers.assert_eq(world.state.llm_backend, case.backend)
				helpers.assert_eq(count(world, "switch_model:mlx-model"), case.ok and 1 or 0)
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Leaving MLX ==============
-- ====================================
-- ====================================

local function from_mlx(scenario)
	World.run({ backend = "mlx" }, function(world, panel)
		world.build()
		scenario(world, panel)
	end)
end

helpers.describe("backend panel MLX departure", function()
	helpers.it("publishes only after the stop terminal, exactly once", function()
		for _, target in ipairs({ "ollama", "api" }) do
			from_mlx(function(world, panel)
				helpers.assert_eq(world.click(target), true)
				helpers.assert_eq(world.journal,
					{ "get_backend", "save:mlx", "set_backend:" .. target, "stop_mlx" })
				helpers.assert_eq(world.stop_options, { kind = "backend" })
				helpers.assert_eq(panel.scope_idle(), false)
				world.forget()
				helpers.assert_eq(world.click(target), false, "a pending stop blocks other selections")
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(world.logged("warn"),
					{ "Backend recovery is already inside a terminal boundary." })
				helpers.assert_eq(world.terminal(), true)
				helpers.assert_eq(world.state.llm_backend, target)
				helpers.assert_eq(world.persisted, target)
				helpers.assert_eq(panel.scope_idle(), true)
				helpers.assert_eq(world.logged("debug"),
					{ "MLX server cleanup proved before " .. target .. " publication." })
				world.forget()
				helpers.assert_eq(world.terminal(), false, "a second terminal publishes nothing")
				helpers.assert_eq(world.journal, {})
				helpers.assert_eq(world.logs, {})
			end)
		end
	end)

	helpers.it("finishes a terminal delivered inside the stop call, even a refused one", function()
		for _, verdict in ipairs({ true, false, "throw" }) do
			from_mlx(function(world)
				local during
				world.hooks.stop_mlx = function()
					during = world.terminal()
					helpers.assert_eq(world.state.llm_backend, "mlx")
				end
				world.results.stop_mlx = { verdict }
				helpers.assert_eq(world.click("api"), true)
				helpers.assert_eq(during, true)
				helpers.assert_eq(world.state.llm_backend, "api")
				helpers.assert_eq(count(world, "warmup:api_backend_switch"), 1)
				helpers.assert_eq(world.has_log("error", "stop signal was refused"), verdict ~= true)
			end)
		end
	end)

	helpers.it("rolls back a refused stop and ignores its late terminal", function()
		from_mlx(function(world, panel)
			world.results.stop_mlx = { false }
			helpers.assert_eq(world.click("api"), false)
			helpers.assert_eq(world.logged("error"),
				{ "Cannot switch MLX to api: stop signal was refused (false)." })
			helpers.assert_eq(world.runtime, "mlx")
			helpers.assert_eq(panel.scope_idle(), true)
			local stale = world.terminal
			helpers.assert_eq(world.click("ollama"), true)
			world.forget()
			helpers.assert_eq(stale(), false, "a superseded terminal cannot publish")
			helpers.assert_eq(world.journal, {})
			helpers.assert_eq(world.state.llm_backend, "mlx")
			helpers.assert_eq(panel.scope_idle(), false)
			helpers.assert_eq(world.terminal(), true)
			helpers.assert_eq(world.state.llm_backend, "ollama")
		end)
	end)
end)

helpers.describe("backend panel MLX departure, part 2", function()
	helpers.it("retries the rollback of a refused stop before the next selection", function()
		from_mlx(function(world, panel)
			world.results.stop_mlx = { false }
			world.results.set_backend = { "ok", false }
			helpers.assert_eq(world.click("api"), false)
			helpers.assert_eq(panel.scope_idle(), false)
			world.forget()
			helpers.assert_eq(world.click("api"), true)
			helpers.assert_eq(world.journal[1], "set_backend:mlx")
			helpers.assert_eq(world.logged("warn"),
				{ "Retrying retained backend rollback before a new selection." })
		end)
	end)

	helpers.it("reports a terminal whose publication fails", function()
		from_mlx(function(world)
			helpers.assert_eq(world.click("api"), true)
			world.results.reset_health = { false }
			helpers.assert_eq(world.terminal(), false)
			helpers.assert_eq(world.state.llm_backend, "mlx")
			helpers.assert_eq(world.logged("error")[#world.logged("error")],
				"Cannot publish backend api after MLX settlement.")
		end)
	end)

	helpers.it("restores the prior identity when no stop primitive exists", function()
		World.run({ backend = "mlx" }, function(world, panel)
			world.ctx.models_mgr = {}
			world.build()
			helpers.assert_eq(world.rows[ROW.ollama].action(), false)
			helpers.assert_eq(world.journal,
				{ "get_backend", "save:mlx", "set_backend:ollama", "set_backend:mlx" })
			helpers.assert_eq(world.logged("error"),
				{ "Cannot switch MLX to ollama: exact stop primitive is unavailable." })
			helpers.assert_eq(panel.scope_idle(), true)
		end)
	end)
end)
