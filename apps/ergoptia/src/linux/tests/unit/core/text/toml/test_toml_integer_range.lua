--- tests/unit/core/text/toml/test_toml_integer_range.lua

--- ==============================================================================
--- MODULE: TOML Integer Range (Linux)
--- DESCRIPTION:
--- Runs the shared contract of the integers the typed document reader refuses
--- (_shared/tests/lua/settings/toml_integer_range_vectors_contract.lua).
--- ==============================================================================

require("tests.lua.settings.toml_integer_range_vectors_contract")(require("tests.helpers"))
