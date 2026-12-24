--- tests/unit/ai/engine/settings/test_shared_settings_behaviour.lua

--- ==============================================================================
--- MODULE: Shared AI Settings Behaviour (macOS)
--- DESCRIPTION:
--- Runs the shared behaviour contracts of the AI engine's settings modules
--- through the macOS driver's own assertions, runtime and module paths.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.ai.settings.profile_registry_codec_behaviour_contract").run(helpers)
require("tests.lua.ai.settings.profile_selector_behaviour_contract").run(helpers)
require("tests.lua.ai.settings.request_settings_behaviour_contract").run(helpers)
require("tests.lua.ai.settings.display_policy_behaviour_contract").run(helpers)
require("tests.lua.ai.settings.enable_admission_core_behaviour_contract").run(helpers)

return true
