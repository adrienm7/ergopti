--- tests/unit/ai/engine/prediction/test_engine_a_context.lua

--- ==============================================================================
--- MODULE: Prediction Admission By The Text Field
--- DESCRIPTION:
--- Drives predict() and the selection actions' exclusion check through every
--- answer of the privacy owner, the secure field detector and the foreground
--- probe: what the user types leaves the machine only when each one positively
--- admits it, and an answer that arrives after the request was cancelled admits
--- nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")

local TEXT = "Bonjour à tous"
local SUPPRESSED = "Prediction suppressed: secure field or excluded context."
local DETECTOR = "platform.focus.secure_field_detector"
local ADMITTED = { app_id = "kate", title = "Draft", native_identity = "x11:7" }
local SECURE_KEY, URL_KEY = "llm.trigger.secure_filter_enabled", "llm.trigger.url_bar_filter_enabled"

--- Asserts that a request reached the backend.
local function assert_sent(w, message)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1, message)
	w.assert_logged("debug", SUPPRESSED, 0)
end

--- Asserts that a request was refused before the backend, and said why.
local function assert_suppressed(w, message)
	helpers.assert_eq(w.engine.predict(TEXT), false, message)
	helpers.assert_eq(#w.chats, 0, message)
	w.assert_logged("debug", SUPPRESSED)
end

--- The admitted identity with one field changed; `false` removes it.
local function identity(field, value)
	local changed = {}
	for key, kept in pairs(ADMITTED) do changed[key] = kept end
	if field then changed[field] = value or nil end
	return changed
end





-- ====================================
-- ====================================
-- ======= 1/ The Privacy Owner =======
-- ====================================
-- ====================================

World.it("sends when the privacy guard answers a literal false", { ports = { privacy_guard = function() return false end } },
	function(w) assert_sent(w) end)

for name, guard in pairs({
	["true"] = function() return true end,
	["nothing"] = function() end,
	["an error"] = function() error("the probe died") end,
}) do
	World.it("sends nothing when the privacy guard answers " .. name, { ports = { privacy_guard = guard } },
		function(w) assert_suppressed(w) end)
end

World.it("sends nothing when the request was cancelled while the guard ran", {}, function(w)
	w.ports.privacy_guard = function() w.engine.dismiss(); return false end
	w.engine.init(w.ports)
	w.logs = {}
	assert_suppressed(w)
end)

World.it("sends in a window whose identity is whole", { ports = { privacy_context = function() return identity() end } },
	function(w) assert_sent(w) end)

for name, context in pairs({
	["raises"] = function() error("the probe died") end,
	["is no table"] = function() return "kate" end,
	["has no application"] = function() return identity("app_id", false) end,
	["has a blank application"] = function() return identity("app_id", "  ") end,
	["has a truncated application"] = function() return identity("app_id", "ka\0te") end,
	["has an application starting with a null byte"] = function() return identity("app_id", "\0kate") end,
	["has a numeric application"] = function() return identity("app_id", 12) end,
	["has no title"] = function() return identity("title", false) end,
	["has no native identity"] = function() return identity("native_identity", false) end,
	["has a blank native identity"] = function() return identity("native_identity", " ") end,
	["inherits its application"] = function()
		return setmetatable(identity("app_id", false), { __index = { app_id = "kate" } })
	end,
}) do
	World.it("sends nothing when the window's identity " .. name, { ports = { privacy_context = context } },
		function(w) assert_suppressed(w) end)
end

World.it("sends nothing when the request was cancelled while the identity was read", {}, function(w)
	w.ports.privacy_context = function() w.engine.dismiss(); return identity() end
	w.engine.init(w.ports)
	w.logs = {}
	assert_suppressed(w)
end)





-- =========================================
-- =========================================
-- ========== 2/ The Secure Field ==========
-- =========================================
-- =========================================

World.it("sends nothing from a password field", { world = { secure = true } }, function(w)
	assert_suppressed(w)
	helpers.assert_eq(w.secure_probes, 1)
	helpers.assert_eq(w.focus_probes, 0, "nothing else is read before the gate")
end)

World.it("sends nothing when the field cannot be classified", {}, function(w)
	w.on.secure = function() error("no accessibility bus") end
	assert_suppressed(w)
end)

World.it("asks no detector once both filters are off",
	{ preferences = { [SECURE_KEY] = false, [URL_KEY] = false }, world = { secure = true, url_bar = true } }, function(w)
		assert_sent(w)
		helpers.assert_eq(w.secure_probes, 0)
		helpers.assert_eq(#w.url_probes, 0)
	end)

World.it("leaves the password field alone when only the address bar filter is on",
	{ preferences = { [SECURE_KEY] = false, [URL_KEY] = true }, world = { secure = true } }, function(w)
		assert_sent(w)
		helpers.assert_eq(w.secure_probes, 0)
		helpers.assert_eq(w.url_probes, { "editor" })
	end)

World.it("filters password fields, not address bars, when neither setting can be read",
	{ world = { url_bar = true } }, function(w)
		local triggers = require("ai.engine.settings.trigger_settings")
		local get = triggers.get
		triggers.get = function(name)
			if name == "secure_filter_enabled" or name == "url_bar_filter_enabled" then return nil end
			return get(name)
		end
		assert_sent(w)
		helpers.assert_eq(w.secure_probes, 1)
		helpers.assert_eq(#w.url_probes, 0)
		w.engine.dismiss()
		w.secure, w.chats = true, {}
		assert_suppressed(w)
	end)

for name, filters in pairs({ ["password"] = { true, false }, ["address bar"] = { false, true } }) do
	World.it("sends nothing when the " .. name .. " filter has no detector",
		{ preferences = { [SECURE_KEY] = filters[1], [URL_KEY] = filters[2] } }, function(w)
			w.without(DETECTOR, function() assert_suppressed(w) end)
		end)
end

World.it("sends without a detector when nothing is filtered",
	{ preferences = { [SECURE_KEY] = false, [URL_KEY] = false } }, function(w)
		helpers.assert_eq(w.without(DETECTOR, function() assert_sent(w) end), 0, "nothing needs the detector")
	end)





-- ========================================
-- ========================================
-- ========== 3/ The Address Bar ==========
-- ========================================
-- ========================================

local URL_ON = { [URL_KEY] = true }

World.it("sends nothing from an address bar", { preferences = URL_ON, world = { url_bar = true } },
	function(w) assert_suppressed(w) end)

World.it("sends nothing when the address bar cannot be classified", { preferences = URL_ON }, function(w)
	w.on.url = function() error("no accessibility bus") end
	assert_suppressed(w)
end)

World.it("classifies the address bar of the application the privacy owner named",
	{ preferences = URL_ON, ports = { privacy_context = function() return identity() end } }, function(w)
		w.on.foreground = function() error("the foreground must not be asked again") end
		assert_sent(w)
		helpers.assert_eq(w.url_probes, { "kate" })
	end)

for name, foreground in pairs({ ["blank"] = { appId = " " }, ["missing"] = {}, ["not a table"] = "editor" }) do
	World.it("sends nothing when the foreground application is " .. name,
		{ preferences = URL_ON, world = { foreground = foreground } }, function(w)
			assert_suppressed(w)
			helpers.assert_eq(#w.url_probes, 0)
		end)
end

World.it("sends nothing when the foreground probe fails", { preferences = URL_ON }, function(w)
	w.on.foreground = function() error("no window manager") end
	assert_suppressed(w)
end)

World.it("sends nothing when the driver has no foreground probe",
	{ preferences = URL_ON, modules = { ["core.process.adapters.lifecycle"] = {} } }, function(w) assert_suppressed(w) end)





-- ==============================================
-- ==============================================
-- ========== 4/ Applications Excluded ==========
-- ==============================================
-- ==============================================

local EXCLUDED = { ["llm.trigger.disabled_apps"] = { "kate" } }

World.it("reads the exclusion from the foreground application", { preferences = EXCLUDED }, function(w)
	helpers.assert_eq(w.engine._focused_app_excluded(), false)
	w.foreground = { appId = "kate" }
	helpers.assert_eq(w.engine._focused_app_excluded(), true)
end)

World.it("reads the exclusion from the privacy owner's application first",
	{ preferences = EXCLUDED, ports = { privacy_context = function() return identity() end } }, function(w)
		helpers.assert_eq(w.engine._focused_app_excluded(), true, "the foreground says « editor »")
	end)

World.it("leaves the refusal to the privacy gate when the owner blocks",
	{ preferences = EXCLUDED, world = { foreground = { appId = "kate" } }, ports = { privacy_guard = function() return true end } },
	function(w) helpers.assert_eq(w.engine._focused_app_excluded(), false) end)

for name, foreground in pairs({ ["blank"] = { appId = "" }, ["missing"] = {}, ["not a table"] = "kate" }) do
	World.it("excludes nothing when the foreground application is " .. name,
		{ preferences = EXCLUDED, world = { foreground = foreground } }, function(w)
			local asked = 0
			require("ai.engine.settings.trigger_settings").is_app_disabled = function() asked = asked + 1; return true end
			helpers.assert_eq(w.engine._focused_app_excluded(), false)
			helpers.assert_eq(asked, 0, "an unknown application is never compared to the list")
		end)
end

World.it("excludes nothing when the foreground probe fails or is absent", { preferences = EXCLUDED }, function(w)
	w.on.foreground = function() error("no window manager") end
	helpers.assert_eq(w.engine._focused_app_excluded(), false)
	package.loaded["core.process.adapters.lifecycle"] = {}
	helpers.assert_eq(w.engine._focused_app_excluded(), false)
end)

World.it("asks for a selection, not for an automatic trigger", {}, function(w)
	local asked
	require("ai.engine.settings.trigger_settings").is_app_disabled = function(app, automatic) asked = { app, automatic } end
	helpers.assert_eq(w.engine._focused_app_excluded(), false)
	helpers.assert_eq(asked, { "editor", false })
end)

World.it("refuses a request in an excluded application, before any focus probe", { preferences = EXCLUDED }, function(w)
	helpers.assert_eq(w.engine.predict(TEXT, { app_id = "kate" }), false)
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.focus_probes, 0)
	w.assert_logged("debug", "the application is excluded")
	w.engine.predict(TEXT, { app_id = "gedit" })
	helpers.assert_eq(#w.chats, 1)
end)
