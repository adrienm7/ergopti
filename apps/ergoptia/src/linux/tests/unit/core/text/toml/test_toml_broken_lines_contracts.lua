--- tests/unit/core/text/toml/test_toml_broken_lines_contracts.lua

--- Replays the shared vectors of the lines that end alone and of the tables under an array on the Linux suite.
require("tests.lua.core_text.toml_reader.broken_line_vectors_contract")(require("tests.helpers"))
require("tests.lua.core_text.toml_reader.array_owned_vectors_contract")(require("tests.helpers"))
