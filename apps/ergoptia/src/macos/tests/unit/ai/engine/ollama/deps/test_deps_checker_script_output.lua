--- tests/unit/ai/engine/ollama/deps/test_deps_checker_script_output.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Script Output
--- DESCRIPTION:
--- What the checker does with each line the running script prints: progress
--- percentages, protocol markers, private evidence lines and ordinary output,
--- and which of them may open or update the shared progress window.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

--- Runs `body` over a started bootstrap task.
local function running(body, options)
	F.run(options, function(state, checker)
		helpers.assert_true(checker.check_and_install_deps(nil))
		body(state, state.tasks[1], checker)
	end)
end

--- The arguments of every window call of one name, one value per call.
local function values(state, name)
	local out = {}
	for _, call in ipairs(F.ui(state, name)) do out[#out + 1] = call.args[1] end
	return out
end

--- The script lines the checker copied into the log.
local function script_lines(state)
	local out = {}
	for _, line in ipairs(state.logs) do
		local text = line.message:match("^%[script%] (.*)$")
		if text then out[#out + 1] = line.level .. ":" .. text end
	end
	return out
end

helpers.describe("Ollama checker progress window", function()
	helpers.it("stays unopened for output that carries no marker", function()
		running(function(state, task)
			helpers.assert_eq(task:chunk("checking the runtime\n", ""), true)
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("opens the install window on the first marker", function()
		running(function(state, task)
			helpers.assert_eq(task:chunk("OLLAMA_INSTALLING\n", ""), true)
			helpers.assert_eq(F.writes(state), "show")
			helpers.assert_eq(F.ui(state, "show")[1].args[1], {
				kind = "ollama_install",
				title = "ollama.install_title",
				subtitle = "ollama.deps_step_installing",
			})
			helpers.assert_true(F.logged(state, "info", "Progress marker 'OLLAMA_INSTALLING'"))
		end)
	end)

	local markers = {
		OLLAMA_INSTALLING = "ollama.deps_step_installing",
		OLLAMA_VERIFIED = "ollama.deps_step_verified",
		OLLAMA_STARTING = "ollama.deps_step_starting",
		OLLAMA_READY = "ollama.deps_step_ready",
	}
	for marker, label in pairs(markers) do
		helpers.it("labels the step announced by " .. marker, function()
			running(function(state, task)
				task:chunk(marker .. "\n", "")
				helpers.assert_eq(F.ui(state, "show")[1].args[1].subtitle, label)
				helpers.assert_eq(script_lines(state), {})
				helpers.assert_eq(values(state, "set_detail"), {})
			end)
		end)
	end

	helpers.it("moves an open window to each new step once", function()
		running(function(state, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			task:chunk("OLLAMA_VERIFIED\n", "")
			task:chunk("OLLAMA_VERIFIED\n", "")
			task:chunk("OLLAMA_INSTALLING\n", "")
			helpers.assert_eq(F.writes(state), "show,set_step")
			helpers.assert_eq(values(state, "set_step"), { "ollama.deps_step_verified" })
		end)
	end)
end)

helpers.describe("Ollama checker progress window ownership", function()
	helpers.it("ignores a marker word that is only part of a line or comes from stderr", function()
		running(function(state, task)
			task:chunk("the OLLAMA_INSTALLING step\n", "OLLAMA_READY\n")
			helpers.assert_eq(F.ui(state, "show"), {})
		end)
	end)

	helpers.it("never takes over a window another operation is using", function()
		running(function(state, task)
			helpers.assert_eq(task:chunk("OLLAMA_INSTALLING\n", ""), true)
			task:chunk("downloading\nOLLAMA_DOWNLOAD_PROGRESS 5\n", "")
			task:chunk("OLLAMA_VERIFIED\n", "")
			helpers.assert_eq(F.writes(state), "")
		end, { ui_active = true, ui_session = 7 })
	end)

	helpers.it("opens nothing when the window cannot say whether it is busy", function()
		running(function(state, task)
			state.hooks.is_active = function() error("window gone") end
			task:chunk("OLLAMA_INSTALLING\n", "")
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("claims nothing when the window fails to open, and tries the next step", function()
		running(function(state, task)
			state.hooks.show = function()
				state.ui_active = false
				error("no webview")
			end
			task:chunk("OLLAMA_INSTALLING\n", "")
			task:chunk("still going\n", "")
			helpers.assert_eq(F.writes(state), "show")
			state.hooks.show = nil
			task:chunk("OLLAMA_VERIFIED\n", "")
			helpers.assert_eq(F.writes(state), "show,show")
		end)
	end)
end)

helpers.describe("Ollama checker script lines", function()
	helpers.it("copies an ordinary line to the log, the detail label and the log area", function()
		running(function(state, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			helpers.assert_eq(task:chunk("", "resolving host\n"), true)
			task:chunk("unpacking\r50 percent\n", "")
			helpers.assert_eq(script_lines(state),
				{ "info:resolving host", "info:unpacking", "info:50 percent" })
			helpers.assert_eq(values(state, "set_detail"), { "resolving host", "unpacking", "50 percent" })
			helpers.assert_eq(values(state, "append_log"), { "resolving host", "unpacking", "50 percent" })
		end)
	end)

	helpers.it("logs a line but writes no window it has not opened", function()
		running(function(state, task)
			task:chunk("plain line\nOLLAMA_DOWNLOAD_PROGRESS 9\n", "")
			helpers.assert_eq(script_lines(state), { "info:plain line" })
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("turns a progress line into a number on the bar and nothing else", function()
		running(function(state, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			task:chunk("OLLAMA_DOWNLOAD_PROGRESS 42\n", "")
			helpers.assert_eq(values(state, "set_progress"), { 42 })
			helpers.assert_eq(script_lines(state), {})
			helpers.assert_eq(F.writes(state), "show,set_progress")
		end)
	end)

	helpers.it("keeps blank lines and private evidence lines out of the log and the window", function()
		running(function(state, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			task:chunk("", "   \n\nOLLAMA_INSTALL_FAILURE disk full\nOLLAMA_INSTALL_NETWORK curl:6\n")
			helpers.assert_eq(script_lines(state), {})
			helpers.assert_eq(F.writes(state), "show")
		end)
	end)

	helpers.it("joins a line split between two reads", function()
		running(function(state, task)
			task:chunk("OLLAMA_INSTA", "half a ")
			task:chunk("LLING\n", "sentence\n")
			helpers.assert_eq(F.writes(state), "show")
			helpers.assert_eq(script_lines(state), { "info:half a sentence" })
		end)
	end)
end)

helpers.describe("Ollama checker window identity", function()
	helpers.it("stops writing once another operation replaces the window", function()
		running(function(state, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			state.ui_session = state.ui_session + 1
			task:chunk("late line\nOLLAMA_DOWNLOAD_PROGRESS 80\n", "")
			task:chunk("OLLAMA_VERIFIED\n", "")
			helpers.assert_eq(F.writes(state), "show")
			helpers.assert_eq(script_lines(state), { "info:late line" })
		end)
	end)

	local unreadable = {
		{ name = "the window has no session identity",
			arrange = function(window) window.session_id = nil end },
		{ name = "the session query only answers after the window opened",
			arrange = function(window)
				local query, opened = window.session_id, false
				window.session_id = function()
					if not opened then
						opened = true
						error("not ready")
					end
					return query()
				end
			end },
		{ name = "the session query raises",
			arrange = function(window) window.session_id = function() error("no session") end end },
	}
	for _, case in ipairs(unreadable) do
		helpers.it("keeps writing its own window when " .. case.name, function()
			running(function(state, task)
				case.arrange(package.loaded["updater.ui.download_window"])
				task:chunk("OLLAMA_INSTALLING\n", "")
				state.ui_session = state.ui_session + 1
				task:chunk("a line\n", "")
				helpers.assert_eq(values(state, "set_detail"), { "a line" })
			end)
		end)
	end

	helpers.it("keeps its window when a later session query answers nothing", function()
		running(function(state, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			package.loaded["updater.ui.download_window"].session_id = function() return nil end
			task:chunk("a line\n", "")
			helpers.assert_eq(values(state, "set_detail"), { "a line" })
		end)
	end)
end)
