--- tests/unit/metrics/engine/privacy/transfer/test_dialogs.lua

--- ==============================================================================
--- MODULE: Vault And Backup Dialogs Tests (Linux)
--- DESCRIPTION:
--- Answers for the windows the vault and backup commands show: their words, their buttons,
--- what each answer does, where a file chooser opens and what reaches the
--- clipboard.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.transfer_world")

local function dialogs_of(body)
	World.with(function(Host, world, lines)
		local changes = 0
		local ports = Host.build(function() changes = changes + 1 end)
		body(ports.dialogs, world, lines, Host, function() return changes end)
	end)
end

helpers.describe("vault and backup host: the vault windows", function()
	helpers.it("asks and tells in the user's language with the right buttons", function()
		dialogs_of(function(dialogs, world)
			local answer = function() end
			helpers.assert_eq(dialogs.text("a.key"), "tr:a.key")
			dialogs.confirm("T", "B", answer)
			helpers.assert_eq(world.shown.confirm, { "T", "B", "tr:common.ok", "tr:common.cancel", answer })
			dialogs.ask("T", "Q", answer)
			helpers.assert_eq(world.shown.ask[1], "T")
			helpers.assert_eq(world.shown.ask[2], "Q")
			helpers.assert_eq(world.shown.ask[3], "")
			helpers.assert_eq(world.shown.ask[4], false)
			helpers.assert_eq(world.shown.ask[6], answer)
			dialogs.ask_secret("T", "Q", answer)
			helpers.assert_eq({ world.shown.ask[4], world.shown.ask[6] }, { true, answer }, "what is typed is hidden")
			dialogs.choose("T", "B", "Yes", "No", answer)
			helpers.assert_eq(world.shown.confirm, { "T", "B", "Yes", "No", answer })
			dialogs.choose_among("T", "B", { "One", "Two" }, "No", answer)
			helpers.assert_eq(world.shown.choose_among, { "T", "B", { "One", "Two" }, "No", answer })
			dialogs.busy("T", "B")
			helpers.assert_eq(world.shown.notify, { "B", { title = "T", level = "info" } }, "nobody has to close it")
			dialogs.inform("T", "B")
			helpers.assert_eq(world.shown.message, { "info", "T", "B" })
			dialogs.refuse("T", "B")
			helpers.assert_eq(world.shown.message, { "warning", "T", "B" })
			dialogs.warn("T2", "B2")
			helpers.assert_eq(world.shown.message, { "warning", "T2", "B2" })
			dialogs.remind()
			helpers.assert_eq(world.shown.notify, { "tr:dialog.metrics.vault_reminder",
				{ title = "tr:dialog.metrics.vault_title", level = "warning" } })
		end)
	end)

	helpers.it("shows the recovery code with a copy button and reports the close either way", function()
		dialogs_of(function(dialogs, world)
			local copied, closed = 0, 0
			dialogs.show_code("T", "B", "Copy", function() copied = copied + 1 end, function() closed = closed + 1 end)
			local shown = world.shown.confirm_secret
			helpers.assert_eq({ shown[1], shown[2], shown[3], shown[4] }, { "T", "B", "Copy", "tr:common.close" })
			shown[5](false)
			helpers.assert_eq({ copied, closed }, { 0, 1 })
			shown[5](true)
			helpers.assert_eq({ copied, closed }, { 1, 2 })
		end)
	end)

	helpers.it("starts the daemon again once the message of a restore is closed", function()
		dialogs_of(function(dialogs, world, _, Host)
			local refusals, reasons, answer = 0, {}, true
			local function refused() refusals = refusals + 1 end
			dialogs.restart("T", "B", refused)
			helpers.assert_eq({ world.shown.message[1], world.shown.message[2], world.shown.message[3] }, { "info", "T", "B" })
			world.shown.message[4]()
			helpers.assert_eq(refusals, 1, "nothing can start it again")
			Host.set_restart(function(reason) reasons[#reasons + 1] = reason return answer end)
			dialogs.restart("T", "B", refused)
			helpers.assert_eq(reasons, {}, "a restart could take the message away")
			world.shown.message[4]()
			helpers.assert_eq({ reasons, refusals }, { { "config_restore" }, 1 })
			answer = false
			world.shown.message[4]()
			helpers.assert_eq(refusals, 2)
		end)
	end)
end)

helpers.describe("vault and backup host: what the windows reach", function()
	helpers.it("opens each file chooser in the home folder", function()
		dialogs_of(function(dialogs, world)
			local answer = function() end
			dialogs.choose_save("T", "stats.ext", answer)
			helpers.assert_eq(world.shown.choose_path, { "T", { save = true, start = "/home/me/stats.ext" }, answer })
			dialogs.choose_open("T", answer)
			helpers.assert_eq(world.shown.choose_path, { "T", { filter = "*.ext", start = "/home/me/" }, answer })
			dialogs.choose_folder("T", answer)
			helpers.assert_eq(world.shown.choose_path, { "T", { folder = true, start = "/home/me/" }, answer })
		end)
	end)

	helpers.it("puts the code on the clipboard as a passing secret, and says when it cannot", function()
		dialogs_of(function(dialogs, world, lines)
			dialogs.copy("CODE-1")
			helpers.assert_eq(World.last(world, "copy"), { "CODE-1" })
			helpers.assert_eq(Isolated.count(lines, "error"), 0)
			world.answers.copy = false
			dialogs.copy("CODE-1")
			helpers.assert_eq(Isolated.count(lines, "error", "could not be put on the clipboard"), 1)
			helpers.assert_eq(Isolated.count(lines, "error", "CODE-1"), 0, "the code never reaches the log")
		end)
	end)

	helpers.it("provisions the device key, tells the engine and redraws the menu", function()
		dialogs_of(function(dialogs, world, _, Host, changes)
			local done = function() end
			dialogs.provision(done, true)
			helpers.assert_eq(World.last(world, "provision"), { done, true })
			local opened = 0
			Host.attach({ vault_opened = function() opened = opened + 1 end })
			dialogs.opened()
			helpers.assert_eq(opened, 1)
			dialogs.changed()
			helpers.assert_eq(changes(), 1)
		end)
	end)
end)
