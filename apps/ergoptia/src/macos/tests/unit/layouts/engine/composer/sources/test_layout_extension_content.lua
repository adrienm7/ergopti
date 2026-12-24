--- tests/unit/layouts/engine/composer/sources/test_layout_extension_content.lua

--- ==============================================================================
--- MODULE: Shared Layout Extension Content
--- DESCRIPTION:
--- Holds the check, download and staging of a layout's extension files to the
--- contract this driver and Linux share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.sources.layout_extension_content_contract").register(helpers)
