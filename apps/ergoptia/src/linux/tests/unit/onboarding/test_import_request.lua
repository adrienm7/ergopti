--- tests/unit/onboarding/test_import_request.lua

--- The wizard's « import from another application » answer across the restart.
local helpers = require("tests.helpers")

helpers.describe("onboarding.engine.import_request", function()
	require("tests.lua.onboarding.import_request_contract")(helpers)
end)
