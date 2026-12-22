--- _shared/tests/lua/hotstrings/editor/editor_requests_contract.lua

--- ==============================================================================
--- MODULE: Personal Hotstring Editor Requests Contract
--- DESCRIPTION:
--- Runs on macOS and Linux over the shared answer to what the personal
--- hotstring editor asks its host (hotstrings/engine/catalogue/editor_requests.lua).
--- ==============================================================================

local M = {}

--- The clipboard text of a new hotstring.
local function clipboard(helpers, Requests)
	--- Sends one request to a host whose clipboard answers `text`, `reason`.
	local function ask(action, data, text, reason)
		local pushed, reads = {}, 0
		local handled = Requests.handle({
			push = function(name, payload) pushed[#pushed + 1] = { name, payload } end,
			read_clipboard = function() reads = reads + 1; return text, reason end,
		}, action, data)
		return pushed, handled, reads
	end

	helpers.describe("personal hotstring editor: clipboard of a new hotstring", function()
		helpers.it("answers the text, counted in characters", function()
			local pushed, handled = ask("new_clipboard", { max_chars = 3 }, "é★é")
			helpers.assert_true(handled)
			helpers.assert_eq(pushed, { { "newEntryClipboard", { ok = true, text = "é★é" } } })
		end)

		helpers.it("says why there is none, and never the text", function()
			for _, case in ipairs({
				{ nil, "concealed", "concealed" }, { nil, "unreadable", "unreadable" }, { "", nil, "empty" },
				{ nil, nil, "empty" }, { "abcd", nil, "too_long" }, { "a\255", nil, "unreadable" },
			}) do
				local pushed = ask("new_clipboard", { max_chars = 3 }, case[1], case[2])
				helpers.assert_eq(pushed, { { "newEntryClipboard", { ok = false, reason = case[3] } } })
			end
		end)

		helpers.it("refuses a request without its limit before reading anything", function()
			for _, data in ipairs({ {}, { max_chars = "9" }, { max_chars = 0 }, false }) do
				local pushed, _, reads = ask("new_clipboard", data, "secret")
				helpers.assert_eq(pushed[1][2], { ok = false, reason = "invalid_request" })
				helpers.assert_eq(reads, 0)
			end
		end)

		helpers.it("leaves every other message to the bridge", function()
			local pushed, handled = ask("save", {}, "text")
			helpers.assert_eq(handled, false)
			helpers.assert_eq(#pushed, 0)
		end)
	end)
end

--- An export saved where the user chooses.
local function export(helpers, Requests)
	helpers.describe("personal hotstring editor: export", function()
		--- Exports `data` for a user who picks `path` and a disk that answers `written`.
		local function export(data, path, written)
			local answer, proposed, file = nil, nil, nil
			Requests.handle({
				push = function(name, payload) answer = { name, payload } end,
				save_path = function(name) proposed = name; return path end,
				write_file = function(target, text) file = { target, text }; return written end,
			}, "export_file", data)
			return answer, proposed, file
		end
		local FILE = { name = "Work.json", content = "{}\n" }

		helpers.it("writes the page's text where the user chose", function()
			local answer, proposed, file = export(FILE, "/home/ada/Work.json", true)
			helpers.assert_eq(proposed, "Work.json")
			helpers.assert_eq(file, { "/home/ada/Work.json", "{}\n" })
			helpers.assert_eq(answer, { "exportResult", { ok = true, path = "/home/ada/Work.json" } })
		end)

		helpers.it("writes nothing when the user cancels, and says a refused write", function()
			local answer, _, file = export(FILE, nil, true)
			helpers.assert_eq(file, nil)
			helpers.assert_eq(answer[2], { ok = false, reason = "cancelled" })
			helpers.assert_eq(export(FILE, "/x", false)[2], { ok = false, reason = "save_failed" })
		end)

		helpers.it("never lets the proposed name be a folder", function()
			local _, proposed = export({ name = "../../a\\b:c.json", content = "x" }, nil)
			helpers.assert_eq(proposed, "__.._a_b_c.json")
		end)

		helpers.it("refuses an export without its name or its content", function()
			for _, data in ipairs({ {}, { name = "a.json" }, { name = "", content = "x" }, { name = 1, content = "x" } }) do
				local answer, proposed = export(data, "/x", true)
				helpers.assert_eq(answer[2], { ok = false, reason = "invalid_request" })
				helpers.assert_eq(proposed, nil, "no dialog opens")
			end
		end)
	end)
end

--- The files the host picks for the import dialog.
local function picked_files(helpers, Requests)
	helpers.describe("personal hotstring editor: files picked by the host", function()
		local function pick(ports)
			local answer = nil
			ports.push = function(name, payload) answer = { name, payload } end
			Requests.handle(ports, "import_pick", {})
			return answer
		end

		helpers.it("sends the bytes in Base64 and names what it could not read", function()
			local answer = pick({
				pick_files = function() return { "/a/x.zip", "/b/y.csv" } end,
				read_file = function(path) return path == "/a/x.zip" and "PK\0\255" or nil end,
			})
			helpers.assert_eq(answer[1], "importFiles")
			helpers.assert_eq(answer[2].ok, true)
			helpers.assert_eq(#answer[2].files, 1)
			helpers.assert_eq(answer[2].files[1].name, "x.zip")
			helpers.assert_eq(answer[2].files[1].data, "UEsA/w==")
			helpers.assert_eq(answer[2].unread[1], "y.csv")
		end)

		helpers.it("says a host without a picker has none", function()
			helpers.assert_eq(pick({}), { "importFiles", { ok = false, reason = "unsupported" } })
		end)
	end)
end

--- The editor's drafts and versions.
local function own_file(helpers, Requests)
	helpers.describe("personal hotstring editor: its own file", function()
		--- Sends a store request to a disk that answers `content`, `status`.
		local function store(action, data, content, status)
			local answer, written = nil, nil
			Requests.handle({
				push = function(name, payload) answer = { name, payload } end,
				read_store = function() return content, status end,
				write_store = function(text) written = text; return true end,
			}, action, data)
			return answer, written
		end

		helpers.it("stands beside the personal hotstrings, where no engine loads it", function()
			helpers.assert_eq(Requests.store_path("/a.toml/personal.toml"), "/a.toml/personal.editor.json")
			helpers.assert_eq(pcall(Requests.store_path, "/a/personal"), false)
		end)

		helpers.it("tells a file that does not exist from one that cannot be read", function()
			helpers.assert_eq(store("store_read", {}, "{}", "ok"), { "editorStore", { ok = true, content = "{}" } })
			helpers.assert_eq(store("store_read", {}, nil, "absent"), { "editorStore", { ok = true, content = "" } })
			helpers.assert_eq(store("store_read", {}, nil, "error"),
				{ "editorStore", { ok = false, reason = "unreadable" } })
		end)

		helpers.it("writes the page's text whole, and never an empty one", function()
			local _, written = store("store_write", { content = "{ }" })
			helpers.assert_eq(written, "{ }")
			for _, data in ipairs({ {}, { content = "" }, { content = 1 } }) do
				_, written = store("store_write", data)
				helpers.assert_eq(written, nil)
			end
		end)
	end)
end

function M.run(helpers)
	package.loaded["hotstrings.engine.catalogue.editor_requests"] = nil
	local Requests = require("hotstrings.engine.catalogue.editor_requests")
	for _, contract in ipairs({ clipboard, export, picked_files, own_file }) do contract(helpers, Requests) end
end

return M
