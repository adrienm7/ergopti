--- tests/support/metrics/vault_folder.lua

--- ==============================================================================
--- MODULE: Metrics Vault Folder
--- DESCRIPTION:
--- Runs the keystats over a real SQLite store and the real vault, with a scripted
--- Secret Service, in a temporary folder removed at the end.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell = require("core.process.adapters.shell_runner")

local MODULES = {
	"metrics.engine.keystats", "metrics.engine.journal.device_ledger", "metrics.engine.journal.sqlite_writer", "metrics.engine.privacy.vault", "metrics.engine.privacy.vault_pass",
	"metrics.engine.privacy.text_cipher", "metrics.engine.privacy.text_migration", "metrics.engine.transfer.host",
}

--- A scripted Secret Service shared by every start of one test. `lock` is what it
--- answers when asked whether it is locked.
local function fake_store()
	local items = {}
	local store = { lock = "unlocked" }
	store.probe_lock_async = function(_, on_answer) on_answer(store.lock) end
	store.store_async = function(id, token, _, on_answer)
		items["ref:" .. id] = token
		on_answer("ref:" .. id)
	end
	store.lookup_many = function(references)
		local tokens = {}
		for _, reference in ipairs(references) do tokens[reference] = items[reference] end
		return tokens, {}
	end
	return store
end

--- Creates the vault of a started daemon, as the keeper does.
local function create(vault)
	vault.provision(function(ready, reason) assert(ready, reason) end)
	return assert(vault.keyring().create())
end

--- Runs `body` with a function that starts a fresh daemon over one folder, the
--- folder, what creates the vault, and the scripted Secret Service of now.
return function(body)
	local folder = os.tmpname()
	os.remove(folder)
	assert(Shell.run("mkdir -p -- " .. Shell.quote(folder .. "/state")))
	local store = fake_store()
	local restore = helpers.keep_loaded(MODULES)
	--- @param forgotten boolean|nil Whether the device lost its key, so a vault stays locked.
	--- @param prepare function|nil Called with the text cipher before the store is read.
	local function start(forgotten, prepare)
		if forgotten then store = fake_store() end
		for _, name in ipairs(MODULES) do package.loaded[name] = nil end
		require("metrics.engine.privacy.vault")._set_store_for_test(store, folder .. "/state")
		if prepare then prepare(require("metrics.engine.privacy.text_cipher")) end
		local keystats = require("metrics.engine.keystats")
		keystats.init({ sqlite_path = folder .. "/metrics.sqlite", log_dir = folder .. "/logs", metrics_dir = folder .. "/metrics" })
		helpers.assert_eq(keystats.ledger_status().available, true, tostring(keystats.ledger_status().refusal))
		return keystats, require("tests.support.metrics.engine.storage.writer_rows").over(require("metrics.engine.journal.sqlite_writer")), require("metrics.engine.privacy.vault")
	end
	local ok, failure = pcall(body, start, folder, create, function() return store end)
	restore()
	Shell.run("rm -rf -- " .. Shell.quote(folder))
	if not ok then error(failure, 0) end
end
