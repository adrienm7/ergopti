--- tests/unit/core/ui/webview/test_page_building.lua

--- ==============================================================================
--- MODULE: One Page Built From Its Shared Files
--- DESCRIPTION:
--- A window loads one self-contained document: the page's local scripts and
--- styles inline, its strings, its locale and its policy in the head. Built
--- here from small pages in a temporary folder, so each spelling of a tag and
--- each missing file is seen alone, through the shipped file reader.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")
local CommonFolder = require("core.fs.engine.common_folder")

local HOST = "core.ui.ui.webkit_host"
local LOGGER = "core.logger.engine.shim"

--- Writes files under a new folder, runs a check, removes them.
--- @param files table Relative path -> content.
--- @param check function(root)
local function with_files(files, check)
	local root = assert(luv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/ergopti-page-XXXXXX"))
	local folders, written = {}, {}
	for name, content in pairs(files) do
		local path = root
		for folder in name:gmatch("([^/]+)/") do
			path = path .. "/" .. folder
			if not folders[path] then
				folders[path], folders[#folders + 1] = true, path
				assert(luv.fs_mkdir(path, 448))
			end
		end
		local handle = assert(io.open(root .. "/" .. name, "wb"))
		handle:write(content)
		handle:close()
		written[#written + 1] = root .. "/" .. name
	end
	local ok, failure = pcall(check, root)
	for _, path in ipairs(written) do assert(luv.fs_unlink(path)) end
	table.sort(folders, function(a, b) return #a > #b end)
	for _, path in ipairs(folders) do assert(luv.fs_rmdir(path)) end
	assert(luv.fs_rmdir(root))
	if not ok then error(failure, 0) end
end

--- Loads a private builder whose errors are recorded.
--- @param check function(host, errors)
local function with_host(check)
	local restore = helpers.keep_loaded({ LOGGER, HOST })
	local errors = {}
	local logger = helpers.make_logger_stub()
	logger.error = function(source, format, ...)
		assert(source == HOST, "the log names its module")
		errors[#errors + 1] = string.format(format, ...)
	end
	package.loaded[LOGGER], package.loaded[HOST] = logger, nil
	local ok, failure = pcall(function() check(require(HOST), errors) end)
	restore()
	if not ok then error(failure, 0) end
end

--- Builds one page from its body and the assets beside it.
--- @param body string
--- @param assets table|nil
--- @return string html
--- @return string[] errors
local function build(body, assets)
	local files, html, reported = { ["index.html"] = body }, nil, nil
	for name, content in pairs(assets or {}) do files[name] = content end
	with_files(files, function(root)
		with_host(function(host, errors) html, reported = host.build_injected_html(root), errors end)
	end)
	return html, reported
end

local REFUSED = "<html><body><h1>Build error: required local asset unavailable</h1></body></html>"

helpers.describe("the assets of a page (Linux)", function()

	helpers.it("are inlined however their tag is written, in their place", function()
		local assets = { ["a.css"] = "b{}", ["a.js"] = "f()" }
		local cases = {
			{ '<link rel="stylesheet" href="a.css">', "<style>b{}</style>" },
			{ "<link REL='StyleSheet' href='a.css' />", "<style>b{}</style>" },
			{ '<link href="a.css" rel=stylesheet>', "<style>b{}</style>" },
			{ '<link rel = "stylesheet" href = "a.css?v=3">', "<style>b{}</style>" },
			{ '<link rel="stylesheet" href="a.css#top">', "<style>b{}</style>" },
			{ '<link rel="icon" href="a.png">', '<link rel="icon" href="a.png">' },
			{ '<link href="a.css">', '<link href="a.css">' },
			{ '<script src="a.js"></script>', "<script>f()</script>" },
			{ "<script defer SRC = 'a.js?v=3' ></script>", "<script>f()</script>" },
			{ "<script></script>", "<script></script>" },
			{ '<script type="module"></script>', '<script type="module"></script>' },
			{ '<script>g("src")</script>', '<script>g("src")</script>' },
		}
		for _, case in ipairs(cases) do
			local html, errors = build("<p>" .. case[1] .. "</p>", assets)
			helpers.assert_eq(html, "<p>" .. case[2] .. "</p>", case[1])
			helpers.assert_eq(errors, {}, case[1])
		end
		local html = build('<script src="a.js"></script><i/><link rel="stylesheet" href="a.css">', { ["a.js"] = "%1", ["a.css"] = "%0" })
		helpers.assert_eq(html, "<script>%1</script><i/><style>%0</style>", "an asset's own signs are kept")
	end)

	helpers.it("that are remote, absent, empty or unnamed refuse the whole page, by name", function()
		local cases = {
			{ '<script src="https://x.test/a.js"></script>', "Script 'https://x.test/a.js' is remote or unreadable" },
			{ '<script src=" http://x.test/a.js"></script>', "Script ' http://x.test/a.js' is remote or unreadable" },
			{ '<script src="//x.test/a.js"></script>', "Script '//x.test/a.js' is remote or unreadable" },
			{ '<script src="gone.js"></script>', "Script 'gone.js' is remote or unreadable" },
			{ '<script src="empty.js"></script>', "Script 'empty.js' is remote or unreadable" },
			{ '<link rel="stylesheet" href="https://x.test/a.css">', "Stylesheet 'https://x.test/a.css' is remote or unreadable" },
			{ '<link rel="stylesheet" href="//x.test/a.css">', "Stylesheet '//x.test/a.css' is remote or unreadable" },
			{ '<link rel="stylesheet" href="gone.css">', "Stylesheet 'gone.css' is remote or unreadable" },
			{ '<link rel="stylesheet" >', "Stylesheet 'rel=\"stylesheet\"' is remote or unreadable" },
		}
		for _, case in ipairs(cases) do
			local html, errors = build("<p>" .. case[1] .. "</p>", { ["empty.js"] = "", ["a.css"] = "b{}" })
			helpers.assert_eq(html, REFUSED, case[1])
			helpers.assert_eq(errors, { case[2] }, case[1])
		end
	end)

	helpers.it("never reach for a file of a remote address", function()
		-- A folder named like the address holds a readable file: only the address decides
		local html = build('<script src="//x.test/a.js"></script><link rel="stylesheet" href="https://x.test/a.css">',
			{ ["x.test/a.js"] = "f()", ["https:/x.test/a.css"] = "b{}" })
		helpers.assert_eq(html, REFUSED)
		html = build('<script src="https://x.test/a.js"></script>', { ["https:/x.test/a.js"] = "f()" })
		helpers.assert_eq(html, REFUSED)
		html = build('<link rel="stylesheet" href="https://x.test/a.css">', { ["https:/x.test/a.css"] = "b{}" })
		helpers.assert_eq(html, REFUSED)
	end)

	helpers.it("belong to a page that exists", function()
		with_host(function(host)
			for _, folder in ipairs({ "", 3 }) do
				helpers.assert_eq(host.build_injected_html(folder), "<html><body><h1>Build error: assets_dir empty</h1></body></html>")
			end
			helpers.assert_eq(host.build_injected_html(nil), "<html><body><h1>Build error: assets_dir empty</h1></body></html>")
			with_files({ ["other.html"] = "<p>other</p>", ["empty.html"] = "" }, function(root)
				helpers.assert_eq(host.build_injected_html(root, "other.html"), "<p>other</p>")
				helpers.assert_eq(host.build_injected_html(root), "<html><body><h1>Build error: index.html not found</h1></body></html>")
				helpers.assert_eq(host.build_injected_html(root, "empty.html"),
					"<html><body><h1>Build error: empty.html not found</h1></body></html>")
			end)
		end)
	end)

end)

helpers.describe("the folders a page comes from (Linux)", function()

	helpers.it("are found beside the driver, or one level above", function()
		local cases = {
			{ "app/linux", "app/_shared", "/../_shared" }, { "app/src/linux", "app/_shared", "/../../_shared" },
		}
		for _, case in ipairs(cases) do
			with_files({ [case[1] .. "/main.lua"] = "x", [case[2] .. "/ui/host_bridge.js"] = "x", [case[2] .. "/ui/page/index.html"] = "x",
				[case[2] .. "/core/i18n/data/locales/fr.json"] = "{}" }, function(root)
				with_host(function(host)
					local driver = root .. "/" .. case[1]
					local ui = host.resolve_ui_root(driver)
					helpers.assert_eq(ui, driver .. case[3] .. "/ui")
					helpers.assert_eq(host.resolve_locales_dir(driver), driver .. case[3] .. "/core/i18n/data/locales")
					helpers.assert_eq(host.resolve_app_dir(ui, "page"), ui .. "/page")
					for _, bad in ipairs({ { ui, "gone" }, { ui, "" }, { ui, 3 }, { "", "page" }, { 3, "page" } }) do
						helpers.assert_eq(host.resolve_app_dir(bad[1], bad[2]), "")
					end
					helpers.assert_eq(host.resolve_app_dir(nil, "page"), "")
					helpers.assert_eq(host.resolve_app_dir(ui, nil), "")
				end)
			end)
		end
	end)

	helpers.it("are not guessed when their files are missing", function()
		with_files({ ["linux/main.lua"] = "x", ["_shared/ui/other.js"] = "x", ["_shared/core/i18n/data/locales/en.json"] = "{}" },
			function(root)
				with_host(function(host)
					helpers.assert_eq(host.resolve_ui_root(root .. "/linux"), "")
					helpers.assert_eq(host.resolve_locales_dir(root .. "/linux"), "")
				end)
			end)
	end)

	helpers.it("are looked for from the working folder without a driver, each file closed again", function()
		with_host(function(host)
			local Reader = require("core.fs.engine.regular_file_reader")
			local original = Reader.open_source
			local asked, closed = {}, 0
			local answer = function() return nil end
			Reader.open_source = function(path) asked[#asked + 1] = path; return answer() end
			local ok, failure = pcall(function()
				helpers.assert_eq(host.resolve_ui_root(nil), "")
				helpers.assert_eq(host.resolve_locales_dir(nil), "")
				-- Each file is looked for under each name the tree has, one level up, then two.
				local names, places = { CommonFolder.CHECKOUT }, {}
				if CommonFolder.PACKAGE ~= CommonFolder.CHECKOUT then names[2] = CommonFolder.PACKAGE end
				for _, file in ipairs({ "/ui/host_bridge.js", "/core/i18n/data/locales/fr.json" }) do
					for _, above in ipairs({ "./../", "./../../" }) do
						for _, name in ipairs(names) do places[#places + 1] = above .. name .. file end
					end
				end
				helpers.assert_eq(asked, places)
				local tries = #places / 2
				local streams = {
					{ function() error("unreadable") end, "", 0 },
					{ function() return { close = function() closed = closed + 1; error("lost") end } end, "", tries },
					{ function() return { close = function() closed = closed + 1; return "maybe" end } end, "", tries },
					{ function() return { close = function() closed = closed + 1; return true end } end, "./../_shared/ui", 1 },
				}
				for index, stream in ipairs(streams) do
					answer, closed = stream[1], 0
					helpers.assert_eq({ host.resolve_ui_root(nil), closed }, { stream[2], stream[3] }, "stream " .. index)
				end
			end)
			Reader.open_source = original
			if not ok then error(failure, 0) end
		end)
	end)

end)

helpers.describe("the head of a page (Linux)", function()

	helpers.it("names the locale and where its files are, as inert text", function()
		with_host(function(host)
			local cases = {
				{ "/a b/loc", "en", "file:///a%20b/loc/", "en" }, { "/loc/", "en", "file:///loc/", "en" }, { "loc", "en", "file:///loc/", "en" },
				{ "", "en", "", "en" }, { nil, nil, "", "fr" }, { "/a<b", "</script>", "file:///a%3Cb/", "\\u003c/script>" },
			}
			for _, case in ipairs(cases) do
				local script = host.build_i18n_boot_script(case[1], case[2], nil):gsub("\\/", "/")
				helpers.assert_eq(script, '<script>window.__i18n_base="' .. case[3] .. '";window._i18n_locale="' .. case[4] .. '";</script>')
			end
			helpers.assert_eq(host.build_i18n_boot_script("", "en", { a = "b" }),
				'<script>window.__i18n_base="";window._i18n_locale="en";window._i18n_strings={"a":"b"};</script>')
		end)
	end)

	helpers.it("goes without strings it cannot write, and says so", function()
		with_host(function(host, errors)
			helpers.assert_eq(host.build_i18n_boot_script("", "en", {}),
				'<script>window.__i18n_base="";window._i18n_locale="en";</script>')
			helpers.assert_eq(#errors, 1)
		end)
	end)

	helpers.it("takes the script once, first, and only as text", function()
		with_host(function(host)
			helpers.assert_eq((host.inject_i18n_boot('<head a="b"><p/><head>', "%1")), '<head a="b">%1<p/><head>')
			helpers.assert_eq(host.inject_i18n_boot("<head>", nil), "<head>")
			helpers.assert_eq(host.inject_i18n_boot(3, "x"), 3)
			helpers.assert_eq(host.inject_i18n_boot(nil, "x"), "")
		end)
	end)

	helpers.it("carries a policy, with a fresh nonce for the versions page only", function()
		with_host(function(host, errors)
			local made = 0
			host.native_nonce = function() made = made + 1; return "bm9uY2U=" end
			local plain = host.inject_no_remote_csp("<head><script>f()</script>", "ergotype")
			helpers.assert_true(plain:find("script-src 'unsafe-inline'", 1, true) ~= nil)
			helpers.assert_eq(made, 0)
			local versions = host.inject_no_remote_csp("<head><script>f()</script>", "changelog")
			helpers.assert_true(versions:find("script-src 'nonce-bm9uY2U='", 1, true) ~= nil)
			helpers.assert_true(versions:find('<script nonce="bm9uY2U=">', 1, true) ~= nil)
			helpers.assert_eq(host.inject_no_remote_csp(nil), "")
			helpers.assert_eq(host.inject_no_remote_csp(3), 3)
			helpers.assert_eq(#errors, 0)
			helpers.assert_eq(host.inject_no_remote_csp("<p/>", "ergotype"),
				"<html><body><h1>Build error: document policy unavailable</h1></body></html>")
			for index, nonce in ipairs({ false, "", 3 }) do
				host.native_nonce = function() return nonce or nil end
				helpers.assert_eq(host.inject_no_remote_csp("<head>", "changelog"),
					"<html><body><h1>Build error: CSP nonce unavailable</h1></body></html>")
				helpers.assert_eq(#errors, 1 + index)
			end
		end)
	end)

end)

helpers.describe("the whole document of a page (Linux)", function()

	helpers.it("holds the font, the capability and the strings, and its order is fixed", function()
		with_host(function(host)
			local html = host.build_app_html(helpers.driver_root(), "ergotype", nil, { a = "b" })
			local previous = 0
			for _, part in ipairs({ "<head", "Content-Security-Policy", '<script>window.__ergopti_host_capabilities={"document_bridge":true};</script>',
				"window.__ergopti_reading=", "window.__i18n_base=\"file:", "window._i18n_locale=\"fr\"", "window._i18n_strings={\"a\":\"b\"}" }) do
				local at = html:find(part, 1, true)
				helpers.assert_true(at ~= nil and at > previous, part)
				previous = at
			end
			local _, capabilities = html:gsub("window%.__ergopti_host_capabilities=", "")
			helpers.assert_eq(capabilities, 1)
			local _, readings = html:gsub("<script>window%.__ergopti_reading=", "")
			helpers.assert_eq(readings, 1)
		end)
	end)

	helpers.it("falls back to the default font, keeping the spacing, when the chosen one is unreadable", function()
		local NAME = "core.ui.engine.webview.reading_preferences"
		local restore = helpers.keep_loaded({ NAME })
		package.loaded[NAME] = nil
		local Reading = require(NAME)
		local Reader = require("core.fs.engine.regular_file_reader")
		local read = Reader.read_source
		local asked = {}
		Reading.current = function() return { font = "dyslexic", spacing = "wide" } end
		Reader.read_source = function(path)
			if path:find("/fonts/", 1, true) then asked[#asked + 1] = path; return nil end
			return read(path)
		end
		local ok, failure = pcall(with_host, function(host, errors)
			local html = host.build_app_html(helpers.driver_root(), "ergotype", "en")
			helpers.assert_true(html:find('window.__ergopti_reading={"spacing":"wide"};', 1, true) ~= nil)
			helpers.assert_nil(html:find("data:font/woff2", 1, true))
			helpers.assert_eq(#errors, 1)
			helpers.assert_true(asked[1]:match("/_shared/ui/fonts/opendyslexic/font%.css$") ~= nil, tostring(asked[1]))
			-- Readable again: the chosen font comes inline
			Reader.read_source = read
			html = host.build_app_html(helpers.driver_root(), "ergotype", "en")
			helpers.assert_true(html:find("data:font/woff2", 1, true) ~= nil)
			helpers.assert_eq(#errors, 1)
		end)
		Reader.read_source = read
		restore()
		if not ok then error(failure, 0) end
	end)

	helpers.it("is an explanation when the page or the shared folder is absent", function()
		with_host(function(host)
			helpers.assert_eq(host.build_app_html("/nonexistent", "ergotype", "fr"),
				"<html><body><h1>Error: _shared/ui/ not found</h1></body></html>")
			helpers.assert_eq(host.build_app_html(helpers.driver_root(), "gone", "fr"),
				"<html><body><h1>Error: app 'gone' not found</h1></body></html>")
		end)
	end)

end)

helpers.describe("the host's own nonce and page channels (Linux)", function()

	helpers.it("a nonce is 18 bytes of the system's entropy, or nothing", function()
		with_host(function(host)
			local first, second = host.native_nonce(), host.native_nonce()
			helpers.assert_true(first:match("^[%w+/]+$") ~= nil and #first == 24, first)
			helpers.assert_true(first ~= second)
			local bytes, closed = string.rep("\1", 18), 0
			--- A stream with one behaviour changed.
			local function stream(change)
				local handle = {
					read = function(_, count) return count == 18 and bytes or "" end,
					close = function() closed = closed + 1; return true end,
				}
				for key, value in pairs(change or {}) do handle[key] = value end
				return handle
			end
			local cases = {
				{ "whole", function() return stream() end, "AQEBAQEBAQEBAQEBAQEBAQEB" },
				{ "no device", function() return nil end }, { "refused", function() error("denied") end },
				{ "short", function() return stream({ read = function() return bytes:sub(2) end }) end },
				{ "long", function() return stream({ read = function() return bytes .. "\1" end }) end },
				{ "nothing read", function() return stream({ read = function() return nil end }) end },
				{ "unreadable", function() return stream({ read = function() error("io") end }) end },
				{ "close refused", function() return stream({ close = function() return nil end }) end },
				{ "close raised", function() return stream({ close = function() error("io") end }) end },
			}
			local original, asked = io.open, nil
			for _, case in ipairs(cases) do
				io.open = function(path, mode) asked = { path, mode }; return case[2]() end
				local ok, nonce = pcall(host.native_nonce)
				io.open = original
				helpers.assert_eq({ ok, nonce }, { true, case[3] }, case[1])
				helpers.assert_eq(asked, { "/dev/urandom", "rb" })
			end
			helpers.assert_eq(closed, 5, "a stream that opened is always closed")
		end)
	end)

end)

helpers.describe("the page builder without its helpers (Linux)", function()

	helpers.it("a nonce needs its codec", function()
		with_host(function(host)
			local NAME = "core.lifecycle.engine.compat.base64"
			local restore = helpers.keep_loaded({ NAME })
			for index, codec in ipairs({ {}, "codec", { encode = function() error("codec") end }, { encode = function() return 3 end },
				{ encode = function() return "short" end } }) do
				package.loaded[NAME] = codec
				local ok, nonce = pcall(host.native_nonce)
				restore()
				helpers.assert_eq({ ok, nonce }, { true, nil }, "codec " .. index)
			end
			package.loaded[NAME] = nil
			local preload = package.preload[NAME]
			package.preload[NAME] = function() error("absent") end
			local ok, nonce = pcall(host.native_nonce)
			package.preload[NAME] = preload
			restore()
			helpers.assert_eq({ ok, nonce }, { true, nil }, "no codec")
		end)
	end)

	helpers.it("each page owns one channel, and the list of them is sorted", function()
		with_host(function(host)
			local expected = {}
			for _, bridge in pairs(host.APP_BRIDGES) do expected[#expected + 1] = bridge end
			table.sort(expected)
			helpers.assert_eq(host.get_bridge_names(), expected)
			helpers.assert_eq(host.is_valid_bridge("hsPaths"), true)
			helpers.assert_eq(host.is_valid_bridge("paths_editor"), false)
		end)
	end)

	helpers.it("a page's folder needs both a root and a name", function()
		with_files({ ["index.html"] = "root", ["page/index.html"] = "page" }, function(root)
			with_host(function(host)
				helpers.assert_eq(host.resolve_app_dir(root, "page"), root .. "/page")
				helpers.assert_eq(host.resolve_app_dir(root, ""), "", "the root itself is no page")
				helpers.assert_eq(host.resolve_app_dir("", root:sub(2) .. "/page"), "", "nor is a path of the whole machine")
			end)
		end)
	end)

	helpers.it("builds pages without a logger", function()
		local restore = helpers.keep_loaded({ LOGGER, HOST })
		local preload = package.preload[LOGGER]
		for _, logger in ipairs({ "raise", "words" }) do
			package.loaded[LOGGER], package.loaded[HOST] = nil, nil
			package.preload[LOGGER] = function() if logger == "raise" then error("no logger") end return "words" end
			local ok, html = pcall(function() return require(HOST).inject_no_remote_csp("<p/>", "ergotype") end)
			package.preload[LOGGER] = preload
			restore()
			helpers.assert_eq({ ok, html }, { true, "<html><body><h1>Build error: document policy unavailable</h1></body></html>" }, logger)
		end
	end)

end)
