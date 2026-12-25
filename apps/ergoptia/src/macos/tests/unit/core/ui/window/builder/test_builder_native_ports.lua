--- tests/unit/core/ui/window/builder/test_builder_native_ports.lua

--- ==============================================================================
--- MODULE: Webview Factory Native Ports
--- DESCRIPTION:
--- The factory's small native contracts: the WebKit warm-up and who still owns
--- its window, which addresses reach the browser, the size and place a window
--- opens at, its chrome and its title. Each is asserted by the exact native call
--- it makes and the exact value it answers, on both sides of every condition.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")

local Fixture = require("tests.support.core.ui.builder_native_ports_fixture")

local with_builder, MANIFEST = Fixture.with_builder, Fixture.MANIFEST
--- The bare message of a call that must raise at this file's own line.
local function refusal(call) return Ports.refusal("test_builder_native_ports.lua", call) end





-- ==========================
-- ==========================
-- ======= 1/ Warm-up =======
-- ==========================
-- ==========================

local WARMED = { "html <html><body></body></html>", "hide" }
local WARMED_THEN_DELETED = { WARMED[1], WARMED[2], "delete" }
local STARTED = "start: Warming up WebKit framework…"

helpers.describe("webkit warm-up", function()
	helpers.it("loads one hidden page off screen, held five seconds, then deleted", function()
		with_builder({}, function(Builder, record)
			helpers.assert_eq(Builder.warmup_webkit(), true)
			helpers.assert_eq(record.asked, { { x = -10, y = -10, w = 1, h = 1 }, { developerExtrasEnabled = false } })
			helpers.assert_eq(record.views[1].calls, WARMED)
			helpers.assert_eq({ record.deferred[1].seconds, record.deferred[1].label },
				{ 5, "ui_builder.webkit_warmup" })
			helpers.assert_eq(record.logs, { STARTED, "success: WebKit warmup scheduled." })
			helpers.assert_eq(Builder.warmup_webkit(), true)
			helpers.assert_eq(#record.views, 1, "a second request reuses the pending one")
			helpers.assert_eq(record.debugs, { "ui_builder: WebKit warmup already pending; reusing exact session." })
			helpers.assert_eq(record.deferred[1].work(), true)
			helpers.assert_eq(record.views[1].calls, WARMED_THEN_DELETED)
			helpers.assert_eq(record.deferred[1].work(), false, "a late second delivery owns nothing")
			helpers.assert_eq(Builder.warmup_webkit(), true)
			helpers.assert_eq(record.deferred[1].work(), false, "nor does it close the next one")
			helpers.assert_eq({ #record.views, record.views[2].calls }, { 2, WARMED })
			helpers.assert_eq(record.views[1].calls, WARMED_THEN_DELETED)
		end)
	end)

	helpers.it("goes on when the page or the hiding is refused", function()
		with_builder({ new = function(record)
			local view = record.new_view()
			view.refuse = function(method) if method ~= "delete" then error("refused", 0) end end
			return view
		end }, function(Builder, record)
			helpers.assert_eq(Builder.warmup_webkit(), true)
			helpers.assert_eq(record.views[1].calls, WARMED)
			helpers.assert_eq(#record.deferred, 1)
		end)
	end)

	helpers.it("reports a window it could not create", function()
		for _, case in ipairs({ { function() return nil end, "false" }, { function() error("no WebKit", 0) end, "no WebKit" } }) do
			with_builder({ new = case[1] }, function(Builder, record)
				helpers.assert_eq(Builder.warmup_webkit(), false)
				helpers.assert_eq(#record.deferred, 0)
				helpers.assert_eq({ record.logs[1], record.logs[2]:gsub("%.$", ""), #record.logs },
					{ STARTED, "warn: WebKit warmup failed: " .. case[2], 2 })
				record.ports.new = nil
				helpers.assert_eq(Builder.warmup_webkit(), true, "nothing is left behind")
			end)
		end
	end)
end)

helpers.describe("webkit warm-up without a release", function()
	helpers.it("deletes the window at once when nothing would release it later", function()
		for _, defer in ipairs({ function() return false end, function() return 1 end,
			function() error("no timer", 0) end }) do
			with_builder({ defer = defer }, function(Builder, record)
				helpers.assert_eq(Builder.warmup_webkit(), false)
				helpers.assert_eq(record.views[1].calls, WARMED_THEN_DELETED)
				local reason = pcall(defer) and "false." or "no timer"
				helpers.assert_eq(record.logs, { STARTED, "warn: WebKit warmup failed: " .. reason })
				record.ports.defer = nil
				helpers.assert_eq(Builder.warmup_webkit(), true)
				helpers.assert_eq(#record.views, 2)
			end)
		end
	end)

	helpers.it("deletes the window once when its release ran before the timer was refused", function()
		local builder_record
		with_builder({ defer = function() builder_record.deferred[1].work(); return false end }, function(Builder, record)
			builder_record = record
			helpers.assert_eq(Builder.warmup_webkit(), false)
			helpers.assert_eq(record.views[1].calls, WARMED_THEN_DELETED)
			helpers.assert_eq(record.logs, { STARTED, "warn: WebKit warmup failed: false." })
		end)
	end)

	helpers.it("keeps a window that refuses its deletion, and creates none before it is gone", function()
		for _, case in ipairs({ "timer", "refused timer", "raising timer" }) do
			local refuse = true
			with_builder({ new = function(record)
				local view = record.new_view()
				view.refuse = function(method) if method == "delete" and refuse then error("native", 0) end end
				return view
			end, defer = case ~= "timer" and function()
				if case == "raising timer" then error("no timer", 0) end
				return false
			end or nil }, function(Builder, record)
				Builder.warmup_webkit()
				if case == "timer" then helpers.assert_eq(record.deferred[1].work(), false) end
				helpers.assert_contains(table.concat(record.logs, "\n"),
					"error: WebKit warmup cleanup did not commit; exact WebView retained: native")
				helpers.assert_eq(Builder.warmup_webkit(), false)
				helpers.assert_eq(#record.views, 1)
				refuse = false
				helpers.assert_eq(Builder.warmup_webkit(), true, "this request only settles the debt")
				helpers.assert_eq(#record.views, 1)
				helpers.assert_eq(#record.views[1].calls, 5)
				record.ports.defer = nil
				helpers.assert_eq(Builder.warmup_webkit(), true)
				helpers.assert_eq(#record.views, 2)
			end)
		end
	end)
end)

helpers.describe("webkit warm-up deletion refusals", function()
	helpers.it("refuses a request made from inside the deletion", function()
		local nested
		with_builder({ new = function(record)
			local view = record.new_view()
			view.refuse = function(method) if method == "delete" then nested = record.builder.warmup_webkit() end end
			return view
		end }, function(Builder, record)
			record.builder = Builder
			Builder.warmup_webkit()
			helpers.assert_eq(record.deferred[1].work(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(record.logs[3],
				"warn: WebKit warmup cleanup re-entry refused; exact owner retained.")
			helpers.assert_eq({ #record.views, #record.views[1].calls }, { 1, 3 })
			Builder.warmup_webkit()
			helpers.assert_eq(#record.views, 2)
		end)
	end)

	helpers.it("reports an object it cannot delete", function()
		for _, case in ipairs({
			{ function() return "webview" end, "error: WebKit warmup cleanup refused; exact WebView is invalid." },
			{ function() return io.stdout end,
				"error: WebKit warmup cleanup refused; exact WebView has no delete method." },
			{ function() return {} end, "error: WebKit warmup cleanup refused; exact WebView has no delete method." },
			{ function() return { delete = true } end,
				"error: WebKit warmup cleanup refused; exact WebView has no delete method." },
		}) do
			with_builder({ new = case[1] }, function(Builder, record)
				helpers.assert_eq(Builder.warmup_webkit(), true)
				helpers.assert_eq(record.deferred[1].work(), false)
				helpers.assert_eq({ #record.logs, record.logs[3] }, { 3, case[2] })
			end)
		end
	end)
end)





-- ================================
-- ================================
-- ======= 2/ External URLs =======
-- ================================
-- ================================

helpers.describe("external addresses", function()
	helpers.it("opens an absolute web address and nothing else", function()
		local cases = {
			{ "http://a", true }, { "https://a.b/c?d=e#f", true }, { "HTTPS://A", true }, { "HtTp://a/é", true },
			{ nil, false }, { 5, false }, { "", false }, { "https://", false }, { "a.b/c", false },
			{ "ftp://a", false }, { "file:///etc/passwd", false }, { "javascript:alert(1)", false },
			{ "xhttp://a", false }, { "httpx://a", false }, { "1http://a", false }, { " https://a", false },
			{ "https://a b", false }, { "https://a\n", false }, { "https://a\0", false },
			{ "https:///a", false }, { "https://?a", false }, { "https://#a", false },
		}
		for index = 1, #cases do
			local url, opens = cases[index][1], cases[index][2]
			with_builder({}, function(Builder, record)
				helpers.assert_eq(Builder.open_http_url(url), opens, "address " .. index)
				helpers.assert_eq(record.urls, opens and { url } or {})
				helpers.assert_eq(record.logs, opens and {}
					or { "warn: Refusing external URL: only absolute HTTP and HTTPS URLs are allowed." })
			end)
		end
	end)

	helpers.it("answers what the system did with it", function()
		for _, case in ipairs({ { function() return nil end, true }, { function() return false end, false },
			{ function() error("no handler", 0) end, false } }) do
			with_builder({ open_url = case[1] }, function(Builder, record)
				helpers.assert_eq(Builder.open_http_url("https://a"), case[2])
				helpers.assert_eq(record.logs,
					case[2] and {} or { "error: Failed to open a validated external HTTP URL." })
			end)
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 3/ Geometry =======
-- ===========================
-- ===========================

helpers.describe("window geometry", function()
	local APPS = '{"apps":{"full":{"width":900,"height":700,"min_width":400,"min_height":300,"maximized":true},'
		.. '"bare":{"width":500,"height":400,"maximized":"yes"},"no_width":{"height":4},"no_height":{"width":5},"text":"x"}}'

	helpers.it("reads each window's size once from the shared manifest", function()
		with_builder({ manifest = APPS }, function(Builder, record)
			helpers.assert_eq(Builder.get_app_geometry("full"),
				{ width = 900, height = 700, min_width = 400, min_height = 300, maximized = true })
			helpers.assert_eq(Builder.get_app_geometry("bare"),
				{ width = 500, height = 400, min_width = 500, min_height = 400, maximized = false })
			helpers.assert_eq({ record.logs, record.debugs }, { {},
				{ "ui_builder: Geometry for 'full': 900x700.", "ui_builder: Geometry for 'bare': 500x400." } })
			for _, id in ipairs({ "no_width", "no_height", "text", "absent" }) do
				helpers.assert_eq(Builder.get_app_geometry(id), nil)
				helpers.assert_eq(table.remove(record.logs),
					"error: No geometry for app id '" .. id .. "' in apps.manifest.json.")
			end
			helpers.assert_eq(record.reads, 1)
		end)
	end)

	helpers.it("answers nothing for a manifest it cannot read, and reads it again later", function()
		local unreadable = "error: Cannot open apps.manifest.json at '" .. MANIFEST .. "'."
		local invalid = "error: Failed to parse apps.manifest.json."
		for _, case in ipairs({ { nil, unreadable }, { "raise", unreadable }, { "{", invalid }, { "5", invalid },
			{ '{"apps":5}', invalid }, { "{}", invalid } }) do
			with_builder({ manifest = case[1] }, function(Builder, record)
				helpers.assert_eq(Builder.get_app_geometry("full"), nil)
				helpers.assert_eq(record.logs, { case[2] })
				record.ports.manifest = APPS
				helpers.assert_eq(Builder.get_app_geometry("full").width, 900)
			end)
		end
		with_builder({ no_shared = true }, function(Builder, record)
			helpers.assert_eq(Builder.get_app_geometry("full"), nil)
			helpers.assert_eq(record.logs, { "error: Cannot open apps.manifest.json at ''." })
		end)
	end)

	local function screen(x, y, w, h) return { frame = function() return { x = x, y = y, w = w, h = h, extra = 1 } end } end

	helpers.it("centres a window on the visible frame and never makes it larger", function()
		local cases = {
			{ screen(0, 25, 1000, 800), 400, 300, { x = 300, y = 275, w = 400, h = 300 } },
			{ screen(-1000, 10, 1000, 801), 301, 200, { x = -651, y = 310, w = 301, h = 200 } },
			{ screen(5, 25, 1000, 800), 1200, 300, { x = 5, y = 275, w = 1000, h = 300 } },
			{ screen(5, 25, 1000, 800), 400, 900, { x = 305, y = 25, w = 400, h = 800 } },
			{ nil, 920, 480, { x = 500, y = 300, w = 920, h = 480 } },
			{ { frame = true }, 5000, 5000, { x = 0, y = 0, w = 1920, h = 1080 } },
		}
		for index = 1, #cases do
			local case = cases[index]
			with_builder({ screen = case[1] }, function(Builder)
				helpers.assert_eq(Builder.get_centered_frame(case[2], case[3]), case[4], "case " .. index)
				helpers.assert_eq(Builder.get_app_frame({ width = case[2], height = case[3], maximized = false }), case[4])
			end)
		end
	end)

	helpers.it("gives a maximized window the whole visible frame, centred when it is unknown", function()
		local geometry = { width = 920, height = 480, maximized = true }
		with_builder({ screen = screen(-7, 25, 1000, 800) }, function(Builder)
			helpers.assert_eq(Builder.get_app_frame(geometry), { x = -7, y = 25, w = 1000, h = 800 })
		end)
		for _, unknown in ipairs({ false, { frame = true } }) do
			with_builder({ screen = unknown or nil }, function(Builder)
				helpers.assert_eq(Builder.get_app_frame(geometry), { x = 500, y = 300, w = 920, h = 480 })
			end)
		end
		with_builder({ screen = { frame = function(self) self.asked = (self.asked or 0) + 1
			if self.asked == 1 then return nil end
			return { x = 0, y = 0, w = 1000, h = 800 } end } }, function(Builder)
			helpers.assert_eq(Builder.get_app_frame(geometry), { x = 40, y = 160, w = 920, h = 480 })
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Chrome and Title =======
-- ===================================
-- ===================================

helpers.describe("window chrome steps", function()
	--- Applies the steps on a recording window.
	local function applied(Builder, options)
		local calls, names = {}, {}
		local view = {}
		for _, method in ipairs({ "windowStyle", "shadow", "level" }) do
			view[method] = function(self, value) helpers.assert_true(rawequal(self, view)); calls[#calls + 1] = { method, value } end
		end
		for _, step in ipairs(Builder.window_chrome_steps(view, options)) do names[#names + 1] = step.name; step.apply() end
		return calls, names, view.held
	end

	helpers.it("gives style, shadow, level then first paint, in that order", function()
		local cases = {
			{ nil, nil, 224, 0 }, { {}, {}, 19, 0 }, { {}, { style_masks = 9 }, 9, 0 },
			{ nil, { chrome = "permission_dialog" }, 224, 3 },
		}
		for index = 1, #cases do
			local case = cases[index]
			with_builder({ masks = case[1] }, function(Builder)
				local calls, names, held = applied(Builder, case[2])
				helpers.assert_eq(calls, { { "windowStyle", case[3] }, { "shadow", true }, { "level", case[4] } }, "case " .. index)
				helpers.assert_eq({ names, held }, { { "windowStyle", "shadow", "level", "firstPaint" }, true })
			end)
		end
	end)

	helpers.it("refuses a level, an unknown chrome and an unavailable level at the caller", function()
		for _, case in ipairs({
			{ { level = 0 }, nil, "window_chrome_steps: windows take no level; they are focused, never kept on top" },
			{ { chrome = "palette" }, nil, "window_chrome_steps: unknown chrome 'palette'" },
			{ {}, { floating = 3 }, "window_chrome_steps: the window level is unavailable" },
			{ { chrome = "permission_dialog" }, { normal = 0 }, "window_chrome_steps: the window level is unavailable" },
		}) do
			with_builder({ levels = case[2] }, function(Builder)
				helpers.assert_eq(refusal(function()
					local steps = Builder.window_chrome_steps({}, case[1])
					return steps
				end), case[3])
			end)
		end
	end)
end)

helpers.describe("window titles and focus state", function()
	helpers.it("retitles an open window with the branded title", function()
		with_builder({}, function(Builder, record)
			local title
			local view = { windowTitle = function(_, value) title = value end }
			helpers.assert_eq(Builder.window_title("Setup"), Ports.BRAND .. "Setup")
			helpers.assert_eq(Builder.set_window_title(view, "Setup"), true)
			helpers.assert_eq(title, Ports.BRAND .. "Setup")
			helpers.assert_eq({ Builder.set_window_title(nil, "Setup"), Builder.set_window_title({}, "Setup") }, { false, false })
			helpers.assert_eq(record.logs, {})
			view.windowTitle = function() error("deleted", 0) end
			helpers.assert_eq(Builder.set_window_title(view, "Setup"), false)
			helpers.assert_eq(record.logs, { "error: Webview retitle failed: deleted." })
		end)
	end)

	helpers.it("reads only an explicit true as focused", function()
		for _, case in ipairs({ { function() return true end, true }, { function() return false end, false },
			{ function() return 1 end, false }, { function() error(true, 0) end, false } }) do
			with_builder({ focused = case[1] }, function(Builder, record)
				local view = {}
				helpers.assert_eq(Builder.is_window_focused(view), case[2])
				helpers.assert_true(rawequal(record.asked, view))
			end)
		end
		with_builder({ focused = function() return true end }, function(Builder)
			helpers.assert_eq(Builder.is_window_focused(nil), false)
		end)
	end)

	helpers.it("knows whether it can create a window, whatever the host lacks", function()
		with_builder({}, function(Builder)
			helpers.assert_eq(Builder.can_create_webview(), true)
			hs.webview.new = true
			helpers.assert_eq(Builder.can_create_webview(), false)
			for _, webview in ipairs({ "webview", false }) do
				hs.webview = webview or nil
				helpers.assert_eq(Builder.can_create_webview(), false)
			end
		end)
		with_builder({}, function()
			local native = _G.hs
			_G.hs = nil
			local ok, available = pcall(helpers.with_fresh_modules, { "core.ui.ui.builder" }, function()
				return require("core.ui.ui.builder").can_create_webview()
			end)
			_G.hs = native
			helpers.assert_eq({ ok, available }, { true, false }, "without Hammerspoon")
		end)
	end)
end)

return true
