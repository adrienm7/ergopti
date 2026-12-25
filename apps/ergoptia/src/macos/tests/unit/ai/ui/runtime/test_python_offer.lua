--- tests/unit/ai/ui/runtime/test_python_offer.lua

--- ==============================================================================
--- MODULE: Native Python Offer Contract
--- DESCRIPTION:
--- Exact dialog text and arguments, the launch failures of both buttons, the
--- single-dialog guard and the deferred scheduling of the offer.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"ai.ui.python_runtime_offer", "core.logger.engine.logger", "core.ui.engine.dialog_util",
	"core.timing.engine.deferred_work", "core.process.adapters.shell_runner", "core.i18n.engine.i18n",
}
local LOG = "|ai.ui.python_runtime_offer|"

--- Runs a scenario against the real offer over recording ports.
local function with_offer(scenario)
	helpers.with_fresh_modules(OWNED, function()
		local w = { logs = {}, jobs = {}, dialogs = {}, spawns = {}, started = 0, answer = 3, commits = true }
		local logger = {}
		for _, level in ipairs({ "info", "warn", "error", "debug" }) do
			logger[level] = function(module_name, message, ...)
				w.logs[#w.logs + 1] = level .. "|" .. module_name .. "|" .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.engine.dialog_util"] = { choose = function(...)
			w.dialogs[#w.dialogs + 1] = table.pack(...)
			if w.on_dialog then w.on_dialog() end
			return w.answer
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, run, label)
			if not w.commits then return false end
			w.jobs[#w.jobs + 1] = { delay = delay, run = run, label = label }
			return true
		end }
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(executable, args, on_done)
			w.spawns[#w.spawns + 1] = { executable, args, on_done }
			if w.spawn then return w.spawn() end
			return { start = function() w.started = w.started + 1; return true end }
		end }
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return "<" .. key .. ">" end,
			format = function(key, ...) return key .. "(" .. table.concat({ ... }, "|") .. ")" end,
		}
		w.offer = require("ai.ui.python_runtime_offer")
		--- Runs the jobs scheduled so far.
		function w.run()
			local jobs = w.jobs
			w.jobs = {}
			for _, job in ipairs(jobs) do job.run() end
		end
		function w.logged(line)
			for _, got in ipairs(w.logs) do if got == line then return true end end
			return false
		end
		scenario(w)
	end)
end

local ACTION = "python.install_action(<python.install_tools_button>|<python.download_button>)"

helpers.describe("native Python offer text", function()
	helpers.it("lists each interpreter with its architectures for the needed processor", function()
		with_offer(function(w)
			local title, body = w.offer.message_for({ kind = "python_not_native", native = "x86_64", found = {
				{ path = "/a", archs = { "arm64", "arm64e" } }, { path = "/b" },
			} })
			helpers.assert_eq(title, "<python.not_native_title>")
			helpers.assert_eq(body, "python.not_native_body(<mlx.machine_intel>|• /a (arm64, arm64e)\n• /b (?))\n\n" .. ACTION)
			local _, silicon = w.offer.message_for({ kind = "python_not_native", native = "arm64" })
			helpers.assert_eq(silicon, "python.not_native_body(<mlx.machine_apple_silicon>|)\n\n" .. ACTION)
		end)
	end)

	helpers.it("reads any other state as a missing Python", function()
		with_offer(function(w)
			for _, state in ipairs({ { kind = "python_missing" }, "python_not_native", false }) do
				local title, body = w.offer.message_for(state or nil)
				helpers.assert_eq(title, "<python.missing_title>")
				helpers.assert_eq(body, "<python.missing_body>\n\n" .. ACTION)
			end
		end)
	end)
end)

helpers.describe("native Python offer dialog", function()
	helpers.it("shows one deferred dialog with the newest state and both buttons", function()
		with_offer(function(w)
			helpers.assert_eq(w.offer.offer({ kind = "python_not_native" }), true)
			helpers.assert_eq(w.offer.offer({ kind = "python_missing" }), true)
			helpers.assert_eq(#w.jobs, 1)
			helpers.assert_eq(w.jobs[1].delay, 0)
			helpers.assert_eq(w.jobs[1].label, "python_runtime_offer.present")
			helpers.assert_eq(#w.dialogs, 0)
			w.run()
			helpers.assert_eq(#w.dialogs, 1)
			local shown = w.dialogs[1]
			helpers.assert_eq(shown[1], "<python.missing_title>")
			helpers.assert_eq(shown[2], "<python.missing_body>\n\n" .. ACTION)
			helpers.assert_eq(shown[3], { "<python.install_tools_button>", "<python.download_button>" })
			helpers.assert_eq(shown[4], "<common.later>")
			helpers.assert_eq(shown[5], "<common.ok>")
			helpers.assert_true(w.logged("warn" .. LOG .. "Offering a native Python install (python_missing)."))
			helpers.assert_true(w.logged("info" .. LOG .. "Native Python install declined."))
			helpers.assert_eq(#w.spawns, 0)
			w.offer.offer(nil)
			w.run()
			helpers.assert_eq(#w.dialogs, 2, "a settled dialog frees the next one")
		end)
	end)

	for _, case in ipairs({
		{ 1, "/usr/bin/xcode-select", { "--install" }, "Apple's command line tools installer" },
		{ 2, "/usr/bin/open", { "https://www.python.org/downloads/macos/" }, "The python.org download page" },
	}) do
		helpers.it("starts exactly " .. case[2] .. " and logs it", function()
			with_offer(function(w)
				w.answer = case[1]
				w.offer.offer(nil)
				w.run()
				helpers.assert_eq(#w.spawns, 1)
				helpers.assert_eq(w.spawns[1][1], case[2])
				helpers.assert_eq(w.spawns[1][2], case[3])
				helpers.assert_nil(w.spawns[1][3])
				helpers.assert_eq(w.started, 1)
				helpers.assert_true(w.logged("info" .. LOG .. case[4] .. " started."))
				helpers.assert_eq(w.logged("info" .. LOG .. "Native Python install declined."), false)
			end)
		end)
		for kind, spawn in pairs({
			none = function() return nil end,
			refused = function() return { start = function() return false end } end,
			truthy = function() return { start = function() return "yes" end } end,
			raised = function() error("spawn failed") end,
		}) do
			helpers.it("reports a " .. kind .. " launch of " .. case[2], function()
				with_offer(function(w)
					w.answer, w.spawn = case[1], spawn
					w.offer.offer(nil)
					w.run()
					local expected = "error" .. LOG .. case[4] .. " could not start: "
					helpers.assert_contains(w.logs[#w.logs], expected)
					helpers.assert_eq(w.logged("info" .. LOG .. case[4] .. " started."), false)
				end)
			end)
		end
	end
end)

helpers.describe("native Python offer dialog and scheduling", function()
	helpers.it("opens no second dialog over an open one, until reset", function()
		with_offer(function(w)
			w.on_dialog = function()
				w.on_dialog = nil
				w.offer.offer(nil)
				w.run()
			end
			w.offer.offer(nil)
			w.run()
			helpers.assert_eq(#w.dialogs, 1)
			helpers.assert_true(w.logged("info" .. LOG .. "A Python dialog is already open; this refusal is only logged."))
			w.on_dialog = function()
				w.on_dialog = nil
				w.offer.reset()
				w.offer.offer(nil)
				w.run()
			end
			w.offer.offer(nil)
			w.run()
			helpers.assert_eq(#w.dialogs, 3)
		end)
	end)

	helpers.it("logs a dialog that cannot be shown and recovers", function()
		with_offer(function(w)
			w.answer = 1
			w.on_dialog = function() error("no window server") end
			w.offer.offer(nil)
			w.run()
			helpers.assert_contains(w.logs[#w.logs], "error" .. LOG .. "The Python dialog could not be shown: ")
			helpers.assert_eq(#w.spawns, 0)
			w.on_dialog = nil
			w.offer.offer(nil)
			w.run()
			helpers.assert_eq(#w.spawns, 1)
		end)
	end)

	helpers.it("refuses an uncommitted schedule and retries on the next offer", function()
		with_offer(function(w)
			w.commits = false
			helpers.assert_eq(w.offer.offer(nil), false)
			helpers.assert_true(w.logged("error" .. LOG .. "The Python dialog could not be scheduled."))
			w.commits = true
			helpers.assert_eq(w.offer.offer(nil), true)
			helpers.assert_eq(#w.jobs, 1)
		end)
	end)

	helpers.it("schedules afresh after a reset", function()
		with_offer(function(w)
			w.offer.offer(nil)
			w.offer.reset()
			w.offer.offer(nil)
			helpers.assert_eq(#w.jobs, 2)
		end)
	end)
end)
