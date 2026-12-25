--- tests/unit/ai/ui/menu/backend/test_panel_reentry.lua

--- ==============================================================================
--- MODULE: Backend Panel Stop Terminal Reentry
--- DESCRIPTION:
--- The MLX stop terminal is the one callback that can publish while a transition
--- of the same selection is still on the stack. These cases deliver it from
--- inside each publication and compensation step: the first publication to
--- finish owns the outcome, and the interrupted caller does nothing more.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.backend_panel_world")

local ROW = World.ROW

--- Delivers the terminal once, from inside the chosen port call, after giving
--- the nested publication the identity it expects.
--- @param world table
--- @param port string Port whose call is interrupted.
--- @param matches function Returns true for the call to interrupt.
--- @return table interruption Holds the journal length once the nested run ended.
local function interrupt(world, port, matches)
	local interruption = {}
	local done = false
	local seen = 0
	world.hooks[port] = function(detail)
		if done then return end
		seen = seen + 1
		if not matches(detail, seen) then return end
		done = true
		world.runtime = "api"
		interruption.published = world.terminal()
		interruption.length = #world.journal
	end
	return interruption
end

--- Starts an API selection from MLX and leaves its stop pending.
local function pending_stop(scenario)
	World.run({ backend = "mlx" }, function(world, panel)
		world.build()
		helpers.assert_eq(world.click("api"), true)
		world.forget()
		scenario(world, panel)
	end)
end

local function nth(count)
	return function(_, seen) return seen == count end
end

local function detail_is(value, count)
	local matched = 0
	return function(detail)
		if detail ~= value then return false end
		matched = matched + 1
		return matched == (count or 1)
	end
end

--- Asserts that the nested publication owns the outcome.
--- @param label_free boolean|nil True to leave the label port out: after the
---   first runtime rollback the panel still writes it (reported, not pinned).
local function assert_won(world, panel, interruption, label_free)
	helpers.assert_eq(interruption.published, true, "the nested publication must commit")
	for index = interruption.length + 1, #world.journal do
		helpers.assert_true(label_free == true and world.journal[index]:find("set_label:", 1, true) == 1,
			"the interrupted caller must not compensate afterwards: " .. world.journal[index])
	end
	helpers.assert_eq(world.state.llm_backend, "api")
	helpers.assert_eq(panel.scope_idle(), true)
end





-- =====================================
-- =====================================
-- ======= 1/ During Publication =======
-- =====================================
-- =====================================

helpers.describe("backend panel terminal delivered during publication", function()
	local steps = {
		{ name = "preference save", port = "save", value = "api" },
		{ name = "first identity read", port = "get_backend", matches = nth(1) },
		{ name = "health reset", port = "reset_health", matches = nth(1) },
		{ name = "second identity read", port = "get_backend", matches = nth(2) },
		{ name = "successor", port = "load_api_entries", matches = nth(1) },
	}
	for _, step in ipairs(steps) do
		helpers.it("lets the nested publication own the " .. step.name, function()
			pending_stop(function(world, panel)
				local interruption = interrupt(world, step.port,
					step.matches or detail_is(step.value, step.count))
				local outer = world.terminal()
				helpers.assert_eq(interruption.published, true)
				helpers.assert_eq(outer, false, "the interrupted publication reports no commit")
				helpers.assert_eq(world.state.llm_backend, "api")
				helpers.assert_eq(panel.scope_idle(), true)
				if step.port ~= "load_api_entries" then
					assert_won(world, panel, interruption)
				end
			end)
		end)
	end
end)





-- ======================================
-- ======================================
-- ======= 2/ During Compensation =======
-- ======================================
-- ======================================

helpers.describe("backend panel terminal delivered during compensation", function()
	local steps = {
		{ name = "runtime rollback", port = "set_backend", value = "mlx", label_free = true },
		{ name = "preference rollback", port = "save", value = "mlx" },
		{ name = "runtime reassertion", port = "set_backend", value = "mlx", count = 2 },
		{ name = "label rollback", port = "set_label", value = "MLX 🚀" },
		{ name = "menu rollback", port = "update_menu", value = "mlx" },
	}
	for _, step in ipairs(steps) do
		helpers.it("abandons the compensation once publication wins the " .. step.name, function()
			pending_stop(function(world, panel)
				world.results.update_menu = { false }
				local interruption = interrupt(world, step.port, detail_is(step.value, step.count))
				helpers.assert_eq(world.terminal(), false)
				assert_won(world, panel, interruption, step.label_free)
			end)
		end)
	end

	helpers.it("refuses a second compensation while one is already running", function()
		pending_stop(function(world)
			world.results.update_menu = { false }
			local during
			local done = false
			world.hooks.set_backend = function(detail)
				if done or detail ~= "mlx" then return end
				done = true
				-- The nested publication reads the old identity, so it would compensate.
				local before = #world.journal
				helpers.assert_eq(world.terminal(), false)
				during = {}
				for index = before + 1, #world.journal do during[#during + 1] = world.journal[index] end
			end
			helpers.assert_eq(world.terminal(), false)
			helpers.assert_eq(during, { "save:api", "get_backend" })
		end)
	end)

	local retries = {
		{ name = "runtime", results = { update_menu = { false }, set_backend = { false } },
			port = "set_backend", value = "mlx", label_free = true },
		{ name = "preference", results = { update_menu = { false }, save = { false } },
			port = "save", value = "mlx" },
		{ name = "reassertion", results = { update_menu = { false }, save = { false } },
			port = "set_backend", value = "mlx" },
		{ name = "menu", results = { update_menu = { false, false } },
			port = "update_menu", value = "mlx" },
	}
	for _, retry in ipairs(retries) do
		helpers.it("does not start the next selection when the " .. retry.name .. " retry is overtaken",
			function()
				pending_stop(function(world, panel)
					-- The queues answer the rollback writes, after the publication's own.
					local queued = {}
					for port, queue in pairs(retry.results) do
						queued[port] = { table.unpack(queue) }
					end
					local skipped = { save = 1 }
					for port, queue in pairs(queued) do
						for _ = 1, skipped[port] or 0 do table.insert(queue, 1, "ok") end
						world.results[port] = queue
					end
					helpers.assert_eq(world.terminal(), false)
					helpers.assert_eq(panel.scope_idle(), false)
					world.forget()
					local interruption = interrupt(world, retry.port, detail_is(retry.value))
					helpers.assert_eq(world.rows[ROW.ollama].action(), false)
					assert_won(world, panel, interruption, retry.label_free)
				end)
			end)
	end
end)

helpers.describe("backend panel terminal delivered during compensation, part 2", function()
	helpers.it("shows the previous state to every compensating write", function()
		pending_stop(function(world)
			world.results.update_menu = { false }
			local seen = {}
			local rolling_back = false
			world.hooks.update_menu = function() rolling_back = true end
			world.hooks.set_backend = function()
				if not rolling_back then return end
				seen[#seen + 1] = "runtime:" .. world.state.llm_backend
				world.state.llm_backend = "scribbled"
			end
			world.hooks.save = function()
				if rolling_back then seen[#seen + 1] = "save:" .. world.state.llm_backend end
			end
			helpers.assert_eq(world.terminal(), false)
			helpers.assert_eq(seen, { "runtime:mlx", "save:mlx", "runtime:mlx" })
			helpers.assert_eq(world.state.llm_backend, "mlx")
		end)
	end)

	helpers.it("can retry a terminal publication whose rollback was refused", function()
		pending_stop(function(world, panel)
			world.results.update_menu = { false, false }
			helpers.assert_eq(world.terminal(), false)
			helpers.assert_eq(panel.scope_idle(), false)
			world.forget()
			helpers.assert_eq(world.click("api"), true)
			helpers.assert_eq(world.journal[1], "update_menu:mlx")
		end)
	end)
end)





-- =============================================
-- =============================================
-- ======= 3/ Refusals While Leaving MLX =======
-- =============================================
-- =============================================

helpers.describe("backend panel refusals before the MLX stop", function()
	local refusals = {
		{ name = "identity read", results = { get_backend = { "" } } },
		{ name = "preflight", results = { save = { false } } },
		{ name = "runtime publication", results = { set_backend = { false } } },
	}
	for _, case in ipairs(refusals) do
		helpers.it("never stops the server after a refused " .. case.name, function()
			World.run({ backend = "mlx" }, function(world, panel)
				world.build()
				for port, queue in pairs(case.results) do world.results[port] = queue end
				helpers.assert_eq(world.click("api"), false)
				for _, entry in ipairs(world.journal) do helpers.assert_true(entry ~= "stop_mlx") end
				helpers.assert_eq(world.state.llm_backend, "mlx")
				helpers.assert_eq(world.runtime, "mlx")
				helpers.assert_eq(panel.scope_idle(), true)
			end)
		end)
	end
end)
