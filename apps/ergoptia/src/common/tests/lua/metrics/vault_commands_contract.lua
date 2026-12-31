--- common/tests/lua/metrics/vault_commands_contract.lua

--- ==============================================================================
--- MODULE: Metrics Vault Commands Contract
--- DESCRIPTION:
--- Plays the vault rows of the metrics menu over a real keyring and scripted
--- dialogs, on both Lua drivers. The recovery code must reach one dialog and
--- nothing else: no log line, and the clipboard only from its button.
--- ==============================================================================

local M = {}

local Quick = require("tests.lua.metrics.vault_quick")

-- Set by register().
local helpers, env, Commands, Keeper, Keyring, digest

--- One computer over a possibly shared folder.
local function desk(folder, answers)
	local self = { shown = {}, log = {}, clipboard = nil, codes = {}, opened = 0, own = {}, reminders = 0, now = 0, offers = 0 }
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
	self.keeper = Keeper.new({
		keyring = function() return self.keyring end, wanted = function() return true end,
		provision = function(on_done) on_done(answers.provision ~= false, "no-store") end,
		reload = function(on_done) on_done(self.keyring.load()) end,
		opened = function() self.opened = self.opened + 1 end, remind = function() self.reminders = self.reminders + 1 end,
		read_mark = function() return self.own.mark end, write_mark = function(id) self.own.mark = id return true end,
		now_ms = function() return self.now end, retry_ms = 1000,
		log = function(message) self.log[#self.log + 1] = message end,
	})
	self.commands = Commands.new({
		text = function(key) return key .. (key == "dialog.metrics.vault_code" and " {1}" or "") end,
		keyring = function() return self.keyring end,
		provision = function(on_done) on_done(answers.provision ~= false, "no-store") end,
		opened = function() self.opened = self.opened + 1 end,
		is_sealing = function() return self.former == true end,
		confirm = function(_, body, on_answer) show(nil, body) on_answer(answers.confirm == true) end,
		show_code = function(_, body, _, on_copy, on_closed)
			self.codes[#self.codes + 1] = body:match("(%S+)$")
			if answers.copy then on_copy() end
			on_closed()
		end,
		copy = function(text) self.clipboard = text end,
		ask = function(_, body, on_answer) show(nil, body) on_answer(answers.code) end,
		inform = show, refuse = show,
		keeper = self.keeper,
		offer_copy = function() self.offers = self.offers + 1 end,
		changed = function() end,
		log = function(message) self.log[#self.log + 1] = message end,
	})
	return self
end

local function last(list) return list[#list] end

local function it(name, body)
	helpers.it("(vault-commands) " .. name, function() Quick.run(body) end)
end

--- Recovery codes.
local function code_cases()
	it("shows a code in one dialog only, and remembers that it was noted", function()
		local folder = {}
		local first = desk(folder, { confirm = false })
		first.commands.show_code()
		helpers.assert_eq(first.keyring.state(), "unlocked")
		helpers.assert_eq(first.opened, 1, "the stored rows are sealed")
		helpers.assert_eq(#first.codes, 1)
		helpers.assert_eq(first.commands.notice(), "code", "it was not noted")
		helpers.assert_nil(first.clipboard, "nothing reaches the clipboard unasked")
		first.answers.confirm = true
		first.commands.answer_notice()
		helpers.assert_eq(#first.codes, 2, "nobody held the first code: no question before the second")
		helpers.assert_nil(first.commands.notice(), "it is noted")
		helpers.assert_eq(first.offers, 1, "the copy it opens is offered now, not before")
		for _, line in ipairs(first.log) do
			for _, code in ipairs(first.codes) do
				helpers.assert_nil(line:find(code, 1, true), "the code is never logged")
			end
		end
		first.answers.confirm = false
		first.commands.show_code()
		helpers.assert_eq(#first.codes, 2, "a refused question replaces nothing")
		local second = desk(folder, { code = first.codes[2] })
		helpers.assert_eq(second.commands.notice(), "recovery")
		second.commands.answer_notice()
		helpers.assert_eq(second.keyring.state(), "unlocked", "the code opens the synced folder")
		helpers.assert_eq(last(second.shown), "dialog.metrics.vault_opened")
		helpers.assert_nil(second.commands.notice(), "whoever typed the code has it")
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
		second.commands.answer_notice()
		helpers.assert_eq(second.keyring.state(), "locked")
		helpers.assert_eq(last(second.shown), "dialog.metrics.vault_code_wrong")
	end)

	it("explains a mistyped code and a folder another computer sealed", function()
		local folder = {}
		desk(folder, { confirm = true }).commands.show_code()
		local second = desk(folder, { code = "ABCD" })
		second.commands.answer_notice()
		helpers.assert_eq(last(second.shown), "dialog.metrics.vault_code_typo")
		local function ready() error("nobody holds a code here") end
		for name, arguments in pairs({ show_code = {}, with_code = { ready } }) do
			second.commands[name](arguments[1])
			helpers.assert_eq(last(second.shown), "dialog.metrics.vault_needs_code", name)
		end
		second.answers.code = nil
		local count = #second.shown
		second.commands.answer_notice()
		helpers.assert_eq(#second.shown, count + 1, "a cancelled question says nothing more")
	end)

	it("creates nothing when this device cannot keep its key", function()
		local machine = desk({}, { confirm = true, provision = false })
		machine.commands.show_code()
		helpers.assert_eq(machine.keyring.state(), "absent")
		helpers.assert_eq(last(machine.shown), "dialog.metrics.vault_clear")
		helpers.assert_eq(machine.commands.notice(), "clear")
		machine.former = true
		helpers.assert_eq(machine.commands.notice(), "former", "sealed under the former key meanwhile")
		machine.former = false
		helpers.assert_true(last(machine.log):find("no-store", 1, true) ~= nil)
	end)
end

--- The vault nobody has to ask for.
local function keeper_cases()
	it("(vault-always) the keeper creates a vault without a dialog and reminds of its code once for each vault", function()
		local folder = {}
		local first = desk(folder)
		first.keeper.tick()
		helpers.assert_eq(first.keyring.state(), "unlocked")
		helpers.assert_eq({ first.opened, first.reminders, #first.codes, #first.shown }, { 1, 1, 0, 0 })
		first.keeper.tick()
		helpers.assert_eq(first.reminders, 1)
		helpers.assert_true(first.own.mark ~= nil, "it is remembered at the next start")
		helpers.assert_eq(first.commands.notice(), "code", "told is not noted")
		helpers.assert_true(first.keeper.note())
		helpers.assert_nil(first.commands.notice())
	end)

	it("(vault-always) the keeper asks again for a key store that was not there, a minute apart, and logs it once", function()
		local machine = desk({}, { provision = false })
		machine.keeper.tick()
		machine.keeper.tick()
		helpers.assert_eq(machine.keyring.state(), "absent")
		helpers.assert_eq(#machine.log, 1)
		machine.answers.provision = true
		machine.keeper.tick()
		helpers.assert_eq(machine.keyring.state(), "absent", "not before the interval")
		machine.now = 1000
		machine.keeper.tick()
		helpers.assert_eq(machine.keyring.state(), "unlocked")
	end)

	it("(vault-always) the keeper waits for the code of a folder another computer sealed", function()
		local folder = {}
		desk(folder).keeper.tick()
		local file, second = folder.file, desk(folder)
		second.keeper.tick()
		helpers.assert_eq(second.keyring.state(), "locked")
		helpers.assert_eq(folder.file, file, "the other computer's vault is never replaced")
		helpers.assert_eq(second.reminders, 0)
	end)
end

--- What only a recovery code opens.
local function ready_cases()
	it("shows a code before what needs one, and goes on once it was read", function()
		local first = desk({}, { confirm = true })
		local ready = 0
		first.commands.with_code(function() ready = ready + 1 end)
		helpers.assert_eq({ #first.codes, ready, first.offers }, { 1, 1, 0 })
		first.commands.with_code(function() ready = ready + 1 end)
		helpers.assert_eq({ #first.codes, ready }, { 1, 2 }, "a noted code is not replaced")
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { aes = { encrypt, decrypt }, random = function }
function M.register(test_helpers, test_env)
	helpers = test_helpers
	env = test_env
	Commands = require("metrics.engine.view.vault_commands")
	Keeper = require("metrics.engine.privacy.vault_keeper")
	Keyring = require("metrics.engine.privacy.vault_keyring")
	digest = require("core.crypto.engine.sha256").digest
	helpers.describe("metrics vault commands (vault-commands)", function()
		code_cases()
		keeper_cases()
		ready_cases()
	end)
end

return M
