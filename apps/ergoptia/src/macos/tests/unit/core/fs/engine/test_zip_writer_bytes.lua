--- tests/unit/core/fs/engine/test_zip_writer_bytes.lua

--- ==============================================================================
--- MODULE: ZIP Writer Bytes and Refusals (macOS)
--- DESCRIPTION:
--- zip_writer takes its bit operations from the running interpreter, so the
--- golden archive of the Linux suite is replayed here under Lua 5.4 too.
--- ==============================================================================

local helpers = require("tests.helpers")

dofile(helpers.driver_root() .. "/../linux/tests/unit/core/fs/test_engine_zip_writer.lua")
