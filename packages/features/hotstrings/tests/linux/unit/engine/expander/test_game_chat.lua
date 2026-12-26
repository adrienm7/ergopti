--- tests/unit/hotstrings/engine/expander/test_game_chat.lua

--- ==============================================================================
--- MODULE: Shared Game Chat
--- DESCRIPTION:
--- Replays the shared game mode and chat mode vectors against the state machine
--- this driver and the other Lua driver share; Windows replays the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.game_chat_contract").register(helpers, require("core.fs.engine.paths").shared)
