--- tests/unit/core/ui/dialogs/test_permission_dialog.lua

--- ==============================================================================
--- MODULE: Permission dialog (permission-dialog-native)
--- DESCRIPTION:
--- After an update, the first launch printed the Accessibility instructions as
--- one long single-line banner along the Dock. The wait now shows a native
--- window: the localized title, numbered steps naming ErgoptiPlus and the path
--- of Ergoptia.app to add with + (never the runtime nested in it, whose
--- "Hammerspoon" entry alone left a first install untrusted, field report
--- 2026-11-23), the other copies signed differently when there are some,
--- "Open Settings" reopening the exact pane and "Later". It must close itself
--- when the grant poll succeeds, never stack a second copy, and never block or
--- break the boot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local ACCESSIBILITY_URL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
-- The runtime the process reports, and the app the steps name and quote.
local RUNTIME_PATH = "/Applications/Ergoptia.app/Contents/Frameworks/" .. require("core.text._generated.identifiers").app.engine_bundle
local BUNDLE_PATH = "/Applications/Ergoptia.app"
local COPIES = { "/Users/me/ergopti/build/macos/Ergoptia.app" }

local MODULES = {
	"onboarding.ui.permission_dialog", "core.ui.ui.builder", "core.ui.ui.webview_close_owner", "core.ui.ui.webview_controller_pool", "core.i18n.engine.i18n", "onboarding.engine.accessibility_wait",
	"onboarding.adapters.accessibility_permission", "core.process.adapters.shell_runner",
}

--- Reads one shipped locale with its product names filled, as the real
--- translator returns it.
--- @param code string Locale code.
--- @return table strings
local function locale_strings(code)
	local handle = assert(io.open(helpers.shared("core/i18n/data/locales/" .. code .. ".json"), "rb"))
	local decoded = Json.decode(handle:read("*a"))
	handle:close()
	return require("core.i18n.engine.product_names").fill_catalogue(decoded)
end

--- Reads the French locale, the maintainer's language.
--- @return table strings
local function french()
	return locale_strings("fr")
end

--- Runs one case against a fresh dialog, a recording window factory and the
--- French strings.
--- @param body function Receives the harness.
local function with_dialog(body)
	helpers.with_fresh_modules(MODULES, function()
		local fr = french()
		local h = { windows = {}, urls = {}, fr = fr }
		package.loaded["core.ui.ui.builder"] = {
			PERMISSION_DIALOG_CHROME = "permission_dialog",
			get_app_geometry = function(id)
				h.geometry_id = id
				return { width = 560, height = 400 }
			end,
			get_centered_frame = function(w, height) return { x = 440, y = 250, w = w, h = height } end,
			-- The shared present helper: raises and focuses, never sets a level.
			force_focus = function(wv, is_new, lifecycle)
				h.focuses = (h.focuses or 0) + 1
				h.focus_is_new = is_new
				h.focus_owner = lifecycle.is_current
				return wv ~= nil
			end,
			show_webview = function(opts)
				if h.factory_error then error(h.factory_error) end
				local wv = { opts = opts, raised = 0, deleted = false }
				-- The factory double shows nothing itself, so show() is a raise.
				function wv.show(self) self.raised = self.raised + 1; return self end
				function wv.delete(self)
					self.deleted = true
					opts.on_close()
				end
				h.windows[#h.windows + 1] = wv
				return wv
			end,
		}
		package.loaded["core.process.adapters.shell_runner"] = {
			open = function(url) h.urls[#h.urls + 1] = url; return true end,
		}
		h.dialog = helpers.load_with_stubs("onboarding.ui.permission_dialog", {
			webview = { usercontent = { new = function(name)
				h.bridge_name = name
				return { setCallback = function(self, fn) h.post = fn; return self end }
			end } },
			image = {
				imageFromName = function()
					return { encodeAsURLString = function() return "data:image/png;base64,AAAA" end }
				end,
				iconForFile = function(path)
					h.icon_path = path
					return { encodeAsURLString = function() return "data:image/png;base64,AAAA" end }
				end,
			},
			screen = { mainScreen = function()
				return { frame = function() return { x = 0, y = 25, w = 1440, h = 875 } end }
			end },
			processInfo = { bundlePath = RUNTIME_PATH, bundleID = "fr.ergopti.ergoptia.hammerspoon" },
		})
		-- load_with_stubs installs its key-echo i18n baseline; the dialog captures
		-- i18n at require time, so the French fake goes in and the dialog reloads.
		local active = { code = "fr", strings = fr }
		package.loaded["core.i18n.engine.i18n"] = {
			get_locale = function() return active.code end,
			get = function(key) return active.strings[key] or key end,
			format = function(key, ...)
				local text = active.strings[key] or key
				for n, value in ipairs({ ... }) do
					text = text:gsub("{" .. n .. "}", (tostring(value):gsub("%%", "%%%%")))
				end
				return text
			end,
		}
		--- Switches the UI language the dialog reads.
		function h.use_locale(code)
			active.code, active.strings = code, locale_strings(code)
		end
		package.loaded["onboarding.ui.permission_dialog"] = nil
		h.dialog = require("onboarding.ui.permission_dialog")
		h.permission = require("onboarding.adapters.accessibility_permission")
		--- Posts one button action as the page does.
		function h.click(action)
			h.post({ name = h.bridge_name, webView = h.windows[#h.windows], body = { action = action } })
		end
		--- Counts the windows still open.
		function h.open_count()
			local count = 0
			for _, wv in ipairs(h.windows) do if not wv.deleted then count = count + 1 end end
			return count
		end
		body(h)
		-- with_fresh_modules restores the cache too; the explicit release keeps
		-- the suite-wide shell_runner stub hygiene scan able to see it.
		package.loaded["core.process.adapters.shell_runner"] = nil
	end)
end

--- Runs one case against the real window factory while the process is
--- untrusted: the webview's window lookup goes through Accessibility, so it
--- finds nothing, and every deferred focus retry is captured to be drained.
--- @param body function Receives the harness.
local function with_untrusted_factory(body)
	local owned = { "onboarding.ui.permission_dialog", "core.ui.ui.builder", "core.ui.ui.webview_close_owner", "core.ui.ui.webview_controller_pool", "core.timing.engine.deferred_work", "core.i18n.engine.i18n" }
	helpers.with_stub_scope(owned, function()
		local h = { deferred = {}, activations = 0, levels = {}, fronts = {}, shows = 0 }
		package.loaded["core.timing.engine.deferred_work"] = {
			after = function(_, callback)
				h.deferred[#h.deferred + 1] = callback
				return true
			end,
		}
		local view = setmetatable({}, {})
		for _, name in ipairs({ "windowTitle", "windowStyle", "shadow", "allowTextEntry", "allowGestures",
			"windowCallback", "navigationCallback", "html" }) do
			view[name] = function(self) return self end
		end
		function view:allowNewWindows(value)
			if value == nil then return self.allow_new_windows ~= false end
			assert(type(value) == "boolean", "allowNewWindows expects a boolean")
			self.allow_new_windows = value
			return self
		end
		function view:deleteOnClose(value)
			if value == nil then return self.delete_on_close == true end
			self.delete_on_close = value
			return self
		end
		function view.level(self, level) h.levels[#h.levels + 1] = level; return self end
		function view.show(self) h.shows = h.shows + 1; return self end
		function view.bringToFront(self, above_all) h.fronts[#h.fronts + 1] = above_all == true; return self end
		function view.hswindow() return nil end
		function view.delete(self) setmetatable(self, nil); return self end
		local LEVELS = { floating = 3, screenSaver = 1000 }
		h.floating = LEVELS.floating
		helpers.load_with_stubs("onboarding.ui.permission_dialog", {
			webview = {
				windowMasks = { titled = 1, closable = 2, utility = 16 },
				new = function() return view end,
				usercontent = { new = function()
					return { setCallback = function(self) return self end }
				end },
			},
			drawing = { windowLevels = LEVELS },
			focus = function() h.activations = h.activations + 1 end,
			screen = { mainScreen = function()
				return { frame = function() return { x = 0, y = 25, w = 1280, h = 775 } end }
			end },
			processInfo = { bundlePath = RUNTIME_PATH, bundleID = "fr.ergopti.ergoptia.hammerspoon" },
		})
		h.dialog = require("onboarding.ui.permission_dialog")
		h.permission = require("onboarding.adapters.accessibility_permission")
		--- Runs every deferred focus retry, including those each retry schedules.
		function h.drain()
			local ran = 0
			while #h.deferred > 0 and ran < 100 do
				table.remove(h.deferred, 1)()
				ran = ran + 1
			end
		end
		body(h)
	end)
end

helpers.describe("permission dialog (permission-dialog-native)", function()
	helpers.it("stays at the floating level and never takes focus while untrusted", function()
		with_untrusted_factory(function(h)
			h.dialog.guide_accessibility(h.permission, COPIES)
			helpers.assert_eq(h.dialog.is_open("accessibility_copies"), true)
			h.drain()
			h.dialog.guide_accessibility(h.permission, COPIES)
			h.drain()
			helpers.assert_eq(h.shows, 2, "shown once, then raised within its level")
			for _, above_all in ipairs(h.fronts) do
				helpers.assert_eq(above_all, false,
					"the screen-saver level would cover System Settings and the macOS prompt")
			end
			helpers.assert_eq(#h.levels, 1)
			helpers.assert_eq(h.levels[1], h.floating, "the chrome level is the only level set")
			helpers.assert_eq(h.activations, 0, "activating Hammerspoon pulls focus away from System Settings")
		end)
	end)

	helpers.it("shows a native window with the localized title, steps and buttons", function()
		with_dialog(function(h)
			local close = h.dialog.guide_accessibility(h.permission, COPIES)
			helpers.assert_eq(type(close), "function")
			helpers.assert_eq(#h.windows, 1, "one window, not a banner")
			local opts = h.windows[1].opts
			helpers.assert_eq(h.geometry_id, "permission_dialog")
			helpers.assert_eq(opts.focus, false, "the dialog never takes focus from System Settings")
			helpers.assert_eq(opts.chrome, "permission_dialog", "the factory's one floating exception")
			helpers.assert_eq(opts.title, h.fr["permission_dialog.window_title"],
				"the brand-less title: ui_builder adds the product prefix once")
			helpers.assert_true(opts.usercontent ~= nil, "buttons answer through the script bridge")
			local html = opts.html_string
			helpers.assert_contains(html, "<h1>Une autre copie d’Ergoptia est installée</h1>")
			helpers.assert_contains(html, "<ol>")
			-- The dialog opens before the pane, which may not open at all, while
			-- macOS shows its own prompt for the same permission.
			helpers.assert_true(html:find("vient de s’ouvrir", 1, true) == nil,
				"step 1 must not say the pane has opened before it has")
			helpers.assert_contains(html, "(sinon, cliquer sur « Ouvrir les Réglages »)",
				"step 1 names the button that opens the pane when it did not open")
			helpers.assert_contains(html, "Si macOS le demande aussi, choisir d’ouvrir Réglages Système.")
			helpers.assert_contains(html, "rouvrir Ergoptia pour revoir ces étapes",
				"Later must say how to get the steps back")
			-- The switch can be the other copy's: the dialog names every one of them.
			helpers.assert_contains(html, "Quitter ces autres copies et les placer dans la corbeille : " .. COPIES[1])
			helpers.assert_contains(html, "Activer « Ergoptia » dans la liste.")
			local _, items = html:gsub("<li>", "")
			helpers.assert_eq(items, 4, "opened, other copies, this copy's path, then the toggle")
			helpers.assert_contains(html, '<html lang="fr" dir="auto">')
			helpers.assert_contains(html, '<code dir="ltr">' .. BUNDLE_PATH .. "</code>")
			helpers.assert_contains(html, ">Ouvrir les Réglages</button>")
			helpers.assert_contains(html, ">" .. h.fr["common.later"] .. "</button>")
			helpers.assert_contains(html, "data:image/png;base64,AAAA")
			helpers.assert_contains(html, "messageHandlers." .. h.bridge_name .. ".postMessage")
			helpers.assert_eq(opts.frame.x, 40, "the dialog leaves the Settings switches uncovered")
		end)
	end)

	-- A first install: macOS's prompt added a "Hammerspoon" entry, turning it on
	-- did not start the driver, and nothing said to add Ergoptia.app with +
	-- (field report 2026-11-23, accessibility-steps-name-the-app).
	helpers.it("walks a lone copy through adding and turning on Ergoptia.app", function()
		with_dialog(function(h)
			local close = h.dialog.guide_accessibility(h.permission, {})
			helpers.assert_eq(type(close), "function")
			helpers.assert_eq(h.dialog.is_open("accessibility"), true)
			local opts = h.windows[1].opts
			helpers.assert_eq(opts.focus, false, "the dialog never takes focus from System Settings")
			helpers.assert_eq(opts.chrome, "permission_dialog", "shown before the grant, so floating")
			local html = opts.html_string
			helpers.assert_contains(html, "<h1>Autoriser Ergoptia à lire le clavier</h1>")
			helpers.assert_contains(html, "rien à redémarrer ni à recharger",
				"the user must not look for a reload they do not know about")
			helpers.assert_contains(html, "(sinon, cliquer sur « Ouvrir les Réglages »)")
			helpers.assert_contains(html, "Si Ergoptia n’est pas dans la liste, cliquer sur le bouton + sous "
				.. "la liste, appuyer sur ⌘⇧G, coller <code dir=\"ltr\">" .. BUNDLE_PATH .. "</code>, appuyer sur "
				.. "Entrée, puis cliquer sur Ouvrir.", "the + step quotes the app the user installed")
			helpers.assert_contains(html, "Activer l’interrupteur à côté de Ergoptia.")
			helpers.assert_true(html:find(RUNTIME_PATH, 1, true) == nil,
				"the runtime nested in the app is not what the user adds")
			local _, items = html:gsub("<li>", "")
			helpers.assert_eq(items, 3, "opened, add with +, then the toggle")
			local add_at = html:find("cliquer sur le bouton +", 1, true)
			local toggle_at = html:find("Activer l’interrupteur", 1, true)
			helpers.assert_true(add_at ~= nil and toggle_at ~= nil and add_at < toggle_at,
				"the app is added before its switch is turned on")
			helpers.assert_eq(h.icon_path, BUNDLE_PATH, "the icon is the one beside the ErgoptiPlus switch")
			close()
			helpers.assert_eq(h.dialog.is_open(), false, "the wait's closer closes the steps")
		end)
	end)

	helpers.it("names the app and its path, never the runtime, in every locale", function()
		local handle = assert(io.popen('ls "' .. helpers.shared("core/i18n/data/locales") .. '"'))
		local codes = {}
		for name in handle:lines() do
			local code = name:match("^(%a%a)%.json$")
			if code ~= nil then codes[#codes + 1] = code end
		end
		handle:close()
		helpers.assert_eq(#codes, 21, "every shipped locale is checked")
		for _, code in ipairs(codes) do
			with_dialog(function(h)
				h.use_locale(code)
				for _, kind in ipairs({ "accessibility", "accessibility_copies" }) do
					local content = h.dialog.content(kind, BUNDLE_PATH, COPIES)
					local add, toggle = content.steps[#content.steps - 1], content.steps[#content.steps]
					helpers.assert_contains(add, BUNDLE_PATH, code .. " " .. kind .. ": the + step quotes the app")
					helpers.assert_contains(add, "Ergoptia", code .. " " .. kind .. ": the + step names the app")
					helpers.assert_true(add:find("Hammerspoon", 1, true) == nil,
						code .. " " .. kind .. ": the + step must not send the user to the runtime entry")
					helpers.assert_true(add:find("+", 1, true) ~= nil and add:find("⌘⇧G", 1, true) ~= nil,
						code .. " " .. kind .. ": the + step says how to reach the path")
					helpers.assert_contains(toggle, "Ergoptia", code .. " " .. kind .. ": the switch is ErgoptiPlus's")
					helpers.assert_true(content.body:find("Hammerspoon", 1, true) == nil,
						code .. " " .. kind .. ": the body names no runtime the user did not install")
					helpers.assert_true(not (add .. toggle .. content.body):find("{%d}"),
						code .. " " .. kind .. ": every placeholder is filled")
				end
			end)
		end
	end)

	helpers.it("resolves the app to add from the running runtime", function()
		with_dialog(function(h)
			helpers.assert_eq(h.permission.grant_app_path(), BUNDLE_PATH,
				"the launcher bundle, not the engine nested in it")
			helpers.assert_eq(h.dialog.app_name(BUNDLE_PATH), "Ergoptia")
			helpers.assert_eq(require("onboarding.adapters.accessibility_copies").app_path("/Applications/Hammerspoon.app"),
				"/Applications/Hammerspoon.app", "a runtime that is its own app is named as itself")
			local ok = pcall(h.dialog.show, { kind = "accessibility", bundle_path = "relative/ErgoptiPlus",
				open_settings = function() return true end })
			helpers.assert_eq(ok, false, "a path that names no app bundle is refused")
		end)
	end)

	helpers.it("reopens the exact Accessibility pane from Open Settings", function()
		with_dialog(function(h)
			h.dialog.guide_accessibility(h.permission, COPIES)
			h.click("open_settings")
			helpers.assert_eq(#h.urls, 1)
			helpers.assert_eq(h.urls[1], ACCESSIBILITY_URL)
			helpers.assert_eq(h.open_count(), 1, "the dialog stays while the user acts")
		end)
	end)

	helpers.it("closes on Later without stopping anything else", function()
		with_dialog(function(h)
			h.dialog.guide_accessibility(h.permission, COPIES)
			h.click("later")
			helpers.assert_eq(h.open_count(), 0)
			helpers.assert_eq(h.dialog.is_open("accessibility_copies"), false)
			helpers.assert_eq(#h.urls, 0)
		end)
	end)

	helpers.it("raises the open dialog instead of stacking a duplicate", function()
		with_dialog(function(h)
			h.dialog.guide_accessibility(h.permission, COPIES)
			h.dialog.guide_accessibility(h.permission, COPIES)
			helpers.assert_eq(h.dialog.show({
				kind = "accessibility_copies", open_settings = h.permission.open_settings, bundle_path = BUNDLE_PATH,
				copies = COPIES,
			}), true)
			helpers.assert_eq(#h.windows, 1, "one owner, one window")
			helpers.assert_eq(h.windows[1].raised, 2, "each repeat raises the existing window")
			h.windows[1]:delete()
			helpers.assert_eq(h.dialog.is_open(), false, "the user's close button releases the owner")
			h.dialog.guide_accessibility(h.permission, COPIES)
			helpers.assert_eq(#h.windows, 2, "a closed dialog can be shown again")
		end)
	end)

	helpers.it("never raises into the boot when the window cannot be built", function()
		with_dialog(function(h)
			h.factory_error = "WebKit unavailable"
			local close = h.dialog.guide_accessibility(h.permission, COPIES)
			helpers.assert_eq(type(close), "function", "the wait still gets a closer")
			helpers.assert_eq(h.dialog.is_open(), false, "a failed window leaves no owner behind")
			close()
			local no_path = setmetatable({ grant_app_path = function() return nil, "absent" end },
				{ __index = h.permission })
			h.factory_error = nil
			helpers.assert_eq(type(h.dialog.guide_accessibility(no_path, COPIES)), "function")
			helpers.assert_eq(#h.windows, 0, "a dialog that cannot name the app is not shown")
			h.dialog.guide_accessibility(h.permission, COPIES)
			helpers.assert_eq(#h.windows, 1, "a later request still opens the dialog")
		end)
	end)

	helpers.it("refuses to name no copies", function()
		with_dialog(function(h)
			for _, copies in ipairs({ {}, false }) do
				local ok = pcall(h.dialog.show, { kind = "accessibility_copies", bundle_path = BUNDLE_PATH,
					copies = copies or nil, open_settings = function() return true end })
				helpers.assert_eq(ok, false, "the copies dialog without a copy has nothing to say")
			end
			helpers.assert_eq(#h.windows, 0)
		end)
	end)

	helpers.it("escapes translated text and the path in the page", function()
		with_dialog(function(h)
			local html = h.dialog.render({
				locale = "fr", title = "<b>&", body = "\"x\"", steps = { "a /p<q", "b", "c /p<q" }, path_step = 3,
				open_label = "O", later_label = "L",
			}, "/p<q", nil)
			helpers.assert_contains(html, "&lt;b&gt;&amp;")
			helpers.assert_contains(html, "&quot;x&quot;")
			helpers.assert_contains(html, "<li>c <code dir=\"ltr\">/p&lt;q</code></li>")
			helpers.assert_contains(html, "<li>a /p&lt;q</li>", "only the + step sets the path apart")
			helpers.assert_true(html:find("<b>&", 1, true) == nil)
		end)
	end)

	-- Tap-holds stayed off until the remap guardian was allowed in the
	-- background, and nothing said where: the same dialog now has those steps.
	helpers.it("shows the Login Items steps as an ordinary focused window (guardian-approval-steps)", function()
		with_dialog(function(h)
			local opened = 0
			helpers.assert_eq(h.dialog.show({
				kind = "login_items", open_settings = function() opened = opened + 1; return true end,
			}), true, "the Login Items kind quotes no path")
			helpers.assert_eq(#h.windows, 1)
			local opts = h.windows[1].opts
			helpers.assert_true(opts.focus ~= false, "a trusted process presents it focused (ui-focus-not-topmost)")
			helpers.assert_nil(opts.chrome, "only the Accessibility dialog floats above other apps")
			helpers.assert_eq(opts.title, h.fr["permission_dialog.window_title"])
			local html = opts.html_string
			helpers.assert_contains(html, "<h1>Autoriser Ergoptia en arrière-plan</h1>")
			helpers.assert_contains(html, "Cliquer sur « Ouvrir les Réglages » : Réglages Système s’ouvre sur "
				.. "Général &gt; Ouverture et extensions", "step 1 names the pane and the button that opens it")
			helpers.assert_contains(html, "« Autoriser en arrière-plan »", "step 2 names the list macOS shows")
			helpers.assert_contains(html, "Activer l’interrupteur à côté d’Ergoptia.")
			local _, items = html:gsub("<li>", "")
			helpers.assert_eq(items, 3, "three numbered steps")
			helpers.assert_true(html:find("<code", 1, true) == nil, "no path to paste in Login Items")
			helpers.assert_true(html:find("Hammerspoon", 1, true) == nil,
				"macOS lists the guardian under the app's name")
			h.click("open_settings")
			helpers.assert_eq(opened, 1, "Open Settings runs the Login Items opener")
		end)
	end)

	helpers.it("raises an open Login Items dialog through the focus helper", function()
		with_dialog(function(h)
			local spec = { kind = "login_items", open_settings = function() return true end }
			h.dialog.show(spec)
			h.dialog.show(spec)
			helpers.assert_eq(#h.windows, 1, "one owner, one window")
			helpers.assert_eq(h.focuses, 1, "presented again like any window")
			helpers.assert_eq(h.focus_is_new, false)
			helpers.assert_eq(h.windows[1].raised, 0, "the floating raise is the Accessibility one only")
			local focus_owner = h.focus_owner
			helpers.assert_true(focus_owner())
			h.dialog.close("login_items")
			helpers.assert_eq(focus_owner(), false, "closed dialog cannot receive a focus retry")
			h.dialog.show(spec)
			helpers.assert_eq(focus_owner(), false, "replacement cannot revive the old retry")
		end)
	end)

	helpers.it("tells its owner once, whoever closes the dialog", function()
		with_dialog(function(h)
			local closes = 0
			local function show()
				return h.dialog.show({
					kind = "login_items",
					open_settings = function() return true end,
					on_closed = function() closes = closes + 1 end,
				})
			end
			show()
			h.click("later")
			helpers.assert_eq(closes, 1, "Later")
			show()
			h.windows[#h.windows]:delete()
			helpers.assert_eq(closes, 2, "the close button")
			show()
			helpers.assert_eq(h.dialog.close("login_items"), true)
			helpers.assert_eq(closes, 3, "the owner's own close")
			show()
			h.dialog.guide_accessibility(h.permission, COPIES)
			helpers.assert_eq(closes, 4, "another permission taking the dialog")
			helpers.assert_eq(h.dialog.close("accessibility_copies"), true)
			helpers.assert_eq(closes, 4, "each close is reported once")
		end)
	end)

	helpers.it("reads right to left in Hebrew and Arabic", function()
		for _, code in ipairs({ "he", "ar" }) do
			with_dialog(function(h)
				h.use_locale(code)
				h.dialog.guide_accessibility(h.permission, COPIES)
				local html = h.windows[1].opts.html_string
				helpers.assert_contains(html, '<html lang="' .. code .. '" dir="auto">',
					"the page direction follows the translated text")
				local title = h.dialog.content("accessibility_copies", BUNDLE_PATH, COPIES).title
				local lone_lead = h.dialog.content("accessibility", BUNDLE_PATH).title:byte(1)
				helpers.assert_true(lone_lead >= 0xD6 and lone_lead <= 0xDB,
					"the " .. code .. " Accessibility title must open with a right-to-left letter too")
				helpers.assert_contains(html, "<h1>" .. title)
				-- dir="auto" takes the first strong letter of the page, the title's:
				-- U+0590..U+06FF (Hebrew, Arabic) start with UTF-8 bytes 0xD6..0xDB.
				local lead = title:byte(1)
				helpers.assert_true(lead >= 0xD6 and lead <= 0xDB,
					"the " .. code .. " title must open with a right-to-left letter for dir=auto")
				local login_lead = h.dialog.content("login_items").title:byte(1)
				helpers.assert_true(login_lead >= 0xD6 and login_lead <= 0xDB,
					"the " .. code .. " Login Items title must open with a right-to-left letter too")
				helpers.assert_true(html:find("80px;padding:0 0 0", 1, true) == nil
					and html:find("margin-inline-start:80px", 1, true) ~= nil,
					"a left margin would keep the steps on the left of a right-to-left page")
				helpers.assert_contains(html, '<code dir="ltr">' .. BUNDLE_PATH .. "</code>",
					"the path reads left to right inside a right-to-left step")
				local code_rule = html:match("code{[^}]*}") or ""
				helpers.assert_contains(code_rule, "display:inline-block",
					"an inline path wrapped in a right-to-left line starts at the wrong end")
			end)
		end
	end)
end)

helpers.describe("Permission dialog retains refused closes (permission-dialog-close-custody)", function()
	helpers.it("retains the original window and callback after deletion throws", function()
		with_dialog(function(h)
			local closes = 0
			helpers.assert_true(h.dialog.show({ kind = "login_items", open_settings = function() return true end,
				on_closed = function() closes = closes + 1 end }))
			local window = h.windows[1]
			local delete = window.delete
			window.delete = function() error("independent original window deletion refusal") end
			helpers.assert_eq(h.dialog.close("login_items"), false)
			helpers.assert_true(h.dialog.is_open("login_items"), "the original session remains reachable")
			helpers.assert_eq(closes, 0, "an unsuccessful delete is not a closed notification")
			helpers.assert_eq(window.deleted, false)
			helpers.assert_eq(h.dialog.show({ kind = "accessibility_copies", bundle_path = BUNDLE_PATH, copies = COPIES,
				open_settings = function() return true end }), false, "another permission cannot replace pending cleanup")
			helpers.assert_eq(#h.windows, 1)
			window.delete = delete
			helpers.assert_true(h.dialog.close("login_items"))
			helpers.assert_true(window.deleted)
			helpers.assert_eq(closes, 1)
			helpers.assert_eq(h.dialog.is_open("login_items"), false)
			helpers.assert_true(h.dialog.close("login_items"))
			helpers.assert_eq(closes, 1, "retry after settlement cannot notify twice")
		end)
	end)

	helpers.it("refuses recursive replacement until the original delete returns", function()
		with_dialog(function(h)
			local closes, deletes = 0, 0
			helpers.assert_true(h.dialog.show({ kind = "login_items", open_settings = function() return true end,
				on_closed = function() closes = closes + 1 end }))
			local window = h.windows[1]
			local delete = window.delete
			window.delete = function(self)
				deletes = deletes + 1
				helpers.assert_eq(h.dialog.close("login_items"), false, "the same native delete cannot be reentered")
				helpers.assert_eq(h.dialog.show({ kind = "login_items", open_settings = function() return true end }), false)
				return delete(self)
			end
			helpers.assert_true(h.dialog.close("login_items"))
			helpers.assert_eq(deletes, 1)
			helpers.assert_eq(closes, 1)
			helpers.assert_eq(h.open_count(), 0)
		end)
	end)
end)

helpers.describe("Permission dialog close acknowledgements survive reentry (permission-dialog-close-reentry)", function()
	helpers.it("keeps a native close acknowledged when deletion then throws after a replacement opens", function()
		with_dialog(function(h)
			local closes, replacement_closes = 0, 0
			helpers.assert_true(h.dialog.show({ kind = "login_items", open_settings = function() return true end,
				on_closed = function()
					closes = closes + 1
					helpers.assert_true(h.dialog.show({ kind = "login_items", open_settings = function() return true end,
						on_closed = function() replacement_closes = replacement_closes + 1 end }))
				end }))
			local original = h.windows[1]
			local delete = original.delete
			original.delete = function(self)
				delete(self)
				error("independent secondary error after the genuine native close callback")
			end
			helpers.assert_true(h.dialog.close("login_items"), "the original native callback is its close acknowledgement")
			helpers.assert_eq(closes, 1)
			helpers.assert_eq(replacement_closes, 0)
			helpers.assert_eq(#h.windows, 2)
			helpers.assert_true(original.deleted)
			helpers.assert_eq(h.windows[2].deleted, false, "the new owner is not part of the original close")
			helpers.assert_true(h.dialog.is_open("login_items"))
			helpers.assert_true(h.dialog.close("login_items"))
			helpers.assert_eq(replacement_closes, 1)
		end)
	end)

	helpers.it("lets the window opened by the close callback supersede an outer show", function()
		with_dialog(function(h)
			local closes = 0
			helpers.assert_true(h.dialog.show({ kind = "login_items", open_settings = function() return true end,
				on_closed = function()
					closes = closes + 1
					helpers.assert_true(h.dialog.show({ kind = "login_items", open_settings = function() return true end }))
				end }))
			helpers.assert_eq(h.dialog.show({ kind = "accessibility_copies", bundle_path = BUNDLE_PATH, copies = COPIES,
				open_settings = function() return true end }), false, "the reentrant owner supersedes this request")
			helpers.assert_eq(closes, 1)
			helpers.assert_eq(#h.windows, 2, "the outer call creates no orphaned third window")
			helpers.assert_eq(h.open_count(), 1)
			helpers.assert_true(h.dialog.is_open("login_items"))
			helpers.assert_eq(h.dialog.is_open("accessibility_copies"), false)
			helpers.assert_true(h.dialog.close("login_items"))
			helpers.assert_eq(h.open_count(), 0)
		end)
	end)
end)
