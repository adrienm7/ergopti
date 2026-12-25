--- tests/unit/ai/ui/menu/offers/test_unreachable_backend_dialog.lua

--- ==============================================================================
--- MODULE: Unreachable Backend Dialog And Notification
--- DESCRIPTION:
--- What the error of a silent Ollama says and does
--- (ai/ui/menu/unreachable_backend_offer.lua) around the real sweep that
--- backend/test_unreachable_backend_offer.lua drives: the exact texts for each
--- situation, the fix behind each button, one notification until its click,
--- one dialog at a time, and every failure logged with its cause.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.menu.offers_world")

local TAG = "menu_llm.unreachable_offer"
local URL = "http://127.0.0.1:11435"

local SERVERS = {
	alpha = { label = "Alpha" }, beta = { label = "Beta" }, gamma = { label = "Gamma" }, delta = { label = "Delta" },
}

--- Runs a scenario over a fresh offer module, with a sweep the test answers.
--- @param scenario function Receives (Offer, world, request).
local function with_offer(scenario)
	World.run({
		"ai.ui.menu.unreachable_backend_offer", "ai.ui.menu.runtime_install_offer",
		"ai.engine.local_servers.local_servers", "ai.engine.ollama.endpoint", "ai.engine",
	}, function(world)
		world.sweeps, world.actions, world.detected, world.results = {}, {}, {}, {}
		world.sweep_started, world.fix_result = true, true
		package.loaded["ai.ui.menu.runtime_install_offer"] = {
			is_installed = function(backend) return backend == "ollama" and world.installed end,
		}
		package.loaded["ai.engine.local_servers.local_servers"] = {
			STATUS_UP = "up", ORDER = { "beta", "alpha" }, SERVERS = SERVERS,
			detected = function() return world.detected end,
			result = function(id) return world.results[id] end,
		}
		package.loaded["ai.engine.ollama.endpoint"] = { get_base_url = function() return URL end }
		package.loaded["ai.engine"] = { api_remote = { detect_local_servers = function(on_done)
			world.sweeps[#world.sweeps + 1] = on_done
			if world.sweep_error then error(world.sweep_error, 0) end
			return world.sweep_started
		end } }
		local function action(name)
			return function(...)
				world.actions[#world.actions + 1] = table.concat({ name, ... }, " ")
				if world.fix_error then error(world.fix_error, 0) end
				return world.fix_result
			end
		end
		scenario(require("ai.ui.menu.unreachable_backend_offer"), world, {
			backend = "ollama",
			actions = { use_server = action("use"), start = action("start"), install = action("install") },
		})
	end)
end

helpers.describe("Unreachable backend: dialog", function()
	helpers.it("offers the install and names every server looked for when nothing answers", function()
		with_offer(function(Offer, world, request)
			world.on_choose = function() return 1 end
			-- Only a proven install counts as installed.
			world.installed = "unknown"
			helpers.assert_eq(Offer.offer(request), true)
			helpers.assert_eq(world.choices, {}, "the dialog waits for the sweep")
			world.sweeps[1]()
			helpers.assert_eq(world.choices, { { "llm.unreachable.title|Ollama",
				"llm.unreachable.body_missing|Ollama|" .. URL .. "\n\nllm.unreachable.no_server|Beta, Alpha",
				{ "llm.unreachable.install|Ollama" }, "llm.unreachable.keep_off", "llm.unreachable.apply" } })
			helpers.assert_eq(world.actions, { "install" })
			helpers.assert_eq(world.take_logs(TAG), {
				"warn: Ollama does not answer at " .. URL .. " (not installed); offering 1 fix(es).",
				"info: Fix chosen: llm.unreachable.install|Ollama.",
			})
		end)
	end)

	helpers.it("offers only the servers that answer with a model, before starting Ollama", function()
		with_offer(function(Offer, world, request)
			world.installed = true
			world.detected = { "delta", "alpha", "missing", "gamma", "beta" }
			world.results = {
				alpha = { status = "up", models = { "a1", "a2" }, base_url = "http://localhost:8000/v1" },
				beta = { status = "up", models = { "b1" }, base_url = "10.0.0.2:9" },
				gamma = { status = "up", models = {}, base_url = "http://localhost:1" },
				delta = { status = "needs_key", models = { "d1" }, base_url = "http://localhost:2" },
			}
			world.on_choose = function() return 2 end
			Offer.offer(request)
			world.sweeps[1]()
			local dialog = world.choices[1]
			helpers.assert_eq(dialog[2], "llm.unreachable.body_stopped|Ollama|" .. URL
				.. "\n\nllm.unreachable.servers_found|Alpha, Beta")
			helpers.assert_eq(dialog[3], { "llm.unreachable.use_server|Alpha|a1|localhost:8000",
				"llm.unreachable.use_server|Beta|b1|10.0.0.2:9", "llm.unreachable.start|Ollama" })
			helpers.assert_eq(world.actions, { "use beta b1" })
			helpers.assert_eq(world.take_logs(TAG)[1],
				"warn: Ollama does not answer at " .. URL .. " (installed); offering 3 fix(es).")
			world.on_choose = function() return 3 end
			Offer.offer(request)
			world.sweeps[2]()
			helpers.assert_eq(world.actions, { "use beta b1", "start" })
		end)
	end)

	helpers.it("shows the host of any URL scheme and the raw address otherwise", function()
		with_offer(function(Offer, world, request)
			world.detected = { "alpha" }
			for index, case in ipairs({
				{ "h2+x.y-z://host:1/v1/models", "host:1" }, { "https://host", "host" },
				{ "1http://host/v1", "1http://host/v1" }, { "see http://host/v1", "see http://host/v1" },
				{ nil, "nil" },
			}) do
				world.results.alpha = { status = "up", models = { "m" }, base_url = case[1] }
				Offer.offer(request)
				world.sweeps[index]()
				helpers.assert_eq(world.choices[index][3][1], "llm.unreachable.use_server|Alpha|m|" .. case[2])
				helpers.assert_true(world.choices[index][2]:find("\n\nllm.unreachable.servers_found|Alpha", 1, true) ~= nil,
					"one server is named as found: " .. world.choices[index][2])
			end
		end)
	end)
end)

helpers.describe("Unreachable backend: dialog, part 2", function()
	helpers.it("claims nothing about Ollama while its state is unconfirmed", function()
		with_offer(function(Offer, world, request)
			world.installed = true
			for index, case in ipairs({ { true, "body_unconfirmed" }, { "yes", "body_stopped" } }) do
				request.unconfirmed = case[1]
				Offer.offer(request)
				world.sweeps[index]()
				helpers.assert_eq(world.choices[index][2]:match("^[^|]+"), "llm.unreachable." .. case[2])
			end
		end)
	end)

	helpers.it("logs what became of the choice", function()
		with_offer(function(Offer, world, request)
			local function outcome()
				Offer.offer(request)
				world.sweeps[#world.sweeps]()
				local logs = world.take_logs(TAG)
				table.remove(logs, 1)
				return logs
			end
			helpers.assert_eq(outcome(), { "info: The AI stays off: the user kept it off." })
			helpers.assert_eq(world.actions, {})
			world.on_choose = function() return 1 end
			world.fix_result = false
			helpers.assert_eq(outcome(), { "info: Fix chosen: llm.unreachable.install|Ollama.",
				"warn: The fix 'llm.unreachable.install|Ollama' was refused." })
			world.fix_error = "no network"
			helpers.assert_eq(outcome(), { "info: Fix chosen: llm.unreachable.install|Ollama.",
				"error: The fix 'llm.unreachable.install|Ollama' raised: no network." })
			world.on_choose = function() error("AppleScript refused", 0) end
			local failed = outcome()
			helpers.assert_eq(#failed, 1, "a dialog that fails is not a user who kept the AI off")
			helpers.assert_eq(failed[1]:match("^[^\n]+"), "error: The unreachable-backend dialog failed: AppleScript refused")
			helpers.assert_true(failed[1]:find("stack traceback", 1, true) ~= nil, "the record says where it failed")
			helpers.assert_eq(failed[1]:sub(-1), ".")
		end)
	end)
end)

helpers.describe("Unreachable backend: one dialog at a time", function()
	helpers.it("ignores a second failure while the first is being answered", function()
		with_offer(function(Offer, world, request)
			helpers.assert_eq(Offer.offer(request), true)
			helpers.assert_eq(Offer.offer(request), false)
			helpers.assert_eq(#world.sweeps, 1)
			helpers.assert_eq(world.take_logs(TAG), { "info: Ollama does not answer; its dialog is already open." })
			world.on_choose = function()
				helpers.assert_eq(Offer.offer(request), false, "the open dialog still counts")
				world.sweeps[1]()
				return nil
			end
			world.sweeps[1]()
			helpers.assert_eq(#world.choices, 1, "a repeated sweep answer opens no second dialog")
			helpers.assert_eq(Offer.offer(request), true)
		end)
	end)

	helpers.it("lets a fix that fails at once offer again", function()
		with_offer(function(Offer, world, request)
			world.on_choose = function() return 1 end
			local again
			request.actions.install = function() again = Offer.offer(request); return true end
			Offer.offer(request)
			world.sweeps[1]()
			helpers.assert_eq(again, true)
			helpers.assert_eq(#world.sweeps, 2)
		end)
	end)

	helpers.it("a closing dialog does not close a newer offer", function()
		with_offer(function(Offer, world, request)
			world.on_choose = function()
				world.on_choose = nil
				Offer.reset()
				helpers.assert_eq(Offer.offer(request), true, "a reset forgets the open dialog")
			end
			Offer.offer(request)
			world.sweeps[1]()
			world.sweeps[2]()
			helpers.assert_eq(#world.choices, 2)
		end)
	end)

	helpers.it("opens over the last sweep when a new one cannot start", function()
		with_offer(function(Offer, world, request)
			world.sweep_started = false
			helpers.assert_eq(Offer.offer(request), true)
			helpers.assert_eq(#world.choices, 1)
			helpers.assert_eq(world.take_logs(TAG)[1],
				"error: The local servers could not be swept (false); offering the last sweep's servers.")
			-- `true` as the raised value: a raise is a refusal whatever it carries.
			world.sweep_error = true
			helpers.assert_eq(Offer.offer(request), true)
			helpers.assert_eq(#world.choices, 2)
		end)
	end)
end)

helpers.describe("Unreachable backend: background failure", function()
	helpers.it("posts one notification, whose click opens the dialog", function()
		with_offer(function(Offer, world, request)
			request.automatic, request.unconfirmed = true, true
			helpers.assert_eq(Offer.offer(request), true)
			helpers.assert_eq(Offer.offer(request), false)
			helpers.assert_eq(#world.notices, 1)
			local notice = world.notices[1]
			helpers.assert_eq({ notice.title, notice.body, notice.kind },
				{ "llm.unreachable.title|Ollama", "llm.unreachable.click|Ollama|" .. URL, "warning" })
			helpers.assert_eq(world.take_logs(TAG), {
				"warn: Ollama does not answer at " .. URL .. "; notifying the user.",
				"debug: Ollama still does not answer; its notification is already posted.",
			})
			helpers.assert_eq(#world.sweeps, 0, "nothing opens while the user types")
			world.on_choose = function() return 1 end
			notice.on_click()
			helpers.assert_eq(#world.notices, 1)
			world.sweeps[1]()
			helpers.assert_eq(world.choices[1][2]:match("^[^|]+"), "llm.unreachable.body_unconfirmed")
			helpers.assert_eq(world.actions, { "install" })
			helpers.assert_eq(Offer.offer(request), true, "a clicked notification may be posted again")
			Offer.reset()
			helpers.assert_eq(Offer.offer(request), true, "a reset forgets the posted notification")
			helpers.assert_eq(#world.notices, 3)
		end)
	end)

	helpers.it("logs a notification that was not posted and tries again at the next failure", function()
		with_offer(function(Offer, world, request)
			request.automatic = true
			for _, case in ipairs({
				{ function() return false end, "false" }, { function() error("denied", 0) end, "denied" },
				{ function() error(true, 0) end, "true" },
			}) do
				world.on_notify = case[1]
				helpers.assert_eq(Offer.offer(request), false)
				helpers.assert_eq(world.take_logs(TAG)[2],
					"error: The unreachable-backend notification was not posted: " .. case[2] .. ".")
			end
			world.on_notify = nil
			helpers.assert_eq(Offer.offer(request), true)
			helpers.assert_eq(#world.notices, 4)
		end)
	end)

	helpers.it("refuses an incomplete request before any side effect, at its caller", function()
		with_offer(function(Offer, world, request)
			local position = "^[^\n]*test_unreachable_backend_dialog%.lua:%d+: "
			local function refusal(candidate)
				local message = World.failure_of(function() local offered = Offer.offer(candidate); return offered end)
				helpers.assert_true(message:find(position) ~= nil, message)
				return (message:gsub(position, ""))
			end
			local backend = "unreachable_backend_offer.offer: only the Ollama backend is covered"
			helpers.assert_eq(refusal(nil), backend)
			helpers.assert_eq(refusal({ backend = "mlx", actions = request.actions }), backend)
			local actions = "unreachable_backend_offer.offer: use_server, start and install actions are required"
			helpers.assert_eq(refusal({ backend = "ollama" }), actions)
			for _, missing in ipairs({ "use_server", "start", "install" }) do
				local partial = {}
				for name, fn in pairs(request.actions) do if name ~= missing then partial[name] = fn end end
				helpers.assert_eq(refusal({ backend = "ollama", actions = partial, automatic = true }), actions, missing)
			end
			helpers.assert_eq(#world.sweeps + #world.notices + #world.choices, 0)
			helpers.assert_eq(Offer.offer(request), true, "a refused request does not count as open")
		end)
	end)
end)
