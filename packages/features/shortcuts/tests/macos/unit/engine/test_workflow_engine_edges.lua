--- tests/unit/shortcuts/engine/test_workflow_engine_edges.lua

--- ==============================================================================
--- MODULE: macOS Workflow Engine Edges
--- DESCRIPTION:
--- Replays on the Hammerspoon runtime the shared contracts of the refusals and
--- edge answers of the workflow engine
--- (_shared/tests/lua/workflows/).
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.workflows.workflow_step_value_contract").register(helpers)
require("tests.lua.workflows.workflow_model_edges_contract").register(helpers, helpers.shared)
require("tests.lua.workflows.workflow_screen_edges_contract").register(helpers, helpers.shared)
require("tests.lua.workflows.workflow_editor_host_edges_contract").register(helpers, helpers.shared)
require("tests.lua.workflows.workflow_editor_host_log_contract").register(helpers, helpers.shared)
