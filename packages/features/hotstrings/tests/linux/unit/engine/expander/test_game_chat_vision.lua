--- tests/unit/hotstrings/engine/expander/test_game_chat_vision.lua

--- ==============================================================================
--- MODULE: Shared Game Chat Vision
--- DESCRIPTION:
--- Replays the shared chat detection vectors against the vision policy
--- this driver and the other Lua driver share; Windows replays the same vectors.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.game_chat_vision_contract").register(helpers, require("core.fs.engine.paths").shared)
