--- tests/unit/onboarding/test_permission_assistant_page.lua

--- ==============================================================================
--- MODULE: Permissions assistant page (permissions-assistant-drag)
--- DESCRIPTION:
--- Every string the assistant draws resolves in all 21 locales with its
--- placeholders, and the page embeds its data so that no translated text or
--- path can close the script element it lives in.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULES = { "onboarding.ui.permission_dialog.assistant", "core.i18n.engine.i18n" }

--- Loads the page builder with an i18n fake recording every key it reads.
--- @param fn function Receives (Assistant, keys).
local function with_page(fn)
	helpers.with_stub_scope(MODULES, function()
		local keys = {}
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) keys[key] = 0; return "T(" .. key .. ")" end,
			format = function(key, ...) keys[key] = select("#", ...); return "T(" .. key .. ")" .. table.concat({ ... }, "|") end,
			get_locale = function() return "en" end,
		}
		package.loaded["onboarding.ui.permission_dialog.assistant"] = nil
		fn(require("onboarding.ui.permission_dialog.assistant"), keys)
	end)
end

--- Reads one shipped locale.
--- @param code string Locale code.
--- @return table strings
local function locale(code)
	local handle = assert(io.open(helpers.shared("core/i18n/data/locales/" .. code .. ".json"), "rb"))
	local decoded = Json.decode(handle:read("*a"))
	handle:close()
	return decoded
end

helpers.describe("permissions assistant page (permissions-assistant-drag)", function()
	helpers.it("every key it draws exists in every locale with its placeholders", function()
		with_page(function(Assistant, keys)
			Assistant.strings("App")
			keys["permission_assistant.window_title"] = 0
			keys["permission_assistant.drag_label"] = 0
			keys["permission_assistant.action.allow"] = 1
			keys["permission_assistant.action.switch"] = 1
			keys["permission_assistant.plus_fallback"] = 1
			keys["startup.former_bundle_rename_failed"] = 3
			keys["menu.global.permissions_assistant"] = 0
			keys["platform_reason.privacy_permission_lists_are_macos"] = 0
			for _, code in ipairs({ "ar", "cs", "da", "de", "en", "es", "fr", "he", "hi", "it", "ja", "ko", "nl", "no",
				"pl", "pt", "ru", "sv", "tr", "uk", "zh" }) do
				local strings = locale(code)
				for key, arity in pairs(keys) do
					local text = strings[key]
					helpers.assert_true(type(text) == "string" and text ~= "", code .. " lacks " .. key)
					for index = 1, arity do
						helpers.assert_true(text:find("{" .. index .. "}", 1, true) ~= nil, code .. " " .. key .. " lacks {" .. index .. "}")
					end
				end
			end
		end)
	end)

	helpers.it("the embedded data cannot close its script element", function()
		with_page(function(Assistant)
			local strings = Assistant.strings("</script><b>")
			local html = Assistant.render(strings, { state = "guiding", rows = {
				{ id = "accessibility", status = "missing", required = true, focused = true, fallback = "</script>",
					action = "</script>" },
			} })
			local _, closes = html:gsub("</script>", "")
			helpers.assert_eq(closes, 1, "only the page's own script end tag")
			helpers.assert_true(html:find("T(permission_assistant.heading)&lt;/script&gt;", 1, true) ~= nil,
				"the heading is escaped as text")
		end)
	end)

	helpers.it("granted reads green with AAA contrast in light and dark, beside its glyph and text "
		.. "(permissions-granted-green)", function()
		with_page(function(Assistant)
			local html = Assistant.render(Assistant.strings("App"), { state = "guiding", rows = {} })
			local light = html:match(":root{color%-scheme:light dark;%-%-ok:(#%x%x%x%x%x%x)}")
			local dark = html:match("prefers%-color%-scheme:dark%){:root{%-%-ok:(#%x%x%x%x%x%x)}}")
			helpers.assert_true(light ~= nil and dark ~= nil, "both themes declare the granted colour")
			local function luminance(hex)
				local total = 0
				for index, weight in ipairs({ 0.2126, 0.7152, 0.0722 }) do
					local c = tonumber(hex:sub(index * 2, index * 2 + 1), 16) / 255
					c = c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
					total = total + weight * c
				end
				return total
			end
			local function contrast(a, b)
				local la, lb = luminance(a), luminance(b)
				return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05)
			end
			-- macOS window backgrounds: white in light mode, #1e1e1e in dark mode.
			helpers.assert_true(contrast(light, "#ffffff") >= 7, "light theme below 7:1")
			helpers.assert_true(contrast(dark, "#1e1e1e") >= 7, "dark theme below 7:1")
			helpers.assert_true(html:find(".granted .dot,.granted .state{color:var(--ok)", 1, true) ~= nil,
				"the glyph and the state text both turn green")
			helpers.assert_true(html:find("granted:'\\u2713'", 1, true) ~= nil, "a check mark, not colour alone")
			helpers.assert_true(html:find(".missing .dot{color:CanvasText}", 1, true) ~= nil, "pending rows stay neutral")
		end)
	end)
end)
