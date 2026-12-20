--- metrics/engine/wpm/constants.lua

--- ==============================================================================
--- MODULE: WPM Readout Canon Loader (Linux)
--- DESCRIPTION:
--- Reads _shared/metrics/data/wpm_widget/constants.toml once, through the shared
--- model's loader, which checks every key the readouts draw with.
---
--- FEATURES & RATIONALE:
--- 1. Read, never restated. The floating widget and the tray readout both draw
---    from this one table; neither holds a colour or a size of its own.
--- 2. Fail fast. A missing or mistyped key refuses the whole canon — the
---    readouts then stay off and say why, rather than draw with a guess.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Codec  = require("core.text.engine.toml_codec")
local Paths  = require("core.fs.engine.paths")
local Model  = require("metrics.engine.wpm_widget_model")

local LOG = "metrics.engine.wpm.constants"

-- The canon once read; nil until then or when it could not be read.
local _constants = nil

--- The checked canon, or nil when it cannot be read.
--- @return table|nil
function M.load()
	if _constants ~= nil then return _constants end
	local path = Paths.shared("metrics/data/wpm_widget/constants.toml")
	local canon, err = Model.load(path, Codec.decode, require("core.fs.adapters.file_system").read)
	if not canon then
		Logger.error(LOG, "The WPM readout canon is unusable (%s) — the readouts cannot draw.", tostring(err))
		return nil
	end
	_constants = canon
	Logger.info(LOG, "WPM readout canon loaded from the shared constants.")
	return _constants
end

-- The dictionary's [ledger] once read (Model.colour_group).
local _ledger = nil

--- The dictionary's [ledger], or nil when it cannot be read.
--- @return table|nil
function M.ledger()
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

--- Clears the cached canon and ledger. Tests only.
function M._reset()
	_constants = nil
	_ledger = nil
end

return M
