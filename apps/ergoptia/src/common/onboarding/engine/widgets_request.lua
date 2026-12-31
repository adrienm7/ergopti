--- common/onboarding/engine/widgets_request.lua

--- ==============================================================================
--- MODULE: Onboarding Widgets Request (Shared)
--- DESCRIPTION:
--- The answer of the wizard's step about the widgets of the desktop: the restarted
--- driver opens their gallery (pending_window.lua). No widget is added without being
--- chosen there. Windows does the same in onboarding/engine/widgets_request.ahk.
--- ==============================================================================

return require("onboarding.engine.pending_window").new({ log = "onboarding.widgets_request",
	key = require("core.text.engine.identifiers").desktop_widgets.request_key,
	answer = "widgets_now", name = "gallery of widgets", window = "gallery of widgets" })
