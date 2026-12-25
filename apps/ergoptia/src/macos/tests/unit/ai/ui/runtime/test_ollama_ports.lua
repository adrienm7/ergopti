--- tests/unit/ai/ui/runtime/test_ollama_ports.lua

--- ==============================================================================
--- MODULE: Managed Ollama Uninstall Ports
--- DESCRIPTION:
--- Each port's refusals and logs, the two questions' exact wording, the outcome
--- notice, and the production owners behind the ports. Nothing real is stopped
--- or removed.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"ai.ui.menu.ollama_runtime", "core.logger.engine.logger", "core.process.adapters.shell_runner",
	"ai.ui.menu", "ai.engine.ollama.deps_checker", "ai.engine.api.ollama", "ai.engine.ollama.binary",
}
local LOG = "|ai.ui.menu.ollama_runtime|"

--- Runs a scenario against the real module over a scripted world.
local function with_runtime(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local w = { logs = {}, spawns = {}, notices = {}, alerts = {}, results = {},
			dir = "/managed/ollama", code = 0 }
		local logger = {}
		for _, level in ipairs({ "start", "success", "info", "error", "warn", "debug" }) do
			logger[level] = function(module_name, message, ...)
				w.logs[#w.logs + 1] = level .. "|" .. module_name .. "|" .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		w.runtime = require("ai.ui.menu.ollama_runtime")
		w.deps = {
			deps_checker = {
				is_task_running = function() return w.running or false end,
				provisioning_idle = function() return w.idle ~= false end,
				is_daemon_ready = function() return w.ready ~= false end,
			},
			manager = {
				installed_model_names = function() return w.names end,
				delete_model = function(name, done) done(name ~= w.refuse); return true end,
			},
			api_ollama = { retire_owned_server = function(settle)
				w.settle = settle
				return w.accepted ~= false, w.state
			end },
			install_dir = function() return w.dir end,
			spawn = function(executable, args, done)
				w.spawns[#w.spawns + 1] = { executable, args }
				if w.task ~= nil then return w.task or nil end
				local task = {}
				function task:start()
					assert(self == task)
					done(w.code, "", "permission denied")
					return true
				end
				return task
			end,
		}
		w.done = {}
		function w.answer(ok) w.done[#w.done + 1] = ok; return "answered" end
		function w.logged(line)
			local count = 0
			for _, got in ipairs(w.logs) do if got == line then count = count + 1 end end
			return count
		end
		w.answers = { "<ollama.uninstall.confirm_button>", "<ollama.uninstall.remove_models_button>" }
		w.ui = {
			i18n_get = function(key) return "<" .. key .. ">" end,
			block_alert = function(...)
				w.alerts[#w.alerts + 1] = { ... }
				return w.answers[#w.alerts]
			end,
			notify = function(...) w.notices[#w.notices + 1] = { ... } end,
		}
		scenario(w)
	end)
end

helpers.describe("managed Ollama uninstall ports", function()
	helpers.it("is busy unless no task runs and provisioning is idle", function()
		with_runtime(function(w)
			local ports = w.runtime.ports(w.deps)
			helpers.assert_eq(ports.busy(), false)
			w.running = true
			helpers.assert_eq(ports.busy(), true)
			w.running, w.idle = false, false
			helpers.assert_eq(ports.busy(), true)
		end)
	end)

	helpers.it("refuses to delete models it cannot list", function()
		with_runtime(function(w)
			local unknown = "error" .. LOG .. "The models to delete are not known: Ergopti's Ollama is not running."
			local ports = w.runtime.ports(w.deps)
			w.ready, w.names = false, { "a" }
			helpers.assert_eq(ports.delete_models(w.answer), "answered")
			w.ready, w.names = true, "a"
			ports.delete_models(w.answer)
			helpers.assert_eq(w.done, { false, false })
			helpers.assert_eq(w.logged(unknown), 2)
		end)
	end)

	helpers.it("logs the number deleted or the model refused", function()
		with_runtime(function(w)
			local ports = w.runtime.ports(w.deps)
			w.names = { "a", "b" }
			ports.delete_models(w.answer)
			helpers.assert_eq(w.logged("info" .. LOG .. "Deleted 2 model(s) of Ergopti's Ollama."), 1)
			w.refuse = "b"
			ports.delete_models(w.answer)
			helpers.assert_eq(w.logged("error" .. LOG .. "The model 'b' could not be deleted."), 1)
			helpers.assert_eq(w.done, { true, false })
		end)
	end)

	helpers.it("stops only on an accepted, settled retirement", function()
		with_runtime(function(w)
			local ports = w.runtime.ports(w.deps)
			local refused = "error" .. LOG .. "Ergopti's Ollama refused to stop; nothing is removed."
			local stuck = "error" .. LOG .. "Ergopti's Ollama did not stop; nothing is removed."
			w.accepted, w.state = false, "settled"
			ports.stop(w.answer)
			helpers.assert_eq(w.done, { false })
			helpers.assert_eq(w.logged(refused), 1)
			w.accepted, w.state, w.done = true, "pending", {}
			ports.stop(w.answer)
			helpers.assert_eq(w.done, {}, "a pending retirement answers from its callback")
			w.settle(true)
			helpers.assert_eq(w.logged(stuck), 0)
			w.settle("yes")
			helpers.assert_eq(w.done, { true, false })
			helpers.assert_eq(w.logged(stuck), 1)
			w.state, w.done = "settled", {}
			ports.stop(w.answer)
			helpers.assert_eq(w.done, { true })
		end)
	end)
end)

helpers.describe("managed Ollama removal port", function()
	helpers.it("removes exactly the managed folder with one rm child", function()
		with_runtime(function(w)
			w.runtime.ports(w.deps).remove_files(false, w.answer)
			helpers.assert_eq(w.spawns, { { "/bin/rm", { "-R", "--", "/managed/ollama" } } })
			helpers.assert_eq(w.done, { true })
			helpers.assert_eq(#w.logs, 0)
			w.code = 1
			w.runtime.ports(w.deps).remove_files(false, w.answer)
			helpers.assert_eq(w.done, { true, false })
			helpers.assert_eq(w.logged("error" .. LOG
				.. "Ergopti's Ollama files could not be removed: permission denied."), 1)
		end)
	end)

	helpers.it("spawns nothing without a resolved folder", function()
		with_runtime(function(w)
			for _, directory in ipairs({ "", false, 7 }) do
				w.dir = directory or nil
				w.runtime.ports(w.deps).remove_files(false, w.answer)
			end
			helpers.assert_eq(w.spawns, {})
			helpers.assert_eq(w.done, { false, false, false })
			helpers.assert_eq(w.logged("error" .. LOG .. "The folder of Ergopti's Ollama could not be resolved."), 3)
		end)
	end)

	helpers.it("refuses a child that cannot start", function()
		with_runtime(function(w)
			for _, task in ipairs({ false, "task", {}, { start = function() return "yes" end } }) do
				w.task = task
				w.runtime.ports(w.deps).remove_files(false, w.answer)
			end
			helpers.assert_eq(w.done, { false, false, false, false })
			helpers.assert_eq(w.logged("error" .. LOG .. "The removal of Ergopti's Ollama could not start."), 4)
		end)
	end)
end)

helpers.describe("managed Ollama uninstall dialogs", function()
	helpers.it("asks both questions with their wording, then reports success", function()
		with_runtime(function(w)
			w.names, w.state = { "a" }, "settled"
			helpers.assert_eq(w.runtime.uninstall(w.ui, w.deps), true)
			helpers.assert_eq(w.alerts[1], { "<ollama.uninstall.confirm_title>", "<ollama.uninstall.confirm_body>",
				"<ollama.uninstall.confirm_button>", "<button.cancel>", "warning" })
			helpers.assert_eq(w.alerts[2], { "<ollama.uninstall.models_title>", "<ollama.uninstall.models_body>",
				"<ollama.uninstall.remove_models_button>", "<ollama.uninstall.keep_models_button>", "informational" })
			helpers.assert_eq(w.logged("start" .. LOG .. "Uninstalling Ergopti's Ollama (models removed)…"), 1)
			helpers.assert_eq(w.logged("success" .. LOG .. "Ergopti's Ollama is uninstalled."), 1)
			helpers.assert_eq(w.notices, { { "<ollama.uninstall.done_title>",
				"<ollama.uninstall.done_models>", "success" } })
		end)
	end)

	helpers.it("names the step that stopped it", function()
		with_runtime(function(w)
			w.accepted = false
			w.answers[2] = "<ollama.uninstall.keep_models_button>"
			helpers.assert_eq(w.runtime.uninstall(w.ui, w.deps, function(r) w.results[#w.results + 1] = r end), true)
			helpers.assert_eq(w.logged("start" .. LOG .. "Uninstalling Ergopti's Ollama (models kept)…"), 1)
			helpers.assert_eq(w.logged("error" .. LOG
				.. "The uninstall of Ergopti's Ollama stopped at its 'stop' step."), 1)
			helpers.assert_eq(w.notices, { { "<ollama.uninstall.failed_title>",
				"<ollama.uninstall.reason_stop>", "error" } })
			helpers.assert_eq(w.results[1].step, "stop")
			helpers.assert_eq(#w.results, 1)
		end)
	end)

	helpers.it("greys the rows unless the runtime answers exactly true", function()
		with_runtime(function(w)
			local _, getters = w.runtime.handlers({ installed = function() return "yes" end })
			helpers.assert_eq(getters.llm_ollama_installed(), false)
			helpers.assert_eq(getters.llm_ollama_absent(), true)
			_, getters = w.runtime.handlers({ installed = function() return true end })
			helpers.assert_eq(getters.llm_ollama_absent(), false)
		end)
	end)
end)

--- Installs the production owners the module requires by name.
local function production(w, menu)
	package.loaded["ai.ui.menu"] = menu
	package.loaded["ai.engine.ollama.deps_checker"] = w.deps.deps_checker
	package.loaded["ai.engine.api.ollama"] = w.deps.api_ollama
	package.loaded["ai.engine.ollama.binary"] = { native_managed_install_dir = w.deps.install_dir }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = w.deps.spawn }
	w.state = "settled"
end

helpers.describe("managed Ollama uninstall production owners", function()
	helpers.it("deletes through the active models manager and removes through the shell runner", function()
		with_runtime(function(w)
			local deleted = {}
			local models = {
				ollama_installed_model_names = function() return { "a", "b" } end,
				delete_ollama_model = function(name, done)
					deleted[#deleted + 1] = name
					done(true)
					return true
				end,
			}
			production(w, { active_models_manager = function() return models end })
			w.runtime.uninstall(w.ui, nil, function(r) w.results[#w.results + 1] = r end)
			helpers.assert_eq(deleted, { "a", "b" })
			helpers.assert_eq(w.spawns, { { "/bin/rm", { "-R", "--", "/managed/ollama" } } })
			helpers.assert_eq(w.results[1].ok, true)
		end)
	end)

	helpers.it("waits for the answer of an accepted deletion", function()
		with_runtime(function(w)
			local settle
			local models = {
				ollama_installed_model_names = function() return { "a" } end,
				delete_ollama_model = function(_, done) settle = done; return true end,
			}
			production(w, { active_models_manager = function() return models end })
			w.runtime.uninstall(w.ui, nil, function(r) w.results[#w.results + 1] = r end)
			helpers.assert_eq(#w.results, 0)
			settle(true)
			helpers.assert_eq(w.results[1].ok, true)
		end)
	end)

	helpers.it("treats an unacknowledged deletion as refused", function()
		with_runtime(function(w)
			local models = {
				ollama_installed_model_names = function() return { "a" } end,
				delete_ollama_model = function() return nil end,
			}
			production(w, { active_models_manager = function() return models end })
			w.runtime.uninstall(w.ui, nil, function(r) w.results[#w.results + 1] = r end)
			helpers.assert_eq(w.results[1].step, "models")
			helpers.assert_eq(w.spawns, {})
		end)
	end)

	for kind, menu in pairs({ absent = false, bare = {}, idle = { active_models_manager = function() return nil end } }) do
		helpers.it("cannot list models with a " .. kind .. " menu", function()
			with_runtime(function(w)
				production(w, menu or nil)
				w.runtime.uninstall(w.ui, nil, function(r) w.results[#w.results + 1] = r end)
				helpers.assert_eq(w.results[1].step, "models")
				helpers.assert_eq(w.spawns, {})
			end)
		end)
	end
end)
