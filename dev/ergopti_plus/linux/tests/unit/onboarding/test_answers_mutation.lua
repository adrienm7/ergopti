--- tests/unit/onboarding/test_answers_mutation.lua

--- Runs the shared answers boundary contract on this driver.
local helpers = require("tests.helpers")
require("tests.lua.onboarding.answers_mutation_contract")(helpers)
require("tests.lua.onboarding.answers_payload_mutation_contract")(helpers)
require("tests.lua.onboarding.answers_state_mutation_contract")(helpers)
