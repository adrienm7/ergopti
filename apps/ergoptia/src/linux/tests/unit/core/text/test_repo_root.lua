--- tests/unit/core/text/test_repo_root.lua

--- ==============================================================================
--- MODULE: Repository Root From a Driver Tree
--- DESCRIPTION:
--- Replays the shared repository-root contract from this driver's folder.
--- ==============================================================================

require("tests.lua.core_text.repo_root_contract").run(require("tests.helpers"), "ergoptia.linux")
