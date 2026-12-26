--- tests/unit/metrics/engine/privacy/test_network_name.lua

--- ==============================================================================
--- MODULE: Stored Wi-Fi Names And Hotstring Families
--- DESCRIPTION:
--- Replays the shared cases of the two rules that keep a name of the user out of
--- the stored statistics.
--- ==============================================================================

require("tests.lua.metrics.transfer.network_name_contract").register(require("tests.helpers"))

require("tests.lua.metrics.transfer.text_envelope_contract").register(require("tests.helpers"))
