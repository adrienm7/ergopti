--- tests/unit/shortcuts/test_workflow_running.lua

--- ==============================================================================
--- MODULE: Linux User Workflow Running
--- DESCRIPTION:
--- Replays the shared contracts of a running workflow (runner, effect,
--- interpreter, store and owner edges) on the Linux runtime.
--- ==============================================================================

local helpers = require("tests.helpers")
local shared = require("core.fs.engine.paths").shared

require("tests.lua.workflows.workflow_runner_edges_contract").register(helpers, shared)
require("tests.lua.workflows.workflow_effects_contract").register(helpers, shared)
require("tests.lua.workflows.workflow_interpreter_edges_contract").register(helpers, shared)
require("tests.lua.workflows.workflow_store_contract").register(helpers, shared)
require("tests.lua.workflows.workflow_owner_edges_contract").register(helpers, shared)
require("tests.lua.workflows.workflow_reentry_contract").register(helpers, shared)
