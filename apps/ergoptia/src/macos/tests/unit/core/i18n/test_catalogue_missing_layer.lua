--- tests/unit/core/i18n/test_catalogue_missing_layer.lua

--- A locale file that cannot be loaded leaves the other layers in the page catalogue.
local helpers = require("tests.helpers")
require("tests.lua.catalogue_missing_layer_contract")(helpers)
