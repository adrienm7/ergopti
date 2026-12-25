--- tests/support/metrics/journal_ports.lua

--- ==============================================================================
--- MODULE: Journal Test Ports
--- DESCRIPTION:
--- The boundaries around the real today.log rotation: the logger, the native
--- modules it reads through, and a text cipher that seals nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Module names a scope must restore after the rotation was loaded.
M.SLOTS = { "metrics.engine.journal.rotation", "metrics.engine.journal.set_aside",
	"metrics.engine.privacy.text_cipher", "core.logger.engine.logger", "core.fs.adapters.ledger_append",
	"hs.fs", "hs.json", "hs.sqlite3", "hs.timer" }

--- Installs the ports inside a stub scope.
--- @param logger table|nil Logger double, a silent one by default.
function M.install(logger)
	helpers.load_with_stubs("core.logger.engine.logger")
	package.loaded["core.logger.engine.logger"] = logger or helpers.make_logger_stub()
	for _, name in ipairs({ "fs", "json", "sqlite3", "timer" }) do package.loaded["hs." .. name] = _G.hs[name] end
	package.loaded["metrics.engine.privacy.text_cipher"] = {
		is_enabled = function() return false end, is_sealing = function() return false end,
		is_waiting = function() return false end, vault_state = function() return "absent" end,
		encrypt = function(_, _, text) return text end, decrypt = function(text) return text end,
	}
end

return M
