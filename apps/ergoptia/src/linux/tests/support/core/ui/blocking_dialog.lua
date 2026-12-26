--- tests/support/core/ui/blocking_dialog.lua

--- ==============================================================================
--- MODULE: Blocking Dialog Double
--- DESCRIPTION:
--- Runs a case of a prompt that waits for its dialog, with the checked shell, the
--- keyboard hand-over and the log in the case's hands. No dialog starts.
--- ==============================================================================

local h = require("tests.helpers")
local Shell = require("core.process.adapters.shell_runner")
local Modal = require("core.ui.ui.modal")
local NativeDialog = require("core.ui.ui.native_dialog")
local Logger = require("core.logger.engine.shim")

--- Runs a case over a scripted dialog.
--- @param answer table What the checked shell returns: { ok, output, message, reason, status }.
--- @param body function Receives { commands, errors, source of the last error, releases }.
return function(answer, body)
	local world = { commands = {}, errors = 0, in_modal = false, releases = 0 }
	local held = { Shell.exec_checked, Modal.run, NativeDialog.command, Logger.error }
	Shell.exec_checked = function(command)
		h.assert_true(world.in_modal, "the keyboard is released for the dialog")
		world.commands[#world.commands + 1] = command
		return answer[1], answer[2], answer[3], answer[4], answer[5]
	end
	Modal.run = function(fn)
		world.in_modal, world.releases = true, world.releases + 1
		local results = { fn() }
		world.in_modal = false
		return (table.unpack or unpack)(results, 1, 5)
	end
	NativeDialog.command = function() return "HOST" end
	Logger.error = function(source) world.errors, world.source = world.errors + 1, source end
	local ok, failure = pcall(body, world)
	Shell.exec_checked, Modal.run, NativeDialog.command, Logger.error = held[1], held[2], held[3], held[4]
	if not ok then error(failure, 0) end
end
