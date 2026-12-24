--- tests/unit/core/fs/engine/test_zip_writer_bytes.lua

--- ==============================================================================
--- MODULE: ZIP Writer Bytes and Refusals (macOS)
--- DESCRIPTION:
--- zip_writer takes its bit operations from the running interpreter, so the
--- golden archive of the Linux suite is replayed here under Lua 5.4 too.
--- ==============================================================================

local helpers = require("tests.helpers")
local RepoRoot = require("core.text.engine.repo_root")

local function linux_suite(name)
	dofile(helpers.driver_root() .. "/" .. RepoRoot.id_from_tree("ergoptia.linux", "tests/unit/core/fs/" .. name))
end

linux_suite("test_engine_zip_writer.lua")
