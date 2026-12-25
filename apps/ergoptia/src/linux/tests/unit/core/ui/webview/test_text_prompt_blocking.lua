--- tests/unit/core/ui/webview/test_text_prompt_blocking.lua

--- ==============================================================================
--- MODULE: Blocking Text Prompt
--- DESCRIPTION:
--- The one prompt that waits for its dialog: each value is quoted into the
--- host's command, the keyboard is released meanwhile, and only a failure that
--- is no cancellation is reported. It goes with text_prompt.ask itself.
--- ==============================================================================

local h = require("tests.helpers")
local with_dialog = require("tests.support.core.ui.blocking_dialog")
local Prompt = h.load_module("core.ui.ui.text_prompt")
local Shell = require("core.process.adapters.shell_runner")
local Errors = require("diagnostics.engine.adapter_errors")
local WindowTitles = require("core.ui.engine.window_titles")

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
