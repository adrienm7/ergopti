--- _shared/tests/lua/metrics/vault_commands_contract.lua

--- ==============================================================================
--- MODULE: Metrics Vault Commands Contract
--- DESCRIPTION:
--- Plays the vault rows of the metrics menu over a real keyring and scripted
--- dialogs, on both Lua drivers. The recovery code must reach one dialog and
--- nothing else: no log line, and the clipboard only from its button.
--- ==============================================================================

local M = {}

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
--- @param env table { aes = { encrypt, decrypt }, random = function }
function M.register(helpers, env)
	local Commands = require("metrics.engine.view.vault_commands")
	local Keyring = require("metrics.engine.privacy.vault_keyring")
	local digest = require("core.crypto.engine.sha256").digest

	--- One computer over a possibly shared folder.
	local function desk(folder, answers)
		local self = { shown = {}, log = {}, clipboard = nil, codes = {}, opened = 0, sealed = true, runs = {}, own = {} }
		answers = answers or {}
		self.answers = answers
		self.keyring = Keyring.new({
			digest = digest, random = env.random, aes_encrypt = env.aes.encrypt, aes_decrypt = env.aes.decrypt,
			store_get = function() return self.own.key end,
			store_put = function(_, raw) self.own.key = raw return true end,
			read_file = function() return folder.file end, write_file = function(text) folder.file = text return true end,
			read_copy = function() return self.own.copy end, write_copy = function(text) self.own.copy = text return true end,
			warn = function(message) self.log[#self.log + 1] = message end,
		})
		self.keyring.load()
		local function show(_, body) self.shown[#self.shown + 1] = body end
		self.commands = Commands.new({
			text = function(key) return key .. (key == "dialog.metrics.vault_code" and " {1}" or "") end,
			keyring = function() return self.keyring end,
			provision = function(on_done) on_done(answers.provision ~= false, "no-store") end,
			opened = function() self.opened = self.opened + 1 end,
			is_sealed = function() return self.sealed end,
			confirm = function(_, body, on_answer) show(nil, body) on_answer(answers.confirm == true) end,
			show_code = function(_, body, _, on_copy)
				self.codes[#self.codes + 1] = body:match("(%S+)$")
				if answers.copy then on_copy() end
			end,
			copy = function(text) self.clipboard = text end,
			ask = function(_, body, on_answer) show(nil, body) on_answer(answers.code) end,
			inform = show, refuse = show,
			choose_save = function(_, name, on_answer) self.name = name on_answer(answers.path) end,
			choose_open = function(_, on_answer) on_answer(answers.path) end,
			choose_folder = function(_, on_answer) on_answer(answers.path) end,
			jobs = {
				export = function(path, on_done) self.runs[#self.runs + 1] = "export " .. path on_done(answers.count, answers.reason) end,
				open = function(path) self.runs[#self.runs + 1] = "open " .. path return answers.file, answers.reason end,
				import = function(file, on_done) self.runs[#self.runs + 1] = "import " .. file on_done(answers.result, answers.reason) end,
			},
			backup = {
				set_folder = function(path) self.runs[#self.runs + 1] = "folder " .. path return true end,
				now = function(on_done) on_done(answers.copy_result) end,
			},
			today = function() return "2026-12-22" end,
			changed = function() end,
			log = function(message) self.log[#self.log + 1] = message end,
		})
		return self
	end

	local function last(list) return list[#list] end

	local function it(name, body)
		helpers.it("(vault-commands) " .. name, function()
			local iterations = Keyring.RECOVERY_ITERATIONS
			Keyring.RECOVERY_ITERATIONS = 4
			local ok, failure = pcall(body)
			Keyring.RECOVERY_ITERATIONS = iterations
			if not ok then error(failure, 0) end
		end)
	end

	helpers.describe("metrics vault commands (vault-commands)", function()
		it("creates the vault once asked, and shows its code in one dialog only", function()
			local folder = {}
			local first = desk(folder, { confirm = false })
			first.commands.show_code()
			helpers.assert_eq(first.keyring.state(), "absent", "a refused question creates nothing")
			first.answers.confirm = true
			first.commands.show_code()
			helpers.assert_eq(first.keyring.state(), "unlocked")
			helpers.assert_eq(first.opened, 1, "the stored rows are sealed")
			helpers.assert_eq(#first.codes, 1)
			helpers.assert_nil(first.clipboard, "nothing reaches the clipboard unasked")
			for _, line in ipairs(first.log) do
				helpers.assert_nil(line:find(first.codes[1], 1, true), "the code is never logged")
			end
			local second = desk(folder, { code = first.codes[1] })
			second.commands.import()
			helpers.assert_eq(second.keyring.state(), "unlocked", "the code opens the synced folder")
			helpers.assert_eq(last(second.shown), "dialog.metrics.vault_opened")
		end)

		it("copies the code when its button is pressed, and a new code retires the first", function()
			local folder = {}
			local first = desk(folder, { confirm = true, copy = true })
			first.commands.show_code()
			helpers.assert_eq(first.clipboard, first.codes[1])
			first.commands.show_code()
			helpers.assert_eq(#first.codes, 2)
			helpers.assert_true(first.codes[1] ~= first.codes[2])
			local second = desk(folder, { code = first.codes[1] })
			second.commands.import()
			helpers.assert_eq(second.keyring.state(), "locked")
			helpers.assert_eq(last(second.shown), "dialog.metrics.vault_code_wrong")
		end)

		it("explains a mistyped code and a folder another computer sealed", function()
			local folder = {}
			desk(folder, { confirm = true }).commands.show_code()
			local second = desk(folder, { code = "ABCD" })
			second.commands.import()
			helpers.assert_eq(last(second.shown), "dialog.metrics.vault_code_typo")
			for _, name in ipairs({ "show_code", "transfer", "backup" }) do
				second.commands[name]()
				helpers.assert_eq(last(second.shown), "dialog.metrics.vault_needs_code", name)
			end
			second.answers.code = nil
			local count = #second.shown
			second.commands.import()
			helpers.assert_eq(#second.shown, count + 1, "a cancelled question says nothing more")
		end)

		it("creates nothing when this device cannot keep its key", function()
			local machine = desk({}, { confirm = true, provision = false })
			machine.commands.show_code()
			helpers.assert_eq(machine.keyring.state(), "absent")
			helpers.assert_eq(last(machine.shown), "dialog.metrics.vault_unavailable")
			helpers.assert_true(last(machine.log):find("no-store", 1, true) ~= nil)
		end)

		it("transfers only once every row is sealed", function()
			local machine = desk({}, { confirm = true, path = "/tmp/file", count = 2 })
			machine.commands.transfer()
			helpers.assert_eq(#machine.runs, 0, "the vault comes first")
			helpers.assert_eq(#machine.codes, 1)
			machine.sealed = false
			machine.commands.transfer()
			helpers.assert_eq(last(machine.shown), "dialog.metrics.vault_sealing")
			machine.sealed = true
			machine.commands.transfer()
			helpers.assert_eq(machine.runs, { "export /tmp/file" })
			helpers.assert_eq(machine.name, "statistics-2026-12-22.metrics-transfer")
			machine.answers.count, machine.answers.reason = nil, "nothing-to-transfer"
			machine.commands.transfer()
			helpers.assert_eq(last(machine.shown), "dialog.metrics.transfer_empty")
		end)

		it("imports a file and reports a refused one", function()
			local machine = desk({}, { path = "/tmp/file", code = "x", file = "opened", result = { added = 1, kept = 0 } })
			machine.commands.import()
			helpers.assert_eq(machine.runs, { "open /tmp/file", "import opened" })
			helpers.assert_eq(last(machine.shown), "dialog.metrics.import_done")
			helpers.assert_eq(machine.opened, 1)
			machine.answers.file, machine.answers.reason = nil, "damaged"
			machine.commands.import()
			helpers.assert_eq(last(machine.shown), "dialog.metrics.import_damaged")
		end)

		it("copies to the chosen folder and names a refusal", function()
			local machine = desk({}, { confirm = true, path = "/cloud", copy_result = { ok = true, folder = "/cloud" } })
			machine.commands.show_code()
			machine.commands.backup()
			helpers.assert_eq(machine.runs, { "folder /cloud" })
			helpers.assert_eq(last(machine.shown), "dialog.metrics.backup_done")
			machine.answers.copy_result = { ok = false, reason = "copy-failed:ledger-not-sealed" }
			machine.commands.backup()
			helpers.assert_eq(last(machine.shown), "dialog.metrics.vault_sealing")
			machine.answers.path = nil
			local count = #machine.shown
			machine.commands.backup()
			helpers.assert_eq(#machine.shown, count, "a cancelled choice says nothing")
		end)
	end)
end

return M
