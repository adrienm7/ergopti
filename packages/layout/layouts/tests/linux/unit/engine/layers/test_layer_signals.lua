--- tests/unit/layouts/engine/layers/test_layer_signals.lua

--- ==============================================================================
--- MODULE: Shared Layer Signals and Observation
--- DESCRIPTION:
--- Replays the control-signal and source-observation contract against the
--- modules this driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.layers.layer_signals_contract").register(helpers)
