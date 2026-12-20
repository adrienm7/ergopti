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
--- 3. The driver hands in its file reader and shared-path resolver: a shared
---    metrics engine file never opens a file or resolves a driver path itself
---    (test-metrics-shared-purity).
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Codec  = require("core.text.engine.toml_codec")
local Model  = require("metrics.engine.wpm_widget_model")

local LOG = "metrics.engine.wpm.ledger"

local M = {}

-- The ledger once read.
local _ledger = nil

--- The dictionary's [ledger], or nil (logged) when it cannot be read.
--- @param read function The driver's file reader: read(path) -> text|nil, err.
--- @param shared_path function The driver's resolver of a path under _shared.
--- @return table|nil ledger { category, correction_section, completion_section }
function M.get(read, shared_path)
	if _ledger ~= nil then return _ledger end
	assert(type(read) == "function", "wpm.ledger.get needs the driver's file reader")
	assert(type(shared_path) == "function", "wpm.ledger.get needs the driver's shared-path resolver")
	local ledger, err = Model.load_ledger(shared_path("dictionary/data/constants.toml"), Codec.decode, read)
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
