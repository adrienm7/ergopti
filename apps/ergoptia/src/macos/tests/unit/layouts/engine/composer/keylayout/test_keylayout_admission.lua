--- tests/unit/layouts/engine/composer/keylayout/test_keylayout_admission.lua

--- ==============================================================================
--- MODULE: Keylayout Conversion Admission
--- DESCRIPTION:
--- Runs the conversion admission contract of the .keylayout reader
--- this driver and Linux share.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.layouts.keylayout.keylayout_admission_contract").register(helpers)
