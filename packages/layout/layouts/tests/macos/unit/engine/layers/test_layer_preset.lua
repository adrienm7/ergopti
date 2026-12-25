--- tests/unit/layouts/engine/layers/test_layer_preset.lua

--- ==============================================================================
--- MODULE: Shared Recommended Layer Import
--- DESCRIPTION:
--- Replays the import contract against the one preset module this driver and
--- Linux share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.layers.layer_preset_contract").register(helpers)
