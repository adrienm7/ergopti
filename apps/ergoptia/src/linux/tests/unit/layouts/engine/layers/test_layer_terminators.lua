--- tests/unit/layouts/engine/layers/test_layer_terminators.lua

--- ==============================================================================
--- MODULE: Shared Hotstring Terminators
--- DESCRIPTION:
--- Replays the terminator contract against the one catalogue and matcher this
--- driver and macOS share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.layers.layer_terminators_contract").register(helpers)
