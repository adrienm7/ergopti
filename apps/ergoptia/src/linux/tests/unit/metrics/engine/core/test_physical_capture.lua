--- tests/unit/metrics/engine/core/test_physical_capture.lua

--- ==============================================================================
--- MODULE: Physical Capture Permission
--- DESCRIPTION:
--- Replays the shared cases of what lets a physical key press be kept: the
--- receipt channels, the subscriptions, the accepted context and the history.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.metrics.typing.physical_observation_contract").register(helpers)
require("tests.lua.metrics.typing.physical_context_contract").register(helpers)
require("tests.lua.metrics.typing.physical_subscription_contract").register(helpers)
require("tests.lua.metrics.typing.physical_accepted_context_contract").register(helpers)
require("tests.lua.metrics.typing.physical_authority_contract").register(helpers)
require("tests.lua.metrics.typing.physical_lease_policy_contract").register(helpers)
require("tests.lua.metrics.typing.physical_conjunction_contract").register(helpers)
require("tests.lua.metrics.typing.physical_conjunction_edge_contract").register(helpers)
require("tests.lua.metrics.typing.physical_lifecycle_contract").register(helpers)
require("tests.lua.metrics.typing.physical_lifecycle_edge_contract").register(helpers)
require("tests.lua.metrics.typing.physical_history_edge_contract").register(helpers)
require("tests.lua.metrics.typing.physical_coordinator_contract").register(helpers)
require("tests.lua.metrics.typing.physical_permission_history_contract").register(helpers)
