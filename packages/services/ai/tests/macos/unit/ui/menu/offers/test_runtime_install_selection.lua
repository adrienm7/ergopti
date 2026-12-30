--- tests/unit/ai/ui/menu/offers/test_runtime_install_selection.lua

--- ==============================================================================
--- MODULE: AI Runtime Selection Router
--- DESCRIPTION:
--- The decisions of ai/ui/menu/runtime_install_offer.lua over scripted runtime
--- owners: when an Ollama selection reuses, joins, asks or refuses, what makes
--- an answered consent stale, how an MLX selection settles and opens its repair
--- offer, and the clickable boot notice. The one-use migration choice and the
--- machine description are real.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.offers_world")

local TAG = "menu_llm.runtime_offer"
local TARGET = "/Users/fixture/ollama-native"
local INSTALL = "ollama.native_offer_install"
local KEEP = "ollama.native_offer_keep"

--- Runs a scenario over a fresh router and scripted owners.
--- @param scenario function Receives (Offer, world).
local function with_router(scenario)
	World.run({
		"ai.ui.menu.runtime_install_offer", "ai.engine.ollama.binary", "ai.engine.ollama.deps_checker",
		"ai.engine.local_servers.mlx_deps_checker", "ai.engine.local_servers.mlx_bootstrap_diagnosis",
		"ai.ui.menu.models.mlx_repair_offer", "ai.engine.api.backend_detector", "ai.engine.api.ollama",
		"ai.ui.menu.models.manager_ollama", "core.lifecycle.engine.core.ollama_runtime_choice",
	}, function(world)
		world.env = { OLLAMA_MODELS = "/models" }
		world.target, world.resolved, world.available = TARGET, nil, false
		world.task_running, world.provisioning = false, true
		world.api_idle = function() return true end
		world.manager_idle = function() return true end
		world.checks, world.installs, world.decisions = {}, {}, {}
		world.check_result, world.install_result = true, true
		world.mlx_installs, world.repairs = {}, {}
		world.mlx_installed, world.mlx_result, world.repair_result = false, true, true
		world.mlx_support = function() return true end

		package.loaded["ai.engine.ollama.binary"] = {
			has_installed_file = function() return world.installed_file == true end,
			native_managed_install_dir = function() return world.target end,
			resolve = function() return world.resolved end,
			pinned_version = function() return "0.40.6" end,
		}
		-- The real one-use choice, with each issued decision kept for the test.
		local Choice = require("core.lifecycle.engine.core.ollama_runtime_choice")
		local issue = Choice.new_migration
		Choice.new_migration = function(...)
			local decision = issue(...)
			if decision then world.decisions[#world.decisions + 1] = decision end
			return decision
		end
		world.choice = Choice
		package.loaded["ai.engine.ollama.deps_checker"] = {
			runtime_available = function() return world.available end,
			is_task_running = function() return world.task_running end,
			provisioning_idle = function() return world.provisioning end,
			check_and_install_deps = function(done) world.checks[#world.checks + 1] = done or "no caller"; return world.check_result end,
			install_native_for_selection = function(decision, source, kind, target, store, done)
				world.installs[#world.installs + 1] = { decision = decision, source = source, kind = kind,
					target = target, store = store, done = done }
				return world.install_result
			end,
		}
		package.loaded["ai.engine.api.ollama"] = { migration_idle = function() return world.api_idle() end }
		package.loaded["ai.ui.menu.models.manager_ollama"] = { migration_idle = function() return world.manager_idle() end }
		package.loaded["ai.engine.api.backend_detector"] = { mlx_support = function() return world.mlx_support() end }
		package.loaded["ai.engine.local_servers.mlx_deps_checker"] = {
			runtime_installed = function() return world.mlx_installed, "/venv/bin/python" end,
			get_failure_cause = function() return { kind = "network" } end,
			install_for_selection = function(settle, opts)
				world.mlx_installs[#world.mlx_installs + 1] = { settle = settle, opts = opts }
				return world.mlx_result
			end,
		}
		package.loaded["ai.ui.menu.models.mlx_repair_offer"] = { offer = function(cause)
			world.repairs[#world.repairs + 1] = cause or "no cause"
			if world.repair_error then error(world.repair_error, 0) end
			return world.repair_result
		end }
		World.with_env(world.env, function() scenario(require("ai.ui.menu.runtime_install_offer"), world) end)
	end)
end

local function done() end

--- Asserts that no issued decision can still authorize an install.
--- @param world table
local function assert_revoked(world)
	helpers.assert_eq(#world.decisions, 1)
	helpers.assert_eq(world.choice.cancel(world.decisions[1]), false, "an unused consent must be revoked")
end




-- =====================================
-- =====================================
-- ======= 1/ Ollama ===================
-- =====================================
-- =====================================

helpers.describe("Ollama selection: without a question", function()
	helpers.it("checks an installed runtime and joins a running install", function()
		for _, field in ipairs({ "available", "task_running" }) do
			with_router(function(Offer, world)
				world[field] = true
				world.provisioning = false
				helpers.assert_eq(Offer.select_ollama(done), true)
				helpers.assert_eq(#world.checks, 1)
				helpers.assert_true(rawequal(world.checks[1], done), "the caller hears the terminal result")
				world.check_result = nil
				helpers.assert_eq(Offer.select_ollama(done), false, "only an accepted check is accepted")
				helpers.assert_eq(#world.alerts + #world.installs, 0)
				local joined = "debug: Ollama provisioning already running; joining it."
				helpers.assert_eq(world.take_logs(TAG), field == "available" and {} or { joined, joined })
			end)
		end
	end)

	helpers.it("refuses silently while another owner still uses Ollama", function()
		for name, block in pairs({
			provisioning = function(world) world.provisioning = nil end,
			api_busy = function(world) world.api_idle = function() return false end end,
			-- `true` as the raised value: a raise proves nothing idle whatever it carries.
			api_raises = function(world) world.api_idle = function() error(true, 0) end end,
			manager_busy = function(world) world.manager_idle = function() return false end end,
			manager_raises = function(world) world.manager_idle = function() error(true, 0) end end,
			caller_gone = function(world) world.opts = { is_current = function() return false end } end,
		}) do
			with_router(function(Offer, world)
				block(world)
				helpers.assert_eq(Offer.select_ollama(done, world.opts), false, name)
				helpers.assert_eq(#world.alerts + #world.installs + #world.notices + #world.decisions, 0, name)
			end)
		end
	end)

	helpers.it("does not even ask the caller while a model is still in use", function()
		with_router(function(Offer, world)
			world.manager_idle = function() return false end
			local asked = 0
			helpers.assert_eq(Offer.select_ollama(done, { is_current = function() asked = asked + 1; return true end }), false)
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("takes the install button as the consent", function()
		with_router(function(Offer, world)
			helpers.assert_eq(Offer.install_ollama(done), true)
			helpers.assert_eq(world.alerts, {})
			helpers.assert_eq(#world.installs, 1)
			helpers.assert_true(rawequal(world.installs[1].done, done))
			helpers.assert_eq(world.take_logs(TAG),
				{ "info: Installing the app's own Ollama 0.40.6: the install button was the user's choice." })
		end)
		with_router(function(Offer, world)
			Offer.select_ollama(done, { install_consented = "yes" })
			helpers.assert_eq(#world.alerts, 1, "only an explicit consent skips the question")
			helpers.assert_eq(world.installs, {})
		end)
	end)
end)

helpers.describe("Ollama selection: the offer", function()
	helpers.it("hands an accepted offer to the checker with a usable consent", function()
		for _, store in ipairs({ "/models", false }) do
			with_router(function(Offer, world)
				world.env.OLLAMA_MODELS = store
				world.on_alert = function() return INSTALL end
				world.texts["ollama.native_offer_body"] = "Ollama %s"
				local asked = 0
				helpers.assert_eq(Offer.select_ollama(done, { is_current = function() asked = asked + 1; return true end }), true)
				helpers.assert_eq(world.alerts,
					{ { "ollama.native_offer_title", "Ollama 0.40.6", INSTALL, KEEP, "informational" } })
				helpers.assert_true(asked > 0, "the live selection is consulted")
				local install = world.installs[1]
				helpers.assert_eq({ install.source, install.target }, { "", TARGET })
				helpers.assert_nil(install.kind)
				helpers.assert_eq(install.store, store or nil)
				helpers.assert_true(rawequal(install.done, done))
				helpers.assert_eq((world.choice.consume(install.decision, "", nil, TARGET, store or nil)), true)
				helpers.assert_eq(world.notices, {})
			end)
		end
	end)

	helpers.it("explains a decline, by what stays in place, and revokes the consent", function()
		local function missing() return KEEP end
		-- A raise is never a consent, even one that carries the button's own label.
		local function raising() error(INSTALL, 0) end
		for _, case in ipairs({
			{ missing, nil, "ollama.runtime_missing_body" },
			{ raising, nil, "ollama.runtime_missing_body" },
			{ missing, { keeps_current_backend = true }, "ollama.switch_declined_body" },
			{ missing, { keeps_current_backend = "yes" }, "ollama.runtime_missing_body" },
		}) do
			with_router(function(Offer, world)
				world.on_alert = case[1]
				world.on_notify = function() error("notifications are off", 0) end
				helpers.assert_eq(Offer.select_ollama(done, case[2]), false)
				helpers.assert_eq(world.notices,
					{ { title = "ollama.runtime_missing_title", body = case[3], kind = "warning" } })
				helpers.assert_eq(world.installs, {})
				assert_revoked(world)
			end)
		end
	end)

	helpers.it("installs nothing when the situation changed while the dialog was open", function()
		local live = true
		for name, change in pairs({
			resolved = function(world) world.resolved = "/found/ollama" end,
			target = function(world) world.target = "/elsewhere" end,
			store = function(world) world.env.OLLAMA_MODELS = "/other" end,
			migration = function(world) world.manager_idle = function() return false end end,
			caller = function() live = false end,
			caller_raises = function() live = nil end,
		}) do
			with_router(function(Offer, world)
				live = true
				world.on_alert = function() change(world); return INSTALL end
				local function is_current()
					if live == nil then error(true, 0) end
					return live
				end
				helpers.assert_eq(Offer.select_ollama(done, { is_current = is_current }), false, name)
				helpers.assert_eq(world.installs, {}, name)
				helpers.assert_eq(world.notices, {}, name .. ": the user did not decline")
				assert_revoked(world)
			end)
		end
	end)

	helpers.it("revokes the consent of an install the checker refuses", function()
		with_router(function(Offer, world)
			world.on_alert = function() return INSTALL end
			world.install_result = nil
			helpers.assert_eq(Offer.select_ollama(done), false)
			helpers.assert_eq(#world.installs, 1)
			assert_revoked(world)
		end)
	end)
end)




-- =====================================
-- =====================================
-- ======= 2/ MLX And Dispatch =========
-- =====================================
-- =====================================

helpers.describe("MLX selection", function()
	helpers.it("passes on only the options the checker knows", function()
		for _, case in ipairs({
			{ nil, nil }, { {}, nil }, { "repair", nil }, { { repair = "yes" }, nil },
			{ { repair = true }, { repair = true } }, { { failure_revision = 7 }, { failure_revision = 7 } },
			{ { repair = true, failure_revision = 7 }, { repair = true, failure_revision = 7 } },
		}) do
			with_router(function(Offer, world)
				helpers.assert_eq(Offer.select_mlx(done, case[1]), true)
				helpers.assert_eq(#world.mlx_installs, 1)
				helpers.assert_eq(world.mlx_installs[1].opts, case[2])
				world.mlx_result = nil
				helpers.assert_eq(Offer.select_mlx(done), false)
			end)
		end
	end)

	helpers.it("settles its caller, and opens the repair offer with the cause of a failure", function()
		with_router(function(Offer, world)
			local heard = {}
			Offer.select_mlx(function(ok) heard[#heard + 1] = ok; return "answer" end)
			local settle = world.mlx_installs[1].settle
			helpers.assert_eq(settle(true), "answer")
			helpers.assert_eq(world.repairs, {})
			helpers.assert_eq(settle(false), "answer")
			helpers.assert_eq(world.repairs, { { kind = "network" } })
			helpers.assert_eq(heard, { true, false })
			Offer.select_mlx()
			helpers.assert_eq(world.mlx_installs[2].settle(true), true, "no caller: the result itself comes back")
			helpers.assert_eq(world.take_logs(TAG), {})
			world.repair_result = false
			world.mlx_installs[2].settle(false)
			world.repair_error = "no timer"
			world.mlx_installs[2].settle(false)
			world.repair_error = true
			world.mlx_installs[2].settle(false)
			helpers.assert_eq(world.take_logs(TAG), {
				"error: The MLX repair offer could not be scheduled: false.",
				"error: The MLX repair offer could not be scheduled: no timer.",
				"error: The MLX repair offer could not be scheduled: true.",
			})
		end)
	end)

	helpers.it("refuses a Mac that cannot run it before any download, naming the Mac", function()
		for _, case in ipairs({
			{ { arch = "x86_64", macos_major = 13 }, "mlx.machine_intel, macOS 13", "arch=x86_64, macOS major=13" },
			{ nil, "", "arch=nil, macOS major=nil" },
		}) do
			with_router(function(Offer, world)
				world.mlx_support = function() return false, case[1] end
				local heard = {}
				helpers.assert_eq(Offer.select_mlx(function(ok) heard[#heard + 1] = ok end), false)
				helpers.assert_eq(heard, { false })
				helpers.assert_eq(world.callbacks, { TAG .. ": MLX unsupported selection callback" })
				helpers.assert_eq(world.repairs, { { kind = "unsupported", machine = case[2], repairable = false } })
				helpers.assert_eq(world.mlx_installs, {})
				helpers.assert_eq(world.take_logs(TAG),
					{ "warn: MLX cannot run on this Mac (" .. case[3] .. "); offering the other backends." })
				helpers.assert_eq(Offer.select_mlx(), false)
				helpers.assert_eq(#world.callbacks, 1)
			end)
		end
	end)

	helpers.it("lets the installation speak when the Mac could not be probed", function()
		with_router(function(Offer, world)
			world.mlx_support = function() error("sysctl failed", 0) end
			helpers.assert_eq(Offer.select_mlx(done), true)
			helpers.assert_eq(#world.mlx_installs, 1)
			helpers.assert_eq(world.take_logs(TAG), { "error: The MLX platform probe failed: sysctl failed." })
			-- `false` as the raised value is still a failed probe, not a verdict.
			world.mlx_support = function() error(false, 0) end
			helpers.assert_eq(Offer.select_mlx(done), true)
			world.mlx_support = function() return nil end
			helpers.assert_eq(Offer.select_mlx(done), true, "only a proven refusal refuses")
			helpers.assert_eq(world.repairs, {})
		end)
	end)
end)

helpers.describe("Backend dispatch and boot notice", function()
	helpers.it("sends each backend to its own runtime owner", function()
		with_router(function(Offer, world)
			world.available = true
			helpers.assert_eq(Offer.select("ollama", done), true)
			helpers.assert_true(rawequal(world.checks[1], done))
			helpers.assert_eq(#world.mlx_installs, 0)
			local heard = {}
			helpers.assert_eq(Offer.select("mlx", function(ok) heard[#heard + 1] = ok end), true)
			world.mlx_installs[1].settle(true)
			helpers.assert_eq(Offer.select("api", function(ok) heard[#heard + 1] = ok end), true)
			helpers.assert_eq(heard, { true, true })
			helpers.assert_eq(Offer.select("api"), true)
			helpers.assert_eq({ #world.checks, #world.mlx_installs }, { 1, 1 })
		end)
	end)

	helpers.it("reads each backend's own runtime presence", function()
		with_router(function(Offer, world)
			helpers.assert_eq(Offer.is_installed("ollama"), false)
			helpers.assert_eq(Offer.is_installed("mlx"), false)
			helpers.assert_eq(Offer.is_installed("api"), true)
			world.available = true
			helpers.assert_eq(Offer.is_installed("ollama"), true)
			helpers.assert_eq(Offer.is_installed("mlx"), false)
			world.available, world.mlx_installed = false, true
			helpers.assert_eq(Offer.is_installed("ollama"), false)
			helpers.assert_eq(Offer.is_installed("mlx"), true)
			world.mlx_installed = nil
			helpers.assert_eq(Offer.is_installed("mlx"), false)
		end)
	end)

	helpers.it("posts a notice whose click opens the backend's own offer", function()
		with_router(function(Offer, world)
			helpers.assert_eq(Offer.notify_if_missing("api"), false)
			helpers.assert_eq(Offer.notify_if_missing("ollama"), true)
			helpers.assert_eq(Offer.notify_if_missing("mlx"), true)
			for index, name in ipairs({ "ollama", "mlx" }) do
				local notice = world.notices[index]
				helpers.assert_eq({ notice.title, notice.body, notice.kind },
					{ name .. ".runtime_missing_title", name .. ".runtime_missing_click", "warning" })
			end
			helpers.assert_eq(#world.alerts + #world.repairs, 0, "nothing opens before the click")
			world.notices[2].on_click()
			helpers.assert_eq(world.repairs, { { kind = "missing", repairable = true } })
			helpers.assert_eq(world.alerts, {})
			world.notices[1].on_click()
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_eq(#world.repairs, 1)
			helpers.assert_eq(world.take_logs(TAG), {
				"warn: The ollama runtime is not installed; its notice offers the install.",
				"warn: The mlx runtime is not installed; its notice offers the install.",
			}, "a declined offer is not a failure")
			world.available = true
			world.notices[1].on_click()
			helpers.assert_eq({ #world.alerts, #world.checks }, { 1, 0 })
			world.repair_error = "no timer"
			world.notices[2].on_click()
			helpers.assert_eq(world.take_logs(TAG), {
				"info: The ollama runtime was installed since its notice; nothing to offer.",
				"error: The mlx install offer raised: no timer.",
			})
		end)
	end)

	helpers.it("logs the cause of a notice that was not posted", function()
		with_router(function(Offer, world)
			for _, case in ipairs({
				{ function() return false, "denied" end, "denied" }, { function() return false end, "false" },
				{ function() error("no centre", 0) end, "no centre" }, { function() error(true, 0) end, "true" },
			}) do
				world.on_notify = case[1]
				helpers.assert_eq(Offer.notify_if_missing("mlx"), false)
				helpers.assert_eq(world.take_logs(TAG)[2],
					"error: The missing mlx runtime notice was not posted: " .. case[2] .. ".")
			end
		end)
	end)
end)

helpers.describe("Backend presence from files alone", function()
	helpers.it("issue-122: reads Ollama's file alone when only files are asked", function()
		with_router(function(Offer, world)
			world.available = true
			helpers.assert_eq(Offer.is_installed("ollama", true), false)
			world.available, world.installed_file = false, true
			helpers.assert_eq(Offer.is_installed("ollama", true), true)
			helpers.assert_eq(Offer.is_installed("ollama", false), false)
			helpers.assert_eq(Offer.is_installed("mlx", true), false, "MLX is always read from its files")
		end)
	end)
end)
