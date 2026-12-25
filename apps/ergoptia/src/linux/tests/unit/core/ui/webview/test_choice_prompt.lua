--- tests/unit/core/ui/webview/test_choice_prompt.lua

--- ==============================================================================
--- MODULE: Choice Prompt Dialog
--- DESCRIPTION:
--- The list a closed set is picked from: its command line, its order and what
--- each way of closing it answers. The dialog host never starts.
--- ==============================================================================

local h = require("tests.helpers")
local Prompt = h.load_module("core.ui.ui.choice_prompt")
local Shell = require("core.process.adapters.shell_runner")
local Modal = require("core.ui.ui.modal")
local NativeDialog = require("core.ui.ui.native_dialog")
local Logger = require("core.logger.engine.shim")
local Errors = require("diagnostics.engine.adapter_errors")
local WindowTitles = require("core.ui.engine.window_titles")

local CHOICES = { { value = "a", label = "Alpha" }, { value = "b", label = "Beta" }, { value = "c", label = "It's" } }

--- Runs a case over a scripted dialog.
--- @param answer table What the checked shell returns: { ok, output, message, reason, status }.
--- @param body function Receives the world.
local function with_dialog(answer, body)
	local world = { commands = {}, errors = 0, in_modal = false }
	local held = { Shell.exec_checked, Modal.run, NativeDialog.command, Logger.error }
	Shell.exec_checked = function(command)
		h.assert_true(world.in_modal, "the keyboard is released for the dialog")
		world.commands[#world.commands + 1] = command
		return answer[1], answer[2], answer[3], answer[4], answer[5]
	end
	Modal.run = function(fn)
		world.in_modal = true
		local results = { fn() }
		world.in_modal = false
		return (table.unpack or unpack)(results, 1, 5)
	end
	NativeDialog.command = function() return "HOST" end
	Logger.error = function() world.errors = world.errors + 1 end
	local ok, failure = pcall(body, world)
	Shell.exec_checked, Modal.run, NativeDialog.command, Logger.error = held[1], held[2], held[3], held[4]
	if not ok then error(failure, 0) end
end

h.describe("choice prompt", function()
	h.it("lists the value in effect first, then the others in order", function()
		with_dialog({ true, "b\r\n" }, function(world)
			h.assert_eq(Prompt.pick("Title", "Which one?", CHOICES, "b"), "b")
			h.assert_eq(world.commands, { "HOST --list --no-markup --hide-header --title="
				.. Shell.quote(WindowTitles.compose("Title")) .. " --text=" .. Shell.quote("Which one?")
				.. " --column='' --column='' --hide-column=1 --print-column=1 -- "
				.. "'b' 'Beta' 'a' 'Alpha' 'c' " .. Shell.quote("It's") .. " 2>/dev/null" })
			h.assert_eq(world.errors, 0)
		end)
	end)

	h.it("keeps the given order without a current choice", function()
		with_dialog({ true, "c\n" }, function(world)
			h.assert_eq(Prompt.pick("T", "x", CHOICES, nil), "c")
			h.assert_contains(world.commands[1], "-- 'a' 'Alpha' 'b' 'Beta' 'c' ")
		end)
	end)

	h.it("answers nil for a dismissed dialog without reporting an error", function()
		with_dialog({ false, "", "closed", Errors.COMMAND_EXITED_NONZERO, 1 }, function(world)
			h.assert_nil(Prompt.pick("T", "x", CHOICES))
			h.assert_eq(world.errors, 0)
		end)
	end)

	h.it("reports a dialog that could not be asked", function()
		local failures = {
			{ false, "", "status two", Errors.COMMAND_EXITED_NONZERO, 2 },
			{ false, "", "not the child's exit", "other_reason", 1 },
			{ false, "a", "spawn refused" },
		}
		for _, failure in ipairs(failures) do
			with_dialog(failure, function(world)
				h.assert_nil(Prompt.pick("T", "x", CHOICES), failure[3])
				h.assert_eq(world.errors, 1, failure[3])
			end)
		end
	end)

	h.it("refuses an answer it never offered", function()
		for _, output in ipairs({ "z\n", "", "a b\n" }) do
			with_dialog({ true, output }, function(world)
				h.assert_nil(Prompt.pick("T", "x", CHOICES))
				h.assert_eq(world.errors, 1)
			end)
		end
	end)

	h.it("needs at least one choice", function()
		with_dialog({ true, "a" }, function(world)
			for _, choices in ipairs({ {}, "a" }) do
				local ok, failure = pcall(Prompt.pick, "T", "x", choices)
				h.assert_eq(ok, false)
				h.assert_contains(tostring(failure), "at least one choice")
			end
			h.assert_eq(world.commands, {})
			h.assert_eq(Prompt.pick("T", "x", { CHOICES[1] }), "a", "one choice is enough")
		end)
	end)
end)
