--- _shared/tests/lua/diagnostics/raised_message.lua

--- ==============================================================================
--- MODULE: Raised Message Assertion
--- DESCRIPTION:
--- Checks the exact text of an error and the file its position blames. An error
--- raised with a stack level blames the calling test file and an assert blames
--- its own module, so a wrong level blames another file or drops the position.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Asserts that a call raises one message, blamed on one file.
--- @param blamed string File name the position must give.
--- @param call function Makes the call; it must not be a tail call.
--- @param message string The exact message, without its position.
return function(blamed, call, message)
	local raised = tostring(helpers.assert_throws(call, "expected: " .. message))
	local file, text = raised:match("^.-([%w_]+%.lua):%d+: (.*)$")
	helpers.assert_eq({ file = file, text = text or raised }, { file = blamed, text = message })
end
