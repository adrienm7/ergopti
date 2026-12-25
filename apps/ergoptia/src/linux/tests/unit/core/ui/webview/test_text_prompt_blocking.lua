--- tests/unit/core/ui/webview/test_text_prompt_blocking.lua

--- ==============================================================================
--- MODULE: Blocking Text Prompt
--- DESCRIPTION:
--- The one prompt that waits for its dialog: each value is quoted into the
--- host's command, the keyboard is released meanwhile, and only a failure that
--- is no cancellation is reported. It goes with text_prompt.ask itself.
--- ==============================================================================

local h = require("tests.helpers")
local Prompt = h.load_module("core.ui.ui.text_prompt")
local Shell = require("core.process.adapters.shell_runner")
local Modal = require("core.ui.ui.modal")
local NativeDialog = require("core.ui.ui.native_dialog")
local Logger = require("core.logger.engine.shim")
local Errors = require("diagnostics.engine.adapter_errors")
local WindowTitles = require("core.ui.engine.window_titles")

--- Runs a case with the shell, the keyboard hand-over and the log recorded.
--- @param answer table What the checked command answers.
--- @param body function Receives { commands, releases, errors }.
local function with_dialog(answer, body)
	local world = { commands = {}, releases = 0, errors = 0 }
	local held = { Shell.exec_checked, Modal.run, NativeDialog.command, Logger.error }
	Shell.exec_checked = function(command)
		world.commands[#world.commands + 1] = command
		return answer[1], answer[2], answer[3], answer[4], answer[5]
	end
	Modal.run = function(fn) world.releases = world.releases + 1; return fn() end
	NativeDialog.command = function() return "HOST" end
	Logger.error = function() world.errors = world.errors + 1 end
	local ok, failure = pcall(body, world)
	Shell.exec_checked, Modal.run, NativeDialog.command, Logger.error = held[1], held[2], held[3], held[4]
	if not ok then error(failure, 0) end
end

local function title(text) return Shell.quote(WindowTitles.compose(text)) end

h.describe("blocking text prompt", function()
	h.it("quotes every value into the host's command", function()
		with_dialog({ true, "typed\n" }, function(world)
			h.assert_eq(Prompt.ask("It's", "Key?", "a b", true, { "x y", "z" }), "typed")
			h.assert_eq(Prompt.ask("T", nil, nil, false, nil), "typed")
			h.assert_eq(Prompt.ask("T", "p", nil, nil, "not a list"), "typed")
			h.assert_eq(world.commands, {
				"HOST --entry --title=" .. title("It's") .. " --text='Key?' --entry-text='a b' --hide-text -- 'x y' 'z' 2>/dev/null",
				"HOST --entry --title=" .. title("T") .. " --text='' --entry-text='' -- 2>/dev/null",
				"HOST --entry --title=" .. title("T") .. " --text='p' --entry-text='' -- 2>/dev/null",
			})
		end)
	end)

	h.it("returns one value and reports only a failure that is no cancellation", function()
		with_dialog({ true, "a\r\n" }, function(world)
			h.assert_eq({ n = select("#", Prompt.ask("T", "p")) }, { n = 1 }, "no substitution count")
			h.assert_eq(Prompt.ask("T", "p"), "a")
			h.assert_eq(world.releases, 2, "the keyboard is released for each blocking dialog")
		end)
		local cases = {
			{ { false, "", "cancel", Errors.COMMAND_EXITED_NONZERO, 1 }, 0 },
			{ { false, "", "two", Errors.COMMAND_EXITED_NONZERO, 2 }, 1 },
			{ { false, "", "other", "other_reason", 1 }, 1 },
		}
		for _, case in ipairs(cases) do
			with_dialog(case[1], function(world)
				h.assert_nil(Prompt.ask("T", "p"))
				h.assert_eq(world.errors, case[2], case[1][3])
			end)
		end
	end)
end)
