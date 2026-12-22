--- tests/meta/corpus/test_corpus_tap_dance.lua

--- ==============================================================================
--- MODULE: Tap-Dance Corpus Replay (Linux)
--- DESCRIPTION:
--- Replays _shared/tests/corpus/tap_dance/vectors.json through the shared
--- tap-dance machine the Linux engine runs (tap_hold/engine/tap_dance.lua).
--- The Windows suite replays the same file through its AutoHotkey port.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local TapDance = require("tap_hold.engine.tap_dance")
local Contract = require("tests.lua.keyboard.tap_dance_contract")

local SHARED = helpers.driver_root() .. "/../_shared"

local handle = assert(io.open(SHARED .. "/tests/corpus/tap_dance/vectors.json", "r"))
local corpus = assert(Json.decode(handle:read("*a")), "tap_dance/vectors.json does not decode")
handle:close()

Contract.run(helpers, "linux", corpus, TapDance, require("tap_hold.engine.loader").tap_dance_fields().max_count)
