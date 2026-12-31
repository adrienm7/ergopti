--- tests/unit/metrics/ui/test_desktop_widgets_desk.lua

--- The desk of the desktop widgets plays the stories every driver plays, and its
--- service costs nothing to who has no widget.
local helpers = require("tests.helpers")
require("tests.lua.metrics.widget_desk_contract").run(helpers)
require("tests.lua.metrics.widget_service_contract")(helpers, require("menu.engine.manifest_menu"), require("core.i18n.engine.i18n").get)
