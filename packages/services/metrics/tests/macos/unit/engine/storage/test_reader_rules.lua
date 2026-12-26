--- tests/unit/metrics/engine/storage/test_reader_rules.lua

--- ==============================================================================
--- MODULE: Statistics Reader Rules (macOS)
--- DESCRIPTION:
--- Replays the shared cases of the application categories, media keys, Studio
--- n-grams, system events, slow segments and views.
--- The Linux suite runs the same cases.
--- ==============================================================================

require("tests.lua.metrics.readers.reader_rules").register(require("tests.helpers"))
