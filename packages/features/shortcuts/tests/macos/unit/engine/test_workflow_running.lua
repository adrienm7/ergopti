--- tests/unit/shortcuts/engine/test_workflow_running.lua

--- ==============================================================================
--- MODULE: macOS User Workflow Running
--- DESCRIPTION:
--- Replays the shared contracts of a running workflow (runner, effect,
--- interpreter, store and owner edges) on the Hammerspoon runtime.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.workflows.workflow_runner_edges_contract").register(helpers, helpers.shared)
require("tests.lua.workflows.workflow_effects_contract").register(helpers, helpers.shared)
require("tests.lua.workflows.workflow_interpreter_edges_contract").register(helpers, helpers.shared)
require("tests.lua.workflows.workflow_store_contract").register(helpers, helpers.shared)
require("tests.lua.workflows.workflow_owner_edges_contract").register(helpers, helpers.shared)
require("tests.lua.workflows.workflow_reentry_contract").register(helpers, helpers.shared)
