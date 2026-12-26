--- tests/unit/layouts/engine/layers/test_layer_files.lua

--- ==============================================================================
--- MODULE: Shared Layer File Loader
--- DESCRIPTION:
--- Replays the layer-file contracts (file format, context, bindings) against
--- the one loader this driver and Linux share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.layers.layer_file_format_contract").register(helpers)
require("tests.lua.layouts.layers.layer_context_contract").register(helpers)
require("tests.lua.layouts.layers.layer_binding_contract").register(helpers)
