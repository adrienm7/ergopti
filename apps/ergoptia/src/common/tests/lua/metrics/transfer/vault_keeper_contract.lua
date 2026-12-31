--- common/tests/lua/metrics/transfer/vault_keeper_contract.lua

--- ==============================================================================
--- MODULE: Vault Keeper Contract
--- DESCRIPTION:
--- The keeper asks for a vault without a question: when it asks and when it
--- waits, which question may open a prompt, what one attempt at a time means,
--- what it says once, and whether the recovery code counts as noted.
--- ==============================================================================

local M = {}

local Keeper = require("metrics.engine.privacy.vault_keeper")
local Keyring = require("metrics.engine.privacy.vault_keyring")

local KEY_ID = "0123456789abcdef"

--- A keeper over scripted ports and a keyring in the state a case sets.
local function world()
	local w = { state = "absent", wanted = true, now = 1000, mark = nil, reads = 0, writes = {}, logs = {},
		provisions = {}, reloads = {}, opened = 0, reminded = 0, created = 0 }
	w.keyring = {
		state = function() return w.state, w.reason end,
		active = function() if w.state == "unlocked" then return "key", w.id or KEY_ID, "mac" end end,
		create = function()
			if w.create_refused then return nil, w.create_refused end
			w.created, w.state = w.created + 1, "unlocked"
			return "CODE"
		end,
	}
	w.ports = {
		keyring = function() return w.keyring end,
		wanted = function() return w.wanted end,
		provision = function(on_done, asked) w.provisions[#w.provisions + 1] = { done = on_done, asked = asked } end,
		reload = function(on_done, asked) w.reloads[#w.reloads + 1] = { done = on_done, asked = asked } end,
		opened = function() w.opened = w.opened + 1 end,
		remind = function() w.reminded = w.reminded + 1 end,
		read_mark = function() w.reads = w.reads + 1 return w.mark end,
		write_mark = function(text) w.writes[#w.writes + 1] = text w.mark = text return not w.mark_refused end,
		now_ms = function() return w.now end,
		retry_ms = 60000,
		log = function(message) w.logs[#w.logs + 1] = message end,
	}
	w.keeper = Keeper.new(w.ports)
	return w
end

local function line(reason)
	return "The metrics vault is not open; it seals the statistics once it is (" .. reason .. ")."
end

--- Construction and the noted code.
local function mark_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keeper: the noted code", function()
		helpers.it("needs every port and its interval", function()
			for _, name in ipairs({ "keyring", "wanted", "provision", "reload", "opened", "remind", "read_mark",
				"write_mark", "now_ms", "log", "retry_ms" }) do
				local ports = world().ports
				ports[name] = nil
				local ok, failure = pcall(Keeper.new, ports)
				helpers.assert_eq(ok, false, name)
				helpers.assert_contains(tostring(failure), name == "retry_ms" and "the vault keeper needs its retry interval"
					or "the vault keeper needs the port " .. name)
			end
		end)

		helpers.it("counts a code as noted only for the open folder key, read once", function()
			local w = world()
			w.mark = KEY_ID
			helpers.assert_eq(w.keeper.is_noted(), false, "no vault is open")
			helpers.assert_eq(w.reads, 0)
			w.state = "unlocked"
			helpers.assert_eq({ w.keeper.is_noted(), w.keeper.is_noted(), w.reads }, { true, true, 1 })
			w.id = "fedcba9876543210"
			helpers.assert_eq(w.keeper.is_noted(), false, "another folder key")
			local unmarked = world()
			unmarked.state = "unlocked"
			helpers.assert_eq({ unmarked.keeper.is_noted(), unmarked.keeper.is_noted(), unmarked.reads }, { false, false, 1 })
			unmarked.keyring = nil
			helpers.assert_eq(unmarked.keeper.is_noted(), false)
		end)

		helpers.it("records the note only with an open vault and an acknowledged write", function()
			local w = world()
			helpers.assert_eq({ w.keeper.note(), #w.writes }, { false, 0 })
			w.state, w.mark_refused = "unlocked", true
			helpers.assert_eq(w.keeper.note(), false)
			w.mark_refused = false
			helpers.assert_eq({ w.keeper.note(), w.keeper.is_noted(), w.writes[2], w.reads }, { true, true, KEY_ID, 0 })
		end)
	end)
end

--- Creating a vault.
local function create_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keeper: creating a vault", function()
		helpers.it("makes one attempt at a time, and says which refusal", function()
			local w, answers = world(), {}
			local function answer(ok, reason) answers[#answers + 1] = { ok, reason } return "told" end
			w.keeper.create(answer)
			helpers.assert_eq(w.keeper.create(answer, true), "told")
			helpers.assert_eq(answers, { { false, "busy" } })
			helpers.assert_eq({ #w.provisions, w.provisions[1].asked }, { 1, false })
			w.provisions[1].done(true)
			helpers.assert_eq({ answers[2][1], w.created, w.opened, w.reminded }, { true, 1, 1, 1 })
			w.keeper.create(nil, true)
			helpers.assert_eq({ #w.provisions, w.provisions[2].asked }, { 2, true }, "free again")
		end)

		helpers.it("passes a refusal of the store or of the vault on", function()
			local w, answer = world(), nil
			w.keeper.create(function(ok, reason) answer = { ok, reason } end)
			w.provisions[1].done(false, "no store")
			helpers.assert_eq({ answer, w.logs, w.created }, { { false, "no store" }, { line("no store") }, 0 })
			w.create_refused = "write-failed"
			w.keeper.create(function(ok, reason) answer = { ok, reason } end)
			w.provisions[2].done(true)
			helpers.assert_eq({ answer, w.logs[2], w.opened, w.reminded },
				{ { false, "write-failed" }, line("write-failed"), 0, 0 })
		end)

		helpers.it("says each reason once, until the vault opens", function()
			local w = world()
			local function refuse(reason)
				w.keeper.create()
				w.provisions[#w.provisions].done(false, reason)
			end
			refuse(nil)
			refuse(nil)
			helpers.assert_eq(w.logs, { line("nil") })
			refuse(7)
			refuse("7")
			helpers.assert_eq(#w.logs, 2, "the same words are the same reason")
			w.keeper.create()
			w.provisions[#w.provisions].done(true)
			refuse(7)
			helpers.assert_eq(#w.logs, 3, "said again after it opened")
		end)

		helpers.it("does not remind again on the tick after the creation", function()
			local w = world()
			w.keeper.create()
			w.provisions[1].done(true)
			w.keeper.tick()
			helpers.assert_eq({ w.reminded, w.writes }, { 1, { "told:" .. KEY_ID } })
		end)
	end)
end

--- The periodic tick.
local function tick_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keeper: the tick", function()
		helpers.it("creates an absent vault once per interval, without a prompt", function()
			local w = world()
			w.keeper.tick()
			w.keeper.tick()
			helpers.assert_eq({ #w.provisions, w.provisions[1].asked }, { 1, false })
			w.provisions[1].done(false, "no store")
			w.now = w.now + 59999
			w.keeper.tick()
			helpers.assert_eq(#w.provisions, 1)
			w.now = w.now + 1
			w.keeper.tick()
			helpers.assert_eq({ #w.provisions, #w.reloads }, { 2, 0 })
		end)

		helpers.it("asks nothing without statistics, a keyring, or while an answer is pending", function()
			for _, change in ipairs({ function(w) w.wanted = false end, function(w) w.keyring = nil end,
				function(w) w.reason = Keyring.PENDING end }) do
				local w = world()
				change(w)
				w.keeper.tick()
				helpers.assert_eq({ #w.provisions, #w.reloads, w.logs }, { 0, 0, {} })
			end
			local pending = world()
			pending.state, pending.reason = "locked", Keyring.PENDING
			pending.keeper.tick()
			helpers.assert_eq(#pending.reloads, 0)
		end)

		helpers.it("opens a locked vault again, one question at a time", function()
			local w = world()
			w.state, w.reason = "locked", "store locked"
			w.keeper.tick()
			helpers.assert_eq({ #w.reloads, w.reloads[1].asked, #w.provisions }, { 1, false, 0 })
			w.now = w.now + 120000
			w.keeper.tick()
			w.keeper.retry()
			helpers.assert_eq(#w.reloads, 1, "the first has not answered")
			w.reloads[1].done("locked", "still locked")
			helpers.assert_eq({ w.logs, w.opened }, { { line("still locked") }, 0 })
			w.keeper.tick()
			w.reloads[2].done("unlocked")
			helpers.assert_eq(w.opened, 1)
			w.keeper.retry()
			helpers.assert_eq(#w.reloads, 3, "free again")
			w.reloads[3].done("locked", "still locked")
			helpers.assert_eq(#w.logs, 2, "said again after it opened")
		end)

		helpers.it("waits for the recovery code of a vault another computer sealed", function()
			local w = world()
			w.state, w.reason = "locked", Keyring.NEEDS_RECOVERY
			w.keeper.tick()
			w.keeper.tick()
			helpers.assert_eq({ #w.reloads, #w.provisions, w.logs }, { 0, 0, { line(Keyring.NEEDS_RECOVERY) } })
		end)
	end)
end

--- The one reminder of a code.
local function remind_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keeper: the reminder", function()
		helpers.it("reminds once for each vault of a code not noted, and never of a noted one", function()
			local w = world()
			w.state = "unlocked"
			w.keeper.tick()
			w.keeper.tick()
			helpers.assert_eq({ w.reminded, w.keeper.is_noted() }, { 1, false }, "told is not noted")
			local restarted = world()
			restarted.state, restarted.mark = "unlocked", w.mark
			restarted.keeper.tick()
			helpers.assert_eq(restarted.reminded, 0, "not at each start")
			restarted.id = "fedcba9876543210"
			restarted.keeper.tick()
			helpers.assert_eq(restarted.reminded, 1, "another vault has another code")
			local unwritable = world()
			unwritable.state, unwritable.mark_refused = "unlocked", true
			unwritable.keeper.tick()
			unwritable.keeper.tick()
			helpers.assert_eq({ unwritable.reminded, #unwritable.logs }, { 1, 1 })
			local noted = world()
			noted.state, noted.mark = "unlocked", KEY_ID
			noted.keeper.tick()
			noted.mark = nil
			noted.keeper.tick()
			helpers.assert_eq({ noted.reminded, #noted.provisions, #noted.reloads }, { 0, 0, 0 })
		end)
	end)
end

--- A person asking to try again.
local function retry_cases(helpers)
	helpers.describe("metrics.engine.privacy.vault_keeper: a person's retry", function()
		helpers.it("asks at once, with leave to prompt", function()
			local w = world()
			w.keeper.retry()
			helpers.assert_eq({ #w.provisions, w.provisions[1].asked, #w.reloads }, { 1, true, 0 })
			w.keeper.retry()
			helpers.assert_eq(#w.provisions, 1, "one at a time")
			local locked = world()
			locked.state, locked.reason = "locked", "store locked"
			locked.keeper.retry()
			helpers.assert_eq({ #locked.reloads, locked.reloads[1].asked, #locked.provisions }, { 1, true, 0 })
		end)

		helpers.it("asks nothing when asking could not help", function()
			for _, case in ipairs({ { "unlocked" }, { "locked", Keyring.PENDING }, { "locked", Keyring.NEEDS_RECOVERY } }) do
				local w = world()
				w.state, w.reason = case[1], case[2]
				w.keeper.retry()
				helpers.assert_eq({ #w.provisions, #w.reloads }, { 0, 0 }, case[2] or case[1])
			end
			local w = world()
			w.keyring = nil
			w.keeper.retry()
			helpers.assert_eq(#w.provisions, 0)
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	mark_cases(helpers)
	create_cases(helpers)
	tick_cases(helpers)
	remind_cases(helpers)
	retry_cases(helpers)
end

return M
