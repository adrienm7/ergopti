--- tests/unit/hotstrings/engine/common/personal/test_editor_request_logs.lua

--- ==============================================================================
--- MODULE: Editor Request and Import Look-up Logs
--- DESCRIPTION:
--- What the log says when the personal editor's request or the look-up of the
--- import sources fails, which is all a user can send to have it explained,
--- and the page function each refusal reaches.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A module loaded over a logger that keeps what it is told.
local function recorded(name)
	local lines = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "success", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			lines[#lines + 1] = { level, tag, select("#", ...) > 0 and string.format(format, ...) or format }
		end
	end
	local shared = package.loaded[name]
	local module = helpers.load_module_with_dependency(name, "core.logger.engine.shim", logger)
	package.loaded[name] = shared
	return module, lines
end

local Requests, lines = recorded("hotstrings.engine.catalogue.editor_requests")

--- One request: the page function answered and the lines it logged.
local function ask(action, data, ports)
	for index = #lines, 1, -1 do lines[index] = nil end
	local page
	ports = ports or {}
	ports.push = function(name) page = name end
	Requests.handle(ports, action, data)
	local out = {}
	for index, line in ipairs(lines) do
		helpers.assert_eq(line[2], "hotstring_editor.requests")
		out[index] = line[1] .. " " .. line[3]
	end
	return out, page
end

helpers.describe("common editor requests: the log", function()
	helpers.it("warns of a clipboard request without its limit and says why a form starts empty", function()
		local out, page = ask("new_clipboard", {})
		helpers.assert_eq({ out, page },
			{ { "warn A clipboard request without its length limit was refused." }, "newEntryClipboard" })
		out = ask("new_clipboard", { max_chars = 4 },
			{ read_clipboard = function() return nil, "concealed" end })
		helpers.assert_eq(out, { "debug A new hotstring starts empty: clipboard concealed." })
	end)

	helpers.it("records an export refused, failed or written", function()
		local out, page = ask("export_file", {})
		helpers.assert_eq({ out, page },
			{ { "warn An export without its name or its content was refused." }, "exportResult" })
		local ports = { save_path = function() return nil end }
		helpers.assert_eq({ ask("export_file", { name = "n", content = "abc" }, ports) }, { {}, "exportResult" })
		ports = { save_path = function() return "/out" end, write_file = function() return false end }
		helpers.assert_eq({ ask("export_file", { name = "n", content = "abc" }, ports) },
			{ { "error The hotstring export could not be written." }, "exportResult" })
		ports = { save_path = function() return "/out" end, write_file = function() return true end }
		helpers.assert_eq({ ask("export_file", { name = "n", content = "abc" }, ports) },
			{ { "success Hotstrings exported (3 byte(s))." }, "exportResult" })
	end)

	helpers.it("records the editor's own file that cannot be read or written", function()
		helpers.assert_eq(ask("store_read", nil, { read_store = function() return nil, "error" end }),
			{ "error The editor's drafts and versions could not be read." })
		helpers.assert_eq(ask("store_write", {}),
			{ "warn A write of the editor's drafts and versions without its text was refused." })
		helpers.assert_eq({ ask("store_write", { content = "x" }, { write_store = function() return false end }) },
			{ { "error The editor's drafts and versions could not be written." }, "editorStoreRefused" })
		helpers.assert_eq(ask("store_write", { content = "x" }, { write_store = function() return true end }), {})
	end)

	helpers.it("warns of picked files it could not read, and only then", function()
		local function picked(content)
			return ask("import_pick", {}, { pick_files = function() return { "/a/one" } end,
				read_file = function() return content end })
		end
		helpers.assert_eq(picked("x"), {})
		helpers.assert_eq(picked(nil), { "warn 1 picked file(s) could not be read for the import." })
	end)

	helpers.it("says why a personal path names no editor file", function()
		helpers.assert_contains(helpers.assert_throws(function() Requests.store_path("/d/personal.json") end),
			"the personal hotstrings file is not a TOML path")
	end)
end)

helpers.describe("common import detection: the log", function()
	helpers.it("says what was wrong with the installed catalogue", function()
		local Detection, seen = recorded("hotstrings.engine.catalogue.import_detection")
		for _, case in ipairs({ { nil, "the import catalogue is unreadable" },
			{ "3", "the import catalogue is not valid JSON" } }) do
			Detection.payload("linux", { read_shared = function() return case[1] end })
			helpers.assert_eq(seen[#seen], { "error", "hotstrings.import_detection",
				"The installed import sources could not be looked up: " .. case[2] .. "." })
		end
	end)
end)
