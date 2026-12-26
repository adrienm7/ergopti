--- tests/unit/shortcuts/test_workflow_engine_edges.lua

--- ==============================================================================
--- MODULE: Linux Workflow Engine Edges
--- DESCRIPTION:
--- Replays on the Linux runtime the shared contracts of the refusals and edge
--- answers of the workflow engine
--- (_shared/tests/lua/workflows/).
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.workflows.workflow_step_value_contract").register(helpers)
