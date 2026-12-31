--- common/metrics/engine/privacy/vault_keeper.lua

--- ==============================================================================
--- MODULE: Metrics Vault Keeper (Shared)
--- DESCRIPTION:
--- Gives a vault to whoever has statistics on, without a question (maintainer
--- decision, 2026-12-24): creates it when there is none, opens it again when the
--- system's key store was not there at the start, and remembers whether the
--- recovery code was noted. The Windows mirror is KLVaultKeeper in
--- windows/metrics/engine/privacy/vault_keeper.ahk.
---
--- FEATURES & RATIONALE:
--- 1. The driver's periodic tick calls it; an attempt follows the last one by
---    [keystats] vault_retry_interval_ms, so a computer without a key store costs
---    one cheap question a minute, and never opens a password prompt by itself.
--- 2. A refusal loses nothing: the cipher records in clear meanwhile, and
---    `opened` seals the stored rows once the vault is open. Each reason is
---    logged once.
--- 3. A vault another computer sealed waits for its recovery code: only a person
---    has it, so nothing is tried again.
--- 4. No dialog opens by itself: a code must not appear on a screen being shared.
---    The code of a new vault is dropped, and the menu shows a new one. A person
---    is told so once for each vault; the menu keeps its row until the code is noted.
---    It counts as noted for one folder key, once a person said so or typed it:
---    the mark is a file of this device, never of the synced folder.
--- ==============================================================================

local M = {}

local Keyring = require("metrics.engine.privacy.vault_keyring")

--- Before the folder key's id in the mark: its person was told, and has not noted it yet.
local TOLD = "told:"

--- What remembers that the recovery code was noted.
--- @param ports table Those of new().
--- @return table mark { is_noted, note }
--- @return function remind_once Says once for each vault that its code is to be noted.
local function note_mark(ports)
	local mark, noted = {}, nil

	--- The id of the open folder key, or nil.
	local function open_id()
		local keyring = ports.keyring()
		return keyring and (select(2, keyring.active())) or nil
	end

	--- Whether the recovery code of the open vault was noted.
	--- @return boolean
	function mark.is_noted()
		local id = open_id()
		if not id then return false end
		if noted == nil then noted = ports.read_mark() or "" end
		return noted == id
	end

	--- Told before it is recorded: a mark that cannot be written repeats the notice
	--- at the next start, and never within this one.
	local function remind_once()
		local id = open_id()
		if not id or mark.is_noted() or noted == TOLD .. id then return end
		noted = TOLD .. id
		ports.remind()
		if ports.write_mark(noted) ~= true then ports.log("The notice about the recovery code could not be recorded.") end
	end

	--- Records that the code of the open vault was noted.
	--- @return boolean recorded
	function mark.note()
		local id = open_id()
		if not id or ports.write_mark(id) ~= true then return false end
		noted = id
		return true
	end

	return mark, remind_once
end

--- Says why the vault is not open, each reason once until it opens.
--- @param log function (message)
--- @return function refuse, function accepted
local function refusals(log)
	local last = nil
	return function(reason)
		reason = tostring(reason)
		if reason == last then return end
		last = reason
		log("The metrics vault is not open; it seals the statistics once it is (" .. reason .. ").")
	end, function() last = nil end
end

--- Builds the keeper of one driver.
--- @param ports table {
---   keyring = function() -> the open keyring or nil,
---   wanted = function() -> boolean: statistics are on,
---   provision = function(on_done(ok, reason), asked): makes sure this device has its key,
---   reload = function(on_done(state, reason), asked): reads the key store and the vault file again;
---     `asked` is true when a person asked for it, and only then may a prompt open,
---   opened = function(): the vault was just created or opened,
---   remind = function(): says that the code is still to be noted,
---   read_mark = function() -> string|nil, write_mark = function(text) -> boolean: the noted folder key, or the one told of,
---   now_ms = function() -> number, retry_ms = number,
---   log = function(message) }
--- @return table keeper { tick, create, retry, is_noted, note }
function M.new(ports)
	for _, name in ipairs({ "keyring", "wanted", "provision", "reload", "opened", "remind", "read_mark", "write_mark",
		"now_ms", "log" }) do
		assert(type(ports[name]) == "function", "the vault keeper needs the port " .. name)
	end
	assert(type(ports.retry_ms) == "number", "the vault keeper needs its retry interval")
	local keeper, remind_once = note_mark(ports)
	local busy, next_attempt = false, nil
	local refuse, accepted = refusals(ports.log)

	--- Creates the vault, seals the stored rows and says that its code is to be noted.
	--- @param on_done function|nil Receives (ok, reason).
	--- @param asked boolean|nil Whether a person asked for it.
	function keeper.create(on_done, asked)
		on_done = on_done or function() end
		if busy then return on_done(false, "busy") end
		busy = true
		ports.provision(function(ready, reason)
			busy = false
			if not ready then
				refuse(reason)
				return on_done(false, reason)
			end
			local code, create_reason = ports.keyring().create()
			if not code then
				refuse(create_reason)
				return on_done(false, create_reason)
			end
			accepted()
			ports.opened()
			remind_once()
			on_done(true)
		end, asked == true)
	end

	--- Asks the key store again for a vault that could not be opened.
	local function reopen(asked)
		busy = true
		ports.reload(function(state, reason)
			busy = false
			if state ~= "unlocked" then return refuse(reason) end
			accepted()
			ports.opened()
		end, asked)
	end

	--- Tries at once, for a person who read that the statistics are in clear.
	function keeper.retry()
		local keyring = ports.keyring()
		if busy or not keyring then return end
		local state, reason = keyring.state()
		if state == "unlocked" or reason == Keyring.PENDING or reason == Keyring.NEEDS_RECOVERY then return end
		if state == "absent" then keeper.create(nil, true) else reopen(true) end
	end

	--- One step, from the driver's periodic tick.
	function keeper.tick()
		local keyring = ports.keyring()
		if busy or not keyring or not ports.wanted() then return end
		local state, reason = keyring.state()
		if reason == Keyring.PENDING then return end
		if state == "unlocked" then return remind_once() end
		if reason == Keyring.NEEDS_RECOVERY then return refuse(reason) end
		local now = ports.now_ms()
		if next_attempt and now < next_attempt then return end
		next_attempt = now + ports.retry_ms
		if state == "absent" then keeper.create() else reopen(false) end
	end

	return keeper
end

return M
