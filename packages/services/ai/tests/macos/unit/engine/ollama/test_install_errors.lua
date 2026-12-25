--- tests/unit/ai/engine/ollama/test_install_errors.lua

--- ==============================================================================
--- MODULE: macOS Managed Ollama Install Error Tests
--- DESCRIPTION:
--- OLL-05 of the 2026-11-20 managed Ollama campaign: every failed install exited
--- 78 and showed « send the diagnostics report », a network outage included,
--- since no production script printed the network and checksum markers. The
--- installer now prints one evidence line (OLLAMA_INSTALL_FAILURE) that the
--- shared classes of _shared/ai/data/ollama_install_errors.json name. Replays
--- the shared corpus and drives the real checker with fake task output; nothing
--- is downloaded (ollama-install-errors).
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.backends.runtime_selection_install_fixture")
local InstallErrors = require("ai.engine.ollama.install_errors")

local function corpus()
	local path = assert(require("core.fs.engine.paths").shared("tests/corpus/llm/ollama_install_error_vectors.json"))
	local handle = assert(io.open(path, "rb"))
	local raw = handle:read("*a")
	handle:close()
	return require("core.text.engine.json").decode(raw)
end

--- Runs one install that prints `stdout` and exits `code`.
--- @param code integer Exit code.
--- @param stdout string Final stdout.
--- @param key string Expected locale key, resolved inside the fixture scope.
--- @return string message The published failure message.
--- @return string expected The localized words for `key`.
--- @return string refused The refused pinned runtime's words, every failure's before OLL-05.
local function failure_for(code, stdout, key)
	local message, expected, refused
	Fixture.scoped(function()
		local state = Fixture.new_state()
		local checker = Fixture.load_ollama_checker(state)
		helpers.assert_true(Fixture.start_verification(state, checker, function() end))
		state.tasks[1].done(code, stdout, "Managed Ollama runtime admission refused.\n")
		message = checker.get_failure_message()
		expected = require("core.i18n.engine.i18n").get(key)
		refused = require("core.i18n.engine.i18n").get("ollama.error_runtime_refused")
	end)()
	return message, expected, refused
end

helpers.describe("Managed Ollama install errors (ollama-install-errors)", function()
	helpers.it("ollama-install-error-vectors: classes every shared vector as Windows and Linux do", function()
		local classifier = require("ai.engine.ollama.install_error_messages").classifier()
		local vectors = corpus()
		helpers.assert_true(#vectors.cases > 0, "the corpus names its cases")
		for _, case in ipairs(vectors.cases) do
			local class = classifier.classify(case.evidence)
			helpers.assert_eq(class, case.class, case.id)
			helpers.assert_eq(classifier.message_key(class), "ollama.install_error." .. class, case.id)
		end
		for _, case in ipairs(vectors.free_space) do
			helpers.assert_eq(InstallErrors.fits(case.asset_bytes, case.unpacked_bytes, case.margin_bytes, case.free_bytes),
				case.fits, case.id)
		end
		-- OLL-14: a model pull that filled the disk shows the full disk.
		helpers.assert_true(#vectors.pull_cases > 0, "the corpus names its pull cases")
		local Messages = require("ai.engine.ollama.install_error_messages")
		for _, case in ipairs(vectors.pull_cases) do
			local key, class, level = Messages.for_pull(case.pull_class)
			helpers.assert_eq(class, case.class, case.id)
			helpers.assert_eq(key, case.class and ("ollama.pull_error." .. case.class) or nil, case.id)
			helpers.assert_eq(level, case.level, case.id)
		end
	end)

	helpers.it("a network outage names the network, not the diagnostics report", function()
		local message, expected, refused = failure_for(78,
			"OLLAMA_INSTALLING\nOLLAMA_INSTALL_FAILURE phase=download reason=connect\n", "ollama.install_error.network")
		helpers.assert_eq(message, expected)
		helpers.assert_true(message ~= refused, "the network words are not the refused runtime's")
	end)
end)

helpers.describe("Managed Ollama install without a network (ollama-install-errors)", function()
	-- Maintainer report 2026-12-18: an offline Mac's runtime download logged
	-- ERROR lines although nothing had failed. The helper's typed network fact,
	-- not its evidence words, decides the level; the window still names the cause.
	for _, case in ipairs({
		{ fact = "native:offline", calm = true },
		{ fact = "native:connect", calm = true },
		{ fact = "native:certificate", calm = false },
		{ fact = nil, calm = false },
	}) do
		helpers.it("ollama-install-offline: a download failing with " .. tostring(case.fact) .. " is logged at "
			.. (case.calm and "INFO" or "ERROR"), function()
			local Logger = require("core.logger.engine.logger")
			local saved_info, saved_error = Logger.info, Logger.error
			local seen = { info = {}, error = {} }
			Logger.info = function(_, template, ...) seen.info[#seen.info + 1] = string.format(template, ...) end
			Logger.error = function(_, template, ...) seen.error[#seen.error + 1] = string.format(template, ...) end
			local ok, err = pcall(function()
				local stdout = "OLLAMA_INSTALLING\n" .. (case.fact and ("OLLAMA_INSTALL_NETWORK " .. case.fact .. "\n") or "")
					.. "OLLAMA_INSTALL_FAILURE phase=download reason=connect\n"
				local message, expected = failure_for(78, stdout, "ollama.install_error.network")
				helpers.assert_eq(message, expected, "the window names the network")
			end)
			Logger.info, Logger.error = saved_info, saved_error
			if not ok then error(err, 0) end
			local function names(lines, needle)
				for _, line in ipairs(lines) do
					if line:find(needle, 1, true) then return true end
				end
				return false
			end
			for _, needle in ipairs({ "Ollama install failed with class network", "Ollama bootstrap failed (exit=78)",
				"Ollama bootstrap ended with exit=78" }) do
				helpers.assert_eq(names(seen.info, needle), case.calm, "INFO: " .. needle)
				helpers.assert_eq(names(seen.error, needle), not case.calm, "ERROR: " .. needle)
			end
		end)
	end

	helpers.it("ollama-install-offline: a network fact proves the receipt its worker reason or curl status names", function()
		local Messages = require("ai.engine.ollama.install_error_messages")
		helpers.assert_eq(Messages.network_report("native:offline").kind, "offline")
		helpers.assert_eq(Messages.network_report("native:offline").cause, "offline")
		helpers.assert_eq(Messages.network_report("native:connect").cause, "unreachable")
		helpers.assert_eq(Messages.network_report("native:certificate").kind, "error")
		helpers.assert_eq(Messages.network_report("curl:60").cause, "certificate")
		helpers.assert_eq(Messages.network_report("curl:6").kind, "error", "an unproven curl stage names no cause")
		helpers.assert_eq(Messages.network_report("native:unheard_of"), nil, "an unnamed reason proves nothing")
		helpers.assert_eq(Messages.network_report(nil), nil)
	end)
end)

helpers.describe("Managed Ollama install failure words (ollama-install-errors)", function()
	helpers.it("a full disk names the disk", function()
		local message, expected = failure_for(78,
			"OLLAMA_INSTALLING\nOLLAMA_INSTALL_FAILURE phase=install reason=install_disk_full\n",
			"ollama.install_error.disk_full")
		helpers.assert_eq(message, expected)
	end)

	helpers.it("a corrupted download names the checksum", function()
		local message, expected = failure_for(78,
			"OLLAMA_INSTALLING\nOLLAMA_INSTALL_FAILURE phase=download reason=integrity\n", "ollama.install_error.checksum")
		helpers.assert_eq(message, expected)
	end)

	helpers.it("an unrecognised refusal names the unknown class", function()
		local message, expected = failure_for(78,
			"OLLAMA_INSTALLING\nOLLAMA_INSTALL_FAILURE phase=install reason=signature\n", "ollama.install_error.unknown")
		helpers.assert_eq(message, expected)
	end)

	helpers.it("the evidence line is never shown as a script line", Fixture.scoped(function()
		local state = Fixture.new_state()
		local logs = {}
		state.window = {}
		for key, value in pairs(Fixture.WINDOW_STUB) do state.window[key] = value end
		state.window.is_active = function() return true end
		state.window.append_log = function(line) logs[#logs + 1] = line end
		local checker = Fixture.load_ollama_checker(state)
		helpers.assert_true(Fixture.start_verification(state, checker))
		local task = state.tasks[1]
		helpers.assert_true(task.stream(task, "OLLAMA_INSTALL_FAILURE phase=download reason=connect\n", ""))
		for _, line in ipairs(logs) do
			helpers.assert_true(not line:find("OLLAMA_INSTALL_FAILURE", 1, true), "protocol line shown: " .. line)
		end
		task.done(78, "", "")
		helpers.assert_eq(checker.get_failure_message(), require("core.i18n.engine.i18n").get("ollama.install_error.network"))
	end))
end)
