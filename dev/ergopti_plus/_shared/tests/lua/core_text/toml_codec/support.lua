--- _shared/tests/lua/core_text/toml_codec/support.lua

--- ==============================================================================
--- MODULE: TOML Codec Contract Support
--- DESCRIPTION:
--- What the encoder and decoder contracts of the TOML codec share.
---
--- FEATURES & RATIONALE:
--- 1. One spelling of the header every saved document starts with.
--- 2. One reading of a refusal, whatever the runner adds to its message.
--- ==============================================================================

local M = {}

-- Every encoded document starts with it.
M.PREAMBLE = "# Hammerspoon configuration — auto-generated. Hand-edits are\n"
	.. "# preserved across saves provided the file remains valid TOML.\n"

--- What a refused call raises, without the source position a runner's own assert
--- may add in front of it.
--- @param helpers table The driver's test helpers.
--- @param call function The call to refuse.
--- @param ... any Its arguments.
--- @return string message
function M.refusal(helpers, call, ...)
	local ok, failure = pcall(call, ...)
	helpers.assert_eq(ok, false, "the call is refused")
	return (failure:gsub("^.-:%d+: ", ""))
end

return M
