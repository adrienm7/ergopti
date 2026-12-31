--- common/tests/lua/metrics/transfer/vault_refusals_contract.lua

--- ==============================================================================
--- MODULE: Metrics Vault Commands Refusals Contract
--- DESCRIPTION:
--- Every way a vault row of the metrics menu can fail or be canceled, over a
--- scripted keyring: the sentence shown, the reason logged, and nothing else.
--- vault_commands_contract.lua plays the flows over a real keyring.
--- ==============================================================================

local M = {}

local D = "dialog.metrics."
local TITLE = D .. "vault_title"

-- Set by register().
local helpers, Commands, Keyring

local PORTS = { "text", "keyring", "provision", "opened", "is_sealing", "confirm", "show_code", "copy", "ask",
	"inform", "refuse", "offer_copy", "changed", "log" }

--- One computer whose every port writes to a trace.
--- @param set table What the keyring and the dialogs answer.
local function desk(set)
	local trace = {}
	local function note(...) trace[#trace + 1] = table.concat({ ... }, " | ") end
	local keyring = {
		state = function() return set.state or "unlocked", set.why end,
		renew_recovery = function() return set.new_code, set.renew_reason end,
		unlock_with_recovery = function(code) note("unlock", code) return set.unlocked, set.unlock_reason end,
	}
	local ports = {
		text = function(key) return key == D .. "vault_code" and "{1}" or key end,
		keyring = function() if set.no_keyring then return nil end return keyring end,
		provision = function(on_done, asked) note("provision", tostring(asked)) on_done(set.ready ~= false, "no-store") end,
		opened = function() note("opened") end,
		is_sealing = function() return false end,
		confirm = function(title, body, answer) note("confirm", title, body) answer(set.confirm) end,
		show_code = function(title, body, label, _, closed) note("code", title, body, label) closed() end,
		copy = function() end,
		ask = function(title, body, answer) note("ask", title, body) answer(set.code) end,
		inform = function(title, body) note("inform", title, body) end,
		refuse = function(title, body) note("refuse", title, body) end,
		offer_copy = function() note("offer") end,
		changed = function() note("changed") end,
		log = function(message) note("log", message) end,
		keeper = {
			create = function(done, asked) note("create", tostring(asked)) done(set.created ~= false, set.create_reason) end,
			retry = function() note("retry") end,
			note = function() note("noted") return set.note_saved ~= false end,
			is_noted = function() return set.noted == true end,
		},
	}
	return Commands.new(ports), trace, ports
end

--- Runs a command and returns what it did.
local function run(name, set)
	local commands, trace = desk(set)
	commands[name](function() trace[#trace + 1] = "ready" end)
	return trace
end

local function refused(reason, sentence)
	return { "log | Metrics vault command refused: " .. reason .. ".", "refuse | " .. TITLE .. " | " .. D .. sentence, "changed" }
end

local function joined(...)
	local out = {}
	for _, part in ipairs({ ... }) do
		for _, line in ipairs(type(part) == "table" and part or { part }) do out[#out + 1] = line end
	end
	return out
end

local function keyring_cases()
	helpers.it("(vault-commands) refuses every row without a keyring", function()
		for _, name in ipairs({ "show_code", "with_code" }) do
			helpers.assert_eq(run(name, { no_keyring = true }), refused("no-keyring", "vault_unavailable"), name)
		end
		helpers.assert_eq(desk({ no_keyring = true }).notice(), "clear")
	end)

	helpers.it("(vault-commands) says why a locked vault cannot be used", function()
		for _, name in ipairs({ "show_code", "with_code" }) do
			helpers.assert_eq(run(name, { state = "locked", why = "denied" }),
				refused("locked: denied", "vault_unavailable"), name)
		end
		helpers.assert_eq(run("show_code", { state = "locked", why = Keyring.NEEDS_RECOVERY }),
			refused("locked: " .. Keyring.NEEDS_RECOVERY, "vault_needs_code"))
		helpers.assert_nil(desk({ state = "locked", why = Keyring.PENDING }).notice())
	end)

	helpers.it("(vault-commands) turns each reason a person can act on into its sentence", function()
		for reason, sentence in pairs({ malformed = "vault_code_typo", ["check-mismatch"] = "vault_code_typo",
			["wrong-code"] = "vault_code_wrong" }) do
			helpers.assert_eq(run("answer_notice", { state = "locked", why = Keyring.NEEDS_RECOVERY, code = "c", unlock_reason = reason }),
				joined("ask | " .. TITLE .. " | " .. D .. "vault_ask_code", "provision | true", "unlock | c", refused(reason, sentence)), reason)
		end
	end)
end

local function code_cases()
	local shown = { "code | " .. TITLE .. " | NEW | " .. D .. "vault_copy_code",
		"confirm | " .. TITLE .. " | " .. D .. "vault_ask_noted" }

	helpers.it("(vault-commands) asks before replacing a noted code only", function()
		helpers.assert_eq(run("show_code", { new_code = "NEW" }), joined(shown, "changed"))
		helpers.assert_eq(run("show_code", { new_code = "NEW", noted = true }),
			{ "confirm | " .. TITLE .. " | " .. D .. "vault_renew" })
		helpers.assert_eq(run("show_code", { renew_reason = "no-entropy" }), refused("no-entropy", "vault_unavailable"))
	end)

	helpers.it("(vault-commands) logs a noted code the keeper could not record", function()
		helpers.assert_eq(run("show_code", { new_code = "NEW", confirm = true }), joined(shown, "noted", "changed", "offer"))
		helpers.assert_eq(run("show_code", { new_code = "NEW", confirm = true, note_saved = false }),
			joined(shown, "noted", "log | The noted recovery code could not be recorded.", "changed", "offer"))
	end)

	helpers.it("(vault-commands) creates a vault first for a row that needs one", function()
		for name, after in pairs({ show_code = {}, with_code = { "ready" } }) do
			helpers.assert_eq(run(name, { state = "absent", new_code = "NEW" }),
				joined("create | true", shown, "changed", after), name)
			helpers.assert_eq(run(name, { state = "absent", created = false, create_reason = "full" }),
				joined("create | true", refused("full", "vault_clear")), name)
		end
	end)

	helpers.it("(vault-commands) goes on at once with a noted code, and shows one that was not", function()
		helpers.assert_eq(run("with_code", { noted = true }), { "ready" })
		helpers.assert_eq(run("with_code", { new_code = "NEW", confirm = true }), joined(shown, "noted", "changed", "ready"))
	end)
end

local function unlock_cases()
	local asked = "ask | " .. TITLE .. " | " .. D .. "vault_ask_code"
	local function locked(set)
		set.state, set.why = "locked", Keyring.NEEDS_RECOVERY
		return run("answer_notice", set)
	end

	helpers.it("(vault-commands) opens nothing without a code", function()
		for _, code in ipairs({ false, "" }) do
			helpers.assert_eq(locked({ code = code or nil }), { asked })
		end
		helpers.assert_eq(locked({ code = "mutated", unlocked = true })[2], "provision | true")
	end)

	helpers.it("(vault-commands) names why a synced folder stayed closed", function()
		helpers.assert_eq(locked({ code = "c", ready = false }),
			joined(asked, "provision | true", refused("no-store", "vault_unavailable")))
		helpers.assert_eq(locked({ code = "c", unlocked = false, unlock_reason = "io" }),
			joined(asked, "provision | true", "unlock | c", refused("io", "vault_unavailable")))
		helpers.assert_eq(locked({ code = "c", unlocked = true }), joined(asked, "provision | true", "unlock | c",
			"noted", "opened", "changed", "inform | " .. TITLE .. " | " .. D .. "vault_opened"))
	end)
end

local function notice_cases()
	helpers.it("(vault-commands) answers its own notice: retry, unlock or nothing", function()
		local commands, trace = desk({ noted = true })
		helpers.assert_nil(commands.notice())
		commands.answer_notice()
		helpers.assert_eq(trace, {})
		helpers.assert_eq(run("answer_notice", { no_keyring = true }),
			{ "inform | " .. TITLE .. " | " .. D .. "vault_clear", "retry" })
		helpers.assert_eq(run("answer_notice", { state = "locked", why = "denied" }),
			{ "inform | " .. TITLE .. " | " .. D .. "vault_clear", "retry" })
	end)

	helpers.it("(vault-commands) refuses to start without every port", function()
		local _, _, ports = desk({})
		local function refused_without(name, value, message)
			local saved = ports[name]
			ports[name] = value
			local ok, failure = pcall(Commands.new, ports)
			ports[name] = saved
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
		end
		for _, name in ipairs(PORTS) do refused_without(name, 5, "the vault commands need the port " .. name) end
		refused_without("keeper", 5, "the vault commands need the vault keeper")
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	Commands = require("metrics.engine.view.vault_commands")
	Keyring = require("metrics.engine.privacy.vault_keyring")
	helpers.describe("metrics vault command refusals (vault-commands)", function()
		keyring_cases()
		code_cases()
		unlock_cases()
		notice_cases()
	end)
end

return M
