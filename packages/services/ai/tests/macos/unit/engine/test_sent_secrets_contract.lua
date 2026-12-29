--- tests/unit/ai/engine/test_sent_secrets_contract.lua

--- ==============================================================================
--- MODULE: Secrets A Request Sent (macOS)
--- DESCRIPTION:
--- Runs the shared contract of the secrets a request sent through the macOS
--- driver, its assertions, runtime and module paths.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.ai.api.sent_secrets_contract").run(helpers)

return true
