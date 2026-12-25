--- tests/unit/core/ui/window/builder/test_builder_page_assembly.lua

--- ==============================================================================
--- MODULE: Webview Page Assembly
--- DESCRIPTION:
--- The exact page a webview receives for a given folder: its strings and reading
--- choices right after <head>, its local assets inlined and its remote ones left
--- alone, and which later request reuses it. The files are virtual, so what is
--- read, how and how often is asserted too: a page served from a stale key shows
--- the previous language.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")

local OWNERS = { "core.ui.ui.builder", "core.ui.ui.webview_close_owner", "core.logger.engine.logger",
	"core.fs.engine.paths", "core.fs.engine.native_path", "core.ui.engine.webview.i18n_seed",
	"core.timing.engine.deferred_work", "core.ui.adapters.first_paint", "core.events.timer_scheduler",
	"core.fs.adapters.json_codec", "core.ui.adapters.own_window", "core.i18n.engine.i18n", "core.i18n.engine.locale",
	"core.ui.engine.webview.reading_preferences", "core.ui.ui.reading_views" }
local BASE = "/Shared/core/i18n/data/locales"





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- Loads the real builder over virtual files and recorded page sources.
--- @param given table { locales? = the locales folder (false for none), separators?, files? }
--- @param callback function Receives the builder and the editable record.
local function with_builder(given, callback)
	return helpers.with_fresh_modules(OWNERS, function()
		local record = { logs = {}, reads = {}, open_handles = 0, files = given.files or {}, locale = "de",
			reading = { font = "luciole", spacing = "wide" }, reading_key = "R", heads = {}, pushes = {} }
		local logger = Ports.logger({ "info", "warn", "error" }, function(level, owner, text)
			helpers.assert_eq(owner, "ui_builder")
			record.logs[#record.logs + 1] = level .. ": " .. text
		end)
		record.debugs = {}
		logger.debug = function(owner, format, ...)
			record.debugs[#record.debugs + 1] = owner .. ": " .. string.format(format, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.engine.paths"] = { shared = function(path)
			if path == "core/i18n/data/locales" and given.locales ~= nil then return given.locales or nil end
			return "/Shared/" .. path
		end }
		if given.separators then
			package.loaded["core.fs.engine.native_path"] = { separators = function() return given.separators end }
		end
		package.loaded["core.ui.engine.webview.i18n_seed"] = { statement = function(catalogue)
			if type(catalogue) ~= "table" then return nil, "not a catalogue" end
			return "seed(" .. catalogue[1] .. ")"
		end }
		package.loaded["core.timing.engine.deferred_work"] = { after = function() error("nothing is deferred") end }
		package.loaded["core.ui.adapters.first_paint"] = {}
		package.loaded["core.events.timer_scheduler"] = {}
		package.loaded["core.fs.adapters.json_codec"] = {}
		package.loaded["core.ui.adapters.own_window"] = {}
		package.loaded["core.i18n.engine.i18n"] = { get_locale = function() return record.locale end }
		package.loaded["core.i18n.engine.locale"] = { catalogue = function()
			if record.catalogue then return record.catalogue() end
			return { "strings-100%d" }
		end }
		package.loaded["core.ui.engine.webview.reading_preferences"] = {
			current = function() return record.reading end,
			cache_key = function(reading) helpers.assert_eq(reading, record.reading); return record.reading_key end,
			head_fragment = function(reading, fonts, read)
				record.heads[#record.heads + 1] = { reading, fonts, read("/Shared/ui/fonts/a.woff2") }
				if record.head then return record.head(reading) end
				return "<style>%1</style>"
			end,
			push_script = function(reading, fonts, read)
				record.pushes[#record.pushes + 1] = { reading, fonts, read("/Shared/ui/fonts/a.woff2") }
				if record.push then return record.push() end
				return "apply()"
			end,
		}
		package.loaded["core.ui.ui.reading_views"] = { push = function(script) record.pushed = script; return 3 end }
		local real_open = io.open
		io.open = function(path, mode)
			record.reads[#record.reads + 1] = mode .. " " .. path
			local content = record.files[path]
			if content == false then error("the native open raised", 0) end
			if content == nil then return nil, path .. ": no such file" end
			record.open_handles = record.open_handles + 1
			return {
				read = function(_, what) helpers.assert_eq(what, "*a"); return content end,
				close = function() record.open_handles = record.open_handles - 1 end,
			}
		end
		local ok, err = xpcall(function() callback(require("core.ui.ui.builder"), record) end, debug.traceback)
		io.open = real_open
		if not ok then error(err, 0) end
		helpers.assert_eq(record.open_handles, 0, "every opened file is closed")
	end)
end

--- The boot script of a page.
local function boot(locale, base, seed)
	return '<script>window.__i18n_base="' .. (base or "file://" .. BASE .. "/") .. '";window._i18n_locale="'
		.. (locale or "de") .. '";' .. (seed or "seed(strings-100%d)") .. "</script>"
end

local HEAD = boot() .. "<style>%1</style>"

--- Loads a one-line page and returns it without its reading fragment.
local function page_head(Builder)
	return Builder.build_injected_html("/App/"):match("^<head>(.-)<style>")
end





-- ============================
-- ============================
-- ======= 2/ The Page  =======
-- ============================
-- ============================

helpers.describe("page assembly head", function()
	helpers.it("puts the strings and the reading choices right after the first <head>", function()
		local files = { ["/App/index.html"] = '<html><head lang="x"><title>t</title></head><head></html>',
			["/Shared/ui/fonts/a.woff2"] = "font" }
		with_builder({ files = files }, function(Builder, record)
			local page = Builder.build_injected_html("/App/")
			helpers.assert_eq(page, '<html><head lang="x">' .. HEAD .. "<title>t</title></head><head></html>")
			helpers.assert_eq(record.heads, { { record.reading, "/Shared/ui/fonts", "font" } })
			helpers.assert_eq(record.reads, { "r /App/index.html", "rb /Shared/ui/fonts/a.woff2" })
			helpers.assert_eq(record.logs, { "info: Injected HTML assets built and memoised (" .. #page .. " bytes)." })
		end)
	end)

	helpers.it("answers a visible error page for a template it cannot read, and does not keep it", function()
		for _, content in ipairs({ "missing", false }) do
			local files = {}
			if content ~= "missing" then files["/App/other.html"] = content end
			with_builder({ files = files },
				function(Builder, record)
					helpers.assert_eq(Builder.build_injected_html("/App/", "other.html"),
						"<html><body><h1>Build error: other.html not found</h1></body></html>")
					helpers.assert_eq(record.logs, { "error: Failed to find HTML template: other.html." })
					record.files["/App/other.html"] = "<p>back</p>"
					helpers.assert_eq(Builder.build_injected_html("/App/", "other.html"), "<p>back</p>")
				end)
		end
	end)
end)

helpers.describe("page assembly fallbacks", function()
	helpers.it("falls back to French when the active language is unknown", function()
		with_builder({ files = { ["/App/index.html"] = "<head>" } }, function(Builder, record)
			record.locale = nil
			helpers.assert_eq(page_head(Builder), boot("fr"))
		end)
		with_builder({ files = { ["/App/index.html"] = "<head>" } }, function(Builder)
			local name = "core.i18n.engine.i18n"
			local preload = package.preload[name]
			package.loaded[name], package.preload[name] = nil, function() error("no strings", 0) end
			local ok, head = pcall(page_head, Builder)
			package.preload[name] = preload
			helpers.assert_eq({ ok, head }, { true, boot("fr") })
		end)
	end)

	helpers.it("builds the page without its strings, and says so, when they are unavailable", function()
		for _, case in ipairs({ { function() error("no catalogue", 0) end, "no catalogue" },
			{ function() return "text" end, "not a catalogue" } }) do
			with_builder({ files = { ["/App/index.html"] = "<head>" } }, function(Builder, record)
				record.catalogue = case[1]
				helpers.assert_eq(page_head(Builder), boot(nil, nil, ""))
				helpers.assert_eq(record.logs[1], "error: Page '/App/index.html' is built without its strings: " .. case[2] .. ".")
			end)
		end
	end)

	helpers.it("falls back to the default font, keeping the spacing, when the chosen one cannot be read", function()
		with_builder({ files = { ["/App/index.html"] = "<head>", ["/Shared/ui/fonts/a.woff2"] = false } },
			function(Builder, record)
				record.head = function(reading)
					if reading.font ~= "default" then return nil, "unreadable font" end
					return "<default>"
				end
				helpers.assert_eq(Builder.build_injected_html("/App/"), "<head>" .. boot() .. "<default>")
				helpers.assert_eq(record.heads, { { { font = "luciole", spacing = "wide" }, "/Shared/ui/fonts", nil },
					{ { font = "default", spacing = "wide" }, "/Shared/ui/fonts", nil } })
				helpers.assert_eq(record.logs[1],
					"error: Page 'index.html' is built in the default font: unreadable font.")
			end)
	end)

	helpers.it("addresses the locales folder as a file URL whatever bytes its path holds", function()
		local cases = {
			{ "/Shared/l", nil, "file:///Shared/l/" },
			{ '/My "App" 100%/l', nil, "file:///My%20%22App%22%20100%25/l/" },
			{ "/odd\\name/l", nil, "file:///odd%5Cname/l/" },
			{ "C:\\App\\l", "\\/", "file:///C:/App/l/" },
			{ false, nil, "file:///" },
		}
		for _, case in ipairs(cases) do
			with_builder({ locales = case[1], separators = case[2] or "/", files = { ["/App/index.html"] = "<head>" } },
				function(Builder) helpers.assert_eq(page_head(Builder), boot(nil, case[3])) end)
		end
	end)
end)

helpers.describe("page assembly assets", function()
	--- Builds a one-tag page and returns what the tag became.
	local function inlined(tag, files, check)
		files["/App/index.html"] = "a" .. tag .. "b" .. tag .. "c"
		with_builder({ files = files }, function(Builder, record)
			check(Builder.build_injected_html("/App/"):match("^a(.-)b.-c$"), record)
		end)
	end

	helpers.it("inlines every local stylesheet and script, query and fragment dropped", function()
		local cases = {
			{ '<link rel="stylesheet" href="a.css" />', "/App/a.css", "p{width:50%1}", "<style>p{width:50%1}</style>" },
			{ '<link  rel="stylesheet"  href="css/a.css?v=3#x"/>', "/App/css/a.css", "p{}", "<style>p{}</style>" },
			{ '<script src="a.js"></script>', "/App/a.js", "f('%1')", "<script>f('%1')</script>" },
			{ '<script defer src="js/a.js#x?v=3" async></script>', "/App/js/a.js", "f()", "<script>f()</script>" },
		}
		for _, case in ipairs(cases) do
			inlined(case[1], { [case[2]] = case[3] }, function(result, record)
				helpers.assert_eq(result, case[4])
				helpers.assert_eq({ record.reads[3], record.reads[4], #record.logs }, { "r " .. case[2], "r " .. case[2], 1 })
			end)
		end
	end)

	helpers.it("leaves remote assets to the network", function()
		for _, scheme in ipairs({ "http", "https" }) do
			local url = scheme .. "://cdn.example/a?v=1"
			inlined('<link rel="stylesheet" href="' .. url .. '"/>', {}, function(result, record)
				helpers.assert_eq(result, '<link rel="stylesheet" href="' .. url .. '" />')
				helpers.assert_eq(#record.reads, 2)
			end)
			inlined('<script defer src="' .. url .. '"></script>', {}, function(result, record)
				helpers.assert_eq(result, '<script src="' .. url .. '"></script>')
				helpers.assert_eq(#record.reads, 2)
			end)
		end
	end)

	helpers.it("drops an asset it cannot read, and names it", function()
		for _, content in ipairs({ "missing", "", false }) do
			local files = {}
			if content ~= "missing" then files["/App/a.css"], files["/App/a.js"] = content, content end
			inlined('<link rel="stylesheet" href="a.css?v=1" />', files, function(result, record)
				helpers.assert_eq(result, "")
				helpers.assert_eq(record.logs[1],
					"error: Stylesheet 'a.css?v=1' could not be read — the page loads unstyled.")
			end)
			inlined('<script src="a.js?v=1"></script>', files, function(result, record)
				helpers.assert_eq(result, "")
				helpers.assert_eq(record.logs[1], "error: Script 'a.js?v=1' could not be read — the page loads "
					.. "without it, so every function it defines will be undefined.")
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Reuse and Push =======
-- =================================
-- =================================

helpers.describe("page assembly reuse", function()
	helpers.it("reads a page once until its folder, name, language or reading choice changes, or it is cleared", function()
		local files = { ["/App/index.html"] = "<head>1", ["/App/b.html"] = "<head>2", ["/Other/index.html"] = "<head>3" }
		with_builder({ files = files }, function(Builder, record)
			local function build(...)
				local before = #record.reads
				local page = Builder.build_injected_html(...)
				return page:sub(-1), #record.reads > before
			end
			helpers.assert_eq({ build("/App/") }, { "1", true })
			files["/App/index.html"] = "<head>9"
			helpers.assert_eq({ build("/App/", "index.html") }, { "1", false })
			helpers.assert_eq(record.debugs, { "ui_builder: Building injected HTML assets…",
				"ui_builder: Injected HTML cache hit for 'index.html'." })
			helpers.assert_eq({ build("/App/", "b.html") }, { "2", true })
			helpers.assert_eq({ build("/Other/") }, { "3", true })
			record.locale = "it"
			helpers.assert_eq({ build("/App/") }, { "9", true })
			record.reading_key = "S"
			helpers.assert_eq({ build("/App/") }, { "9", true })
			helpers.assert_eq({ build("/App/") }, { "9", false })
			record.logs = {}
			Builder.clear_html_cache()
			helpers.assert_eq(record.logs, { "info: Injected HTML cache cleared." })
			helpers.assert_eq({ build("/App/") }, { "9", true })
		end)
	end)

	helpers.it("never serves one page for another whose names only join the same way", function()
		with_builder({ files = { ["/App/a"] = "<head>", ["/App/af"] = "<head>x" } }, function(Builder, record)
			record.locale = "fr"
			local first = Builder.build_injected_html("/App/", "a")
			record.locale = "r"
			helpers.assert_eq(Builder.build_injected_html("/App/", "af") ~= first, true)
			record.locale, record.reading_key = "p", "tx"
			local third = Builder.build_injected_html("/App/", "a")
			record.locale, record.reading_key = "pt", "x"
			helpers.assert_eq(Builder.build_injected_html("/App/", "a") ~= third, true)
		end)
	end)
end)

helpers.describe("reading choice push", function()
	helpers.it("hands the script to the open windows and answers how many took it", function()
		with_builder({ files = { ["/Shared/ui/fonts/a.woff2"] = "font" } }, function(Builder, record)
			local result = table.pack(Builder.push_reading_preferences())
			helpers.assert_eq({ result.n, result[1], result[2] }, { 2, 3, nil })
			helpers.assert_eq(record.pushed, "apply()")
			helpers.assert_eq(record.pushes, { { record.reading, "/Shared/ui/fonts", "font" } })
			helpers.assert_eq(record.logs, { "info: The reading choices reached 3 open window(s)." })
		end)
	end)

	helpers.it("pushes nothing when the font cannot be inlined, and says why", function()
		with_builder({}, function(Builder, record)
			record.push = function() return nil, "unreadable font" end
			helpers.assert_eq({ Builder.push_reading_preferences() }, { nil, "unreadable font" })
			helpers.assert_eq(record.pushed, nil)
			helpers.assert_eq(record.logs, { "error: The open windows keep their font: unreadable font." })
		end)
	end)
end)

return true
