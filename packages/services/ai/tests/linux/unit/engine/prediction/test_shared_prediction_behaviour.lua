--- tests/unit/ai/engine/prediction/test_shared_prediction_behaviour.lua

--- ==============================================================================
--- MODULE: Shared AI Prediction Behaviour (Linux)
--- DESCRIPTION:
--- Runs the shared behaviour contracts of the AI engine's prediction modules
--- through the Linux driver's own assertions, runtime and module paths.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.ai.prediction.rewrite_behaviour_contract").run(helpers)
require("tests.lua.ai.prediction.tone_behaviour_contract").run(helpers)
require("tests.lua.ai.prediction.prompt_action_behaviour_contract").run(helpers)
require("tests.lua.ai.prediction.vision_behaviour_contract").run(helpers)
require("tests.lua.ai.prediction.prompt_builder_core_behaviour_contract").run(helpers)
require("tests.lua.ai.prediction.test_prediction_behaviour_contract").run(helpers)
require("tests.lua.ai.prediction.translate_behaviour_contract").run(helpers)

return true
