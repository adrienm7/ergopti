--- tests/unit/platform/focus/windows/test_browser_url_worker.lua

--- ==============================================================================
--- MODULE: Browser Address Worker Tests
--- DESCRIPTION:
--- The one line the worker prints for a desktop: the address of the page the
--- active browser window shows, or why there is none, within the walk limits
--- its parent gives and without keeping an object of another application.
--- ==============================================================================

-- Only LuaJIT, which the driver runs on, has the native calls this file models.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local Desktop = require("tests.support.platform.focus_windows.accessible_desktop")

local ACTIVE, SHOWING, WEB = 1, 25, 95

--- A shown web page.
--- @param attributes table|nil Document attributes; nil for a page without a document interface.
--- @param states table|nil
--- @return table node
local function page(attributes, states)
	return { role = WEB, states = states or { SHOWING }, document = attributes }
end

--- A container of these nodes.
local function box(...) return { role = 1, children = { ... } } end

--- A window of these nodes, active unless said otherwise.
local function window(states, ...) return { role = 23, states = states, children = { ... } } end

--- An application of these windows.
local function application(name, ...) return { name = name, children = { ... } } end

--- Runs the worker over these applications and checks what it returned to the desktop.
local function printed(root, more)
	local desktop = more or {}
	desktop.root = root
	local result = Desktop.run_browser_worker(desktop)
	helpers.assert_eq({ result.status, result.errors }, { 0, "" }, "an answer is no failure")
	helpers.assert_eq(result.balance, {}, "every object, text and error is released once")
	return result.output
end

--- The line for one browser window holding these nodes.
local function line(...)
	return printed(box(application("Firefox", window({ ACTIVE }, ...))))
end

local HOME = { DocURL = "https://example.org/a" }

helpers.describe("browser address worker: the visible page", function()
	helpers.it("prints the address of the shown page, wherever it is in the window", function()
		helpers.assert_eq(line(page(HOME)), "URL:https://example.org/a\n")
		helpers.assert_eq(line(box(), box(box(), box(page(HOME)))), "URL:https://example.org/a\n")
	end)

	helpers.it("takes the first shown page and passes over a hidden tab", function()
		local other = { DocURL = "https://example.org/other" }
		helpers.assert_eq(line(page(other, {}), page(HOME), page(other)), "URL:https://example.org/a\n")
		helpers.assert_eq(line(page(other, { ACTIVE })), "NONE:no_document\n")
		local stateless = page(other)
		stateless.states = nil
		helpers.assert_eq(line(stateless), "NONE:no_document\n")
	end)

	helpers.it("prefers the document's address and falls back to its URI", function()
		helpers.assert_eq(line(page({ DocURL = "https://a/", URI = "https://b/" })), "URL:https://a/\n")
		helpers.assert_eq(line(page({ URI = "https://b/" })), "URL:https://b/\n")
		helpers.assert_eq(line(page({ DocURL = "", URI = "https://b/" })), "URL:https://b/\n")
		helpers.assert_eq(line(page({ failing = { DocURL = true }, URI = "https://b/" })), "URL:https://b/\n")
		for _, silent in ipairs({ {}, { DocURL = "", URI = "" }, { failing = { DocURL = true, URI = true } } }) do
			helpers.assert_eq(line(page(silent)), "NONE:no_document\n")
		end
		helpers.assert_eq(line(page(nil)), "NONE:no_document\n", "a page without a document interface")
	end)

	helpers.it("keeps the answer on one line", function()
		helpers.assert_eq(line(page({ DocURL = "https://a/\nURL:b\r\t/c" })), "URL:https://a/URL:b/c\n")
	end)
end)

helpers.describe("browser address worker: the active browser", function()
	helpers.it("knows the browsers by their accessible names", function()
		for _, name in ipairs({ "Firefox", "LibreWolf", "Floorp", "Waterfox", "Zen Browser", "Google Chrome", "Chromium",
			"Brave Browser", "Vivaldi", "Opera", "Microsoft Edge", "Epiphany", "Falkon" }) do
			helpers.assert_eq(printed(box(application(name, window({ ACTIVE }, page(HOME))))), "URL:https://example.org/a\n", name)
		end
	end)

	helpers.it("reads no other application, named or not", function()
		for _, name in ipairs({ "Text Editor", "", false }) do
			helpers.assert_eq(printed(box(application(name or nil, window({ ACTIVE }, page(HOME))))), "NONE:not_browser\n")
		end
	end)

	helpers.it("reads the active window only, the first one when several say so", function()
		local other = page({ DocURL = "https://example.org/other" })
		local editor = application("Editor", window({ ACTIVE }))
		helpers.assert_eq(printed(box(editor, application("Firefox", window({ SHOWING }, other), window({ ACTIVE }, page(HOME)),
			window({ ACTIVE }, other)))), "URL:https://example.org/a\n")
		helpers.assert_eq(printed(box(application("Opera", window({}, other)), application("Firefox", window({ ACTIVE }, page(HOME))),
			application("Vivaldi", window({ ACTIVE }, other)))), "URL:https://example.org/a\n", "a browser in the background is not read")
		helpers.assert_eq(printed(box(application("Opera", window({ ACTIVE })), application("Firefox", window({ ACTIVE }, page(HOME))))),
			"NONE:no_document\n", "the first active browser answers for itself")
		helpers.assert_eq(printed(box(application("Firefox", window({}, page(HOME))))), "NONE:not_browser\n")
		helpers.assert_eq(printed(box()), "NONE:not_browser\n")
	end)
end)

helpers.describe("browser address worker: objects that fail", function()
	helpers.it("passes over an object it cannot reach", function()
		local gone = { gone = true }
		helpers.assert_eq(line(gone, { failing = { reach = true } }, page(HOME)), "URL:https://example.org/a\n")
		local partly = page({ DocURL = "https://example.org/other" })
		partly.failing = { reach = "partly" }
		helpers.assert_eq(line(partly, page(HOME)), "URL:https://example.org/a\n", "an object that comes with an error is not used")
	end)

	helpers.it("passes over an object that cannot say what it is or holds", function()
		local roleless = page({ DocURL = "https://example.org/other" })
		roleless.failing = { role = true }
		for _, count in ipairs({ -1, 1 }) do
			local countless = box(page({ DocURL = "https://example.org/other" }))
			countless.failing = { count = count }
			helpers.assert_eq(line(roleless, countless, page(HOME)), "URL:https://example.org/a\n")
		end
	end)

	helpers.it("does not trust a name that comes with an error", function()
		local text = require("ffi").new("char[8]", "Firefox")
		for _, name in ipairs({ text, false }) do
			local nameless = application("Firefox", window({ ACTIVE }, page(HOME)))
			nameless.failing = { name = name or nil }
			if name then helpers.assert_eq(printed(box(nameless)), "NONE:not_browser\n") end
		end
	end)
end)

helpers.describe("browser address worker: the walk limits", function()
	--- The line for a page three levels down, the fourth object visited.
	local function limited(depth, nodes)
		local root = box(application("Firefox", window({ ACTIVE }, box(), box(page(HOME)))))
		return printed(root, { arguments = { tostring(depth), tostring(nodes) } })
	end

	helpers.it("stops at the depth and at the number of objects it was given", function()
		helpers.assert_eq(limited(3, 4), "URL:https://example.org/a\n")
		helpers.assert_eq(limited(2, 4), "NONE:no_document\n")
		helpers.assert_eq(limited(3, 3), "NONE:no_document\n")
		helpers.assert_eq(limited(1, 1), "NONE:no_document\n", "one is a limit")
	end)

	helpers.it("refuses to start without both", function()
		for _, arguments in ipairs({ {}, { "5" }, { "5", "many" }, { "deep", "5" }, { "0", "5" }, { "5", "0" } }) do
			local result = Desktop.run_browser_worker({ root = box(), arguments = arguments })
			helpers.assert_eq({ result.status, result.output }, { 2, "" }, table.concat(arguments, " "))
			helpers.assert_contains(result.errors, "<max_depth> <max_nodes>")
		end
		local result = Desktop.run_browser_worker({ root = box(), arguments = false })
		helpers.assert_eq({ result.status, result.output }, { 2, "" })
	end)
end)

helpers.describe("browser address worker: a machine that cannot answer", function()
	helpers.it("says when the accessibility bus is not there", function()
		helpers.assert_eq(printed(box(), { init = 2 }), "NONE:no_bus\n")
		helpers.assert_eq(printed(nil), "NONE:no_bus\n", "a bus without a desktop")
		helpers.assert_eq(printed(box(), { init = 1 }), "NONE:not_browser\n", "1 means already started")
	end)

	helpers.it("says when a library or the FFI is missing", function()
		for _, library in ipairs({ "libatspi.so.0", "libgobject-2.0.so.0", "libglib-2.0.so.0" }) do
			helpers.assert_eq(printed(box(), { without = { [library] = true } }), "NONE:unsupported\n", library)
		end
		helpers.assert_eq(printed(box(), { cdef = function() error("unexpected symbol", 0) end }), "NONE:unsupported\n")
		local preload = package.preload.ffi
		package.preload.ffi = function() error("no ffi here") end
		local ok, output = pcall(printed, box(), { ffi = false })
		package.preload.ffi = preload
		helpers.assert_eq({ ok, output }, { true, "NONE:unsupported\n" })
	end)
end)
