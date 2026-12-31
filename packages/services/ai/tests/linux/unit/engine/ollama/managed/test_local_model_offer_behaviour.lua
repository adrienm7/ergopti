--- tests/unit/ai/engine/ollama/managed/test_local_model_offer_behaviour.lua

--- ==============================================================================
--- MODULE: Missing Local Model Offer Behavior
--- DESCRIPTION:
--- Drives the missing-model offer over fake native owners: the exact dialog and
--- notification it builds, the installer it hands the model to, every change of
--- the request that withdraws it, and when a posted notice may be posted again.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULE = "ai.engine.ollama.local_model_offer"
local SHELL, MODAL = "core.process.adapters.shell_runner", "core.ui.ui.modal"
local DIALOG, TITLES = "core.ui.ui.native_dialog", "core.ui._generated.window_titles"
local NOTIFIER, DOWNLOAD = "platform.focus.application_notifier", "ai.engine.local_servers.model_download"
local I18N, LOGGER = "core.i18n.engine.i18n", "core.logger.engine.shim"
local Errors = require("diagnostics._generated.adapter_errors")
local ORIGIN, OTHER = "http://127.0.0.1:11435", "http://127.0.0.1:11434"
local TITLE = "[llm.local_model.missing_title {1}]"

--- The fake catalogue's text of a key, filled as a model placeholder would be.
local function text(key, model)
	return "[llm.local_model." .. key .. " " .. model .. "]"
end

--- Runs body(world) over the fakes, then restores every module.
local function with_offer(body)
	local names = { MODULE, SHELL, MODAL, DIALOG, TITLES, NOTIFIER, DOWNLOAD, I18N, LOGGER }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local w = { logs = {}, commands = {}, notices = {}, installs = {}, sent = true, answer = { true }, installed = { true, true } }
	package.loaded[I18N] = { get = function(key) return "[" .. key .. " {1}]" end }
	local logger = {}
	for _, level in ipairs({ "start", "success", "warn", "info", "error", "debug" }) do
		logger[level] = function(component, message, ...)
			helpers.assert_eq(component, MODULE)
			w.logs[#w.logs + 1] = level .. ": " .. string.format(message, ...)
			if w.on_log then w.on_log(level) end
		end
	end
	package.loaded[LOGGER] = logger
	package.loaded[TITLES] = { compose = function(title) return "Ergopti " .. title end }
	package.loaded[DIALOG] = { command = function() return "dialog" end }
	package.loaded[SHELL] = {
		quote = function(value) return "<" .. value .. ">" end,
		exec_checked = function(command)
			w.commands[#w.commands + 1] = command
			if w.during then w.during() end
			return unpack(w.answer, 1, 5)
		end,
	}
	package.loaded[MODAL] = { run = function(callback, options) w.modal_options = options; return callback() end }
	package.loaded[NOTIFIER] = { send = function(message, options)
		w.notices[#w.notices + 1] = { message, options }
		if w.on_notice then w.on_notice() end
		return w.sent
	end }
	package.loaded[DOWNLOAD] = { start = function(...)
		w.installs[#w.installs + 1] = { ... }
		if w.on_install then w.on_install() end
		return unpack(w.installed, 1, 2)
	end }
	local ok, failure = pcall(function()
		w.offer = helpers.load_module(MODULE)
		w.failure = { reason = "model_missing", model = "Qwen", base_url = ORIGIN }
		function w.handle(opts, failure_override) return w.offer.handle(failure_override or w.failure, opts) end
		function w.automatic(base_url, model)
			return w.offer.handle({ reason = "model_missing", model = model or "qwen", base_url = base_url or ORIGIN }, { automatic = true })
		end
		body(w)
	end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	assert(ok, failure)
end

--- Asserts an offer that was handled without attempting a download.
local function only_handled(w, opts, label)
	local handled, downloading = w.handle(opts)
	helpers.assert_eq(handled, true, label)
	helpers.assert_nil(downloading, label)
	helpers.assert_eq(w.installs, {}, label)
end

helpers.describe("Missing local model offer: native owners", function()
	helpers.it("asks with the composed title, the named model and a cancel default", function()
		with_offer(function(w)
			local observer = function() end
			w.failure.model = "50%1:7b"
			local handled, downloading = w.handle({ modal_observer = observer })
			helpers.assert_eq(handled, true)
			helpers.assert_eq(downloading, true)
			helpers.assert_eq(w.commands, { "dialog --question --no-markup --default-cancel --title=<Ergopti " .. TITLE
				.. "> --text=<" .. text("missing_body", "50%1:7b") .. "> --ok-label=<[menu.llm.btn_download {1}]>"
				.. " --cancel-label=<[common.cancel {1}]>" })
			helpers.assert_eq(w.modal_options.observer, observer)
			w.handle(nil)
			helpers.assert_nil(w.modal_options.observer, "a request without options has no observer")
		end)
	end)

	helpers.it("hands the model, its callbacks and its admission to the download owner", function()
		with_offer(function(w)
			local retired = function() end
			w.handle({ on_retired = retired })
			local call = w.installs[1]
			helpers.assert_eq({ call[1], call[2], call[3] }, { ORIGIN, "Qwen", "Qwen" })
			helpers.assert_type(call[4], "function")
			helpers.assert_eq(call[5](), true)
			helpers.assert_eq(call[6], retired)
			helpers.assert_eq(w.logs, { "start: Downloading explicitly requested local model 'Qwen'…" })
			helpers.assert_eq(w.notices, {})
		end)
	end)

	helpers.it("a refused question downloads and notifies nothing", function()
		with_offer(function(w)
			w.answer = { false, "", "exited", Errors.COMMAND_EXITED_NONZERO, 1 }
			only_handled(w)
			helpers.assert_eq(w.notices, {})
			helpers.assert_eq(w.logs, {})
		end)
	end)

	helpers.it("a question that could not be shown notifies instead, whatever failed", function()
		for _, answer in ipairs({ { false, "", "exited", Errors.COMMAND_EXITED_NONZERO, 2 }, { false, "", "failed", "other", 1 },
			{ nil }, { "yes" } }) do
			with_offer(function(w)
				w.answer = answer
				only_handled(w)
				helpers.assert_eq(w.notices, { { text("missing_notice", "Qwen"), { title = TITLE, level = "warning" } } })
				helpers.assert_eq(w.logs, { "warn: Missing-model confirmation could not be shown: Qwen." })
			end)
		end
	end)

	helpers.it("logs a fallback notice that was refused, and not one that was sent", function()
		for _, sent in ipairs({ false, "queued" }) do
			with_offer(function(w)
				w.answer, w.sent = { nil }, sent
				only_handled(w)
				helpers.assert_eq(w.logs[2], "warn: Missing-model notification was refused: Qwen.")
			end)
		end
		with_offer(function(w)
			w.answer = { nil }
			w.on_notice = function() error(true, 0) end
			only_handled(w)
			helpers.assert_eq(#w.logs, 2)
		end)
	end)
end)

helpers.describe("Missing local model offer: native owners: download acquisition", function()
	helpers.it("reports a download only when the owner both handled and acquired it", function()
		for _, answer in ipairs({ { true, false }, { false, true }, { true, "queued" }, { "yes", true } }) do
			with_offer(function(w)
				w.installed = answer
				local handled, downloading = w.handle()
				helpers.assert_eq({ handled, downloading }, { true, false })
				helpers.assert_eq(w.logs[2], "warn: Local model 'Qwen' download was refused.")
			end)
		end
		with_offer(function(w)
			w.on_install = function() error(true, 0) end
			local handled, downloading = w.handle()
			helpers.assert_eq({ handled, downloading }, { true, false })
			helpers.assert_eq(#w.logs, 2)
		end)
	end)

	helpers.it("an automatic notice never loads the download owner", function()
		with_offer(function(w)
			package.loaded[DOWNLOAD] = nil
			local preload = package.preload[DOWNLOAD]
			local loads = 0
			package.preload[DOWNLOAD] = function() loads = loads + 1; return { start = function() end } end
			local ok, handled = pcall(w.automatic)
			package.preload[DOWNLOAD] = preload
			helpers.assert_eq({ ok, handled, loads }, { true, true, 0 })
			helpers.assert_eq(#w.notices, 1)
		end)
	end)
end)

helpers.describe("Missing local model offer: withdrawn requests", function()
	helpers.it("a caller that is not exactly current is never asked", function()
		for _, current in ipairs({ function() return false end, function() return "yes" end, function() error(true, 0) end }) do
			with_offer(function(w)
				only_handled(w, { current = current })
				only_handled(w, { current = current, automatic = true })
				helpers.assert_eq(w.commands, {})
				helpers.assert_eq(w.notices, {})
			end)
		end
	end)

	helpers.it("a request changed under the question starts and notifies nothing", function()
		local changes = {
			reason = function(w) w.failure.reason = "model_load_failed" end,
			model = function(w) w.failure.model = "other" end,
			origin = function(w) w.failure.base_url = OTHER end,
			current = function(_, opts) opts.current = function() return true end end,
			complete = function(_, opts) opts.on_complete = function() end end,
			retired = function(_, opts) opts.on_retired = function() end end,
			owner = function(w) w.offer._reset_for_test({}) end,
			installer = function(w) package.loaded[DOWNLOAD] = { start = package.loaded[DOWNLOAD].start } end,
			start = function() package.loaded[DOWNLOAD].start = function() return true, true end end,
		}
		for label, change in pairs(changes) do
			for _, answer in ipairs({ { true }, { nil } }) do
				with_offer(function(w)
					local opts = {}
					w.answer, w.during = answer, function() change(w, opts) end
					only_handled(w, opts, label)
					helpers.assert_eq(#w.commands, 1, label)
					helpers.assert_eq(w.notices, {}, label)
					helpers.assert_eq(w.logs, {}, label)
				end)
			end
		end
	end)

	helpers.it("an injected installer replaced under the question is refused", function()
		with_offer(function(w)
			local installs = 0
			local deps = { install = function() installs = installs + 1; return true end }
			w.offer._reset_for_test(deps)
			helpers.assert_eq({ w.handle() }, { true, true })
			helpers.assert_eq(installs, 1)
			w.during = function() deps.install = function() installs = installs + 1; return true end end
			only_handled(w)
			helpers.assert_eq(installs, 1)
		end)
	end)

	helpers.it("a question that raises never installs, whatever it raised", function()
		with_offer(function(w)
			w.offer._reset_for_test({ confirm = function() error(true, 0) end })
			only_handled(w)
			helpers.assert_eq(#w.notices, 1)
		end)
	end)

	helpers.it("an automatic notice does not depend on the installer it never uses", function()
		with_offer(function(w)
			local deps, posted = { install = function() end }, 0
			deps.notify = function() posted = posted + 1; deps.install = function() end; return true end
			w.offer._reset_for_test(deps)
			w.automatic(); w.automatic()
			helpers.assert_eq(posted, 1)
		end)
	end)

	helpers.it("an admission that changes the request it admits is refused", function()
		with_offer(function(w)
			only_handled(w, { current = function() w.failure.model = "other"; return true end })
			helpers.assert_eq(w.commands, {})
		end)
	end)
end)

helpers.describe("Missing local model offer: withdrawn requests: late withdrawal", function()
	helpers.it("a request withdrawn as the download is announced starts nothing", function()
		with_offer(function(w)
			local live = true
			w.on_log = function(level) if level == "start" then live = false end end
			only_handled(w, { current = function() return live end })
			helpers.assert_eq(#w.logs, 1)
		end)
	end)

	helpers.it("one question at a time; the next one is free once it closed, even by raising", function()
		with_offer(function(w)
			w.answer = { false, "", "exited", Errors.COMMAND_EXITED_NONZERO, 1 }
			-- Recorded, not asserted, inside the question: the offer protects that call.
			local nested
			w.during = function() nested = { w.handle() } end
			only_handled(w)
			helpers.assert_eq(nested, { true }, "a second request is handled, not asked")
			helpers.assert_eq(#w.commands, 1)
			w.during = function() error("dialog") end
			only_handled(w)
			helpers.assert_eq(#w.commands, 2)
			only_handled(w)
			helpers.assert_eq(#w.commands, 3)
		end)
	end)

	helpers.it("resetting releases a question left open", function()
		with_offer(function(w)
			w.during = function()
				w.during = nil
				w.offer._reset_for_test({})
				w.handle()
			end
			w.handle()
			helpers.assert_eq(#w.commands, 2)
			helpers.assert_eq(#w.installs, 1, "only the question of the live owner installs")
		end)
	end)
end)

helpers.describe("Missing local model offer: notices", function()
	helpers.it("posts one notice per origin and model, and downloads nothing", function()
		with_offer(function(w)
			helpers.assert_eq({ w.automatic() }, { true })
			helpers.assert_eq({ w.automatic(ORIGIN, "QWEN:latest") }, { true })
			helpers.assert_eq(w.notices, { { text("missing_notice", "qwen"), { title = TITLE, level = "warning" } } })
			w.automatic(ORIGIN, "qwen:2b")
			helpers.assert_eq(#w.notices, 2)
			w.automatic(OTHER)
			helpers.assert_eq(#w.notices, 3)
			w.automatic(); w.automatic(OTHER)
			helpers.assert_eq(#w.notices, 3)
			helpers.assert_eq(w.commands, {})
			helpers.assert_eq(w.installs, {})
			helpers.assert_eq(w.logs, {})
			w.offer._reset_for_test()
			w.automatic()
			helpers.assert_eq(#w.notices, 4)
		end)
	end)

	helpers.it("an automatic option that is not exactly true asks", function()
		with_offer(function(w)
			w.handle({ automatic = "yes" })
			helpers.assert_eq(#w.commands, 1)
			helpers.assert_eq(w.notices, {})
		end)
	end)

	helpers.it("a notice that was not delivered is logged and posted again", function()
		with_offer(function(w)
			for _, sent in ipairs({ false, "queued" }) do
				w.sent = sent
				w.automatic()
			end
			w.on_notice = function() error(true, 0) end
			w.automatic()
			w.on_notice, w.sent = nil, true
			helpers.assert_eq(w.logs, { "warn: Missing-model notification was refused: qwen.",
				"warn: Missing-model notification was refused: qwen.", "warn: Missing-model notification was refused: qwen." })
			w.automatic(); w.automatic()
			helpers.assert_eq(#w.notices, 4)
			helpers.assert_eq(#w.logs, 3)
		end)
	end)

	helpers.it("a notice delivered for a withdrawn request does not silence the next one", function()
		with_offer(function(w)
			local live = true
			w.on_notice = function() live = false end
			w.handle({ automatic = true, current = function() return live end })
			w.on_notice = nil
			w.automatic(); w.automatic()
			helpers.assert_eq(#w.notices, 2)
			helpers.assert_eq(w.logs, {})
		end)
	end)
end)

helpers.describe("Missing local model offer: notices: completed downloads", function()
	helpers.it("a completed download reports to its caller and lets a later loss notify again", function()
		with_offer(function(w)
			local completed = 0
			w.automatic()
			w.handle({ on_complete = function() completed = completed + 1 end })
			local done = w.installs[1][4]
			done(false)
			done("yes")
			helpers.assert_eq(completed, 0)
			helpers.assert_eq({ w.logs[2], w.logs[3] }, { "warn: Local model 'Qwen' download failed.", "warn: Local model 'Qwen' download failed." })
			w.automatic()
			helpers.assert_eq(#w.notices, 1, "a failed download keeps the notice")
			done(true)
			helpers.assert_eq(completed, 1)
			helpers.assert_eq(w.logs[4], "success: Local model 'Qwen' downloaded.")
			w.automatic()
			helpers.assert_eq(#w.notices, 2)
			-- The notice now posted is not the one this download answered.
			done(true)
			w.automatic()
			helpers.assert_eq(#w.notices, 2)
		end)
	end)

	helpers.it("a completed download without a caller, or a withdrawn one, stays silent", function()
		with_offer(function(w)
			w.handle({ on_complete = "not callable" })
			w.installs[1][4](true)
			helpers.assert_eq(#w.logs, 2)
			local completed, live = 0, true
			w.automatic()
			w.handle({ current = function() return live end, on_complete = function() completed = completed + 1 end })
			live = false
			local lines = #w.logs
			w.installs[2][4](true)
			w.installs[2][4](false)
			helpers.assert_eq({ completed, #w.logs }, { 0, lines })
			w.automatic()
			helpers.assert_eq(#w.notices, 1, "the withdrawn download did not clear the notice")
		end)
	end)

	helpers.it("a notice posted after the consent survives that download", function()
		with_offer(function(w)
			w.handle()
			w.automatic()
			w.installs[1][4](true)
			w.automatic()
			helpers.assert_eq(#w.notices, 1)
		end)
	end)

	helpers.it("a failure that names no missing model is not handled", function()
		with_offer(function(w)
			helpers.assert_eq(w.offer.handle({ reason = "other", model = "qwen", base_url = ORIGIN }), false)
			helpers.assert_eq(w.offer.handle({ reason = "model_missing", model = "qwen" }, { automatic = true }), false)
			helpers.assert_eq({ #w.commands, #w.notices }, { 0, 0 })
		end)
	end)
end)

return true
