--- _shared/metrics/engine/wpm/ledger.lua

--- ==============================================================================
--- MODULE: WPM Dictionary Ledger (Shared)
--- DESCRIPTION:
--- The dictionary's [ledger] (dictionary/data/constants.toml), read once for the
--- WPM readouts of both Lua drivers: it names the category whose colour the
--- dictionary's own correction and completion sources take
--- (wpm_widget_model.colour_group).
---
--- FEATURES & RATIONALE:
--- 1. One reader: macOS and Linux each carried this cached loader, which the
---    shared literal inventory refuses for a Lua function both drivers spell.
--- 2. A ledger that cannot be read is logged once per attempt and answers nil,
---    so a readout takes no group colour instead of a wrong one.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Paths  = require("core.fs.engine.paths")
local Codec  = require("core.text.engine.toml_codec")
local Model  = require("metrics.engine.wpm_widget_model")

local LOG = "metrics.engine.wpm.ledger"

local M = {}

-- The ledger once read.
local _ledger = nil

--- The dictionary's [ledger], or nil (logged) when it cannot be read.
--- @return table|nil ledger { category, correction_section, completion_section }
function M.get()
	if _ledger ~= nil then return _ledger end
	local ledger, err = Model.load_ledger(Paths.shared("dictionary/data/constants.toml"), Codec.decode,
		require("core.fs.adapters.file_system").read)
	if not ledger then
		Logger.error(LOG, "The dictionary ledger is unusable (%s) — its readouts take no group colour.", tostring(err))
		return nil
	end
	_ledger = ledger
	return _ledger
end

--- Clears the cached ledger. Tests only.
function M._reset()
	_ledger = nil
end

return M
