--- tests/unit/hotstrings/engine/common/personal/test_import_and_editor_requests.lua

--- Which import sources are found on this computer, what the personal editor's
--- requests answer and the shared category defaults.
local helpers = require("tests.helpers")
local Detection = require("hotstrings.engine.catalogue.import_detection")
local Requests = require("hotstrings.engine.catalogue.editor_requests")
local Defaults = require("hotstrings.engine.catalogue.shared_defaults")

--- Ports over a set of existing paths.
local function disk(env, existing, names)
	return { getenv = function(name) return env[name] end,
		exists = function(path) return existing[path] == true end,
		list = function() return names or {} end }
end

local function catalogue(base, segments, fallback)
	return { sources = { { id = "s", locations = { linux = {
		{ base = base, segments = segments, fallback = fallback } } } },
		{ id = "none", locations = {} } } }
end

helpers.describe("common import detection", function()
	local xdg = catalogue("XDG", { "tool", "data" }, { ".config", "x" })
	local function paths(env, existing, names, spec)
		local out = {}
		for _, found in ipairs(Detection.detect(spec or xdg, "linux", disk(env, existing, names))) do
			out[#out + 1] = found.id .. "=" .. found.path
		end
		return out
	end

	helpers.it("starts from an absolute variable, else the fallback below HOME", function()
		helpers.assert_eq(paths({ XDG = "/c//" }, { ["/c/tool/data"] = true }), { "s=/c/tool/data" })
		local home = { ["/h/.config/x/tool/data"] = true, ["rel/tool/data"] = true }
		helpers.assert_eq(paths({ XDG = "rel", HOME = "/h/" }, home), { "s=/h/.config/x/tool/data" })
		helpers.assert_eq(paths({ HOME = "h" }, { ["h/.config/x/tool/data"] = true }), {})
		helpers.assert_eq(paths({}, home), {})
		helpers.assert_eq(paths({ HOME = "/h" }, { ["/h/tool/data"] = true }, nil, catalogue("XDG", { "tool", "data" })), {})
		helpers.assert_eq(paths({ XDG = "/c" }, {}), {})
	end)

	helpers.it("names the folder a pattern matches, within the listing bound", function()
		local spec = catalogue("B", { "d", "cfg", "pre*" })
		local env, there = { B = "/b" }, { ["/b/d/cfg"] = true }
		helpers.assert_eq(paths(env, there, { "no", "prefix" }, spec), { "s=/b/d/cfg" })
		helpers.assert_eq(paths(env, there, { "xpre" }, spec), {})
		helpers.assert_eq(paths(env, {}, { "prefix" }, spec), {})
		local names = {}
		for index = 1, Detection.MAX_LISTED do names[index] = "n" end
		names[Detection.MAX_LISTED] = "pre"
		helpers.assert_eq(paths(env, there, names, spec), { "s=/b/d/cfg" })
		names[Detection.MAX_LISTED], names[Detection.MAX_LISTED + 1] = "n", "pre"
		helpers.assert_eq(paths(env, there, names, spec), {})
		helpers.assert_eq(Detection.MAX_LISTED, 1000)
	end)

	helpers.it("lists a tool once, by its first location", function()
		local two = catalogue("B", { "a" })
		two.sources[1].locations.linux[2] = { base = "B", segments = { "b" } }
		helpers.assert_eq(paths({ B = "/b" }, { ["/b/a"] = true, ["/b/b"] = true }, nil, two), { "s=/b/a" })
		helpers.assert_eq(paths({ B = "/b" }, { ["/b/b"] = true }, nil, two), { "s=/b/b" })
	end)

	helpers.it("answers none when the catalogue cannot be read", function()
		for _, text in ipairs({ false, "{broken", "3" }) do
			local value = disk({}, {})
			value.read_shared = function() return text or nil end
			helpers.assert_eq(Detection.payload("linux", value), {})
		end
		local value = disk({ B = "/b" }, { ["/b/a"] = true })
		value.read_shared = function(path)
			assert(path == Detection.CATALOGUE)
			return '{"sources":[{"id":"s","locations":{"linux":[{"base":"B","segments":["a"]}]}}]}'
		end
		helpers.assert_eq(Detection.payload("linux", value), { { id = "s", path = "/b/a" } })
	end)
end)

--- One request and the pages' replies to it.
local function ask(action, data, ports)
	local replies = {}
	ports = ports or {}
	ports.push = function(name, payload) replies[#replies + 1] = { name, payload } end
	helpers.assert_eq(Requests.handle(ports, action, data), true)
	return replies[1] and replies[1][2], replies[1] and replies[1][1]
end

helpers.describe("common editor requests", function()
	helpers.it("leaves another message to its owner", function()
		helpers.assert_eq(Requests.handle({}, "save", {}), false)
	end)

	helpers.it("answers a new hotstring with the clipboard text within its limit", function()
		local function clip(data, text, reason)
			return ask("new_clipboard", data, { read_clipboard = function() return text, reason end })
		end
		local reply, page = clip({ max_chars = 1 }, "é")
		helpers.assert_eq({ page, reply }, { "newEntryClipboard", { ok = true, text = "é" } })
		for _, case in ipairs({ { "ab", nil, "too_long" }, { "\255", nil, "unreadable" }, { "", nil, "empty" },
			{ nil, "concealed", "concealed" }, { nil, nil, "empty" }, { 3, nil, "empty" } }) do
			helpers.assert_eq(clip({ max_chars = 1 }, case[1], case[2]), { ok = false, reason = case[3] })
		end
		for _, data in ipairs({ {}, { max_chars = 0 }, { max_chars = "5" }, "x" }) do
			helpers.assert_eq(ask("new_clipboard", data), { ok = false, reason = "invalid_request" })
		end
	end)

	helpers.it("saves an export only where the user chooses", function()
		local asked, written
		local ports = { save_path = function(name) asked = name; return "/out" end,
			write_file = function(path, content) written = path .. content; return true end }
		helpers.assert_eq(ask("export_file", { name = ' .a/\\:*?"<>|\1b', content = "c" }, ports),
			{ ok = true, path = "/out" })
		helpers.assert_eq({ asked, written }, { "_a__________b", "/outc" })
		ports.write_file = function() return "yes" end
		helpers.assert_eq(ask("export_file", { name = "n", content = "" }, ports), { ok = false, reason = "save_failed" })
		for _, path in ipairs({ "", 3 }) do
			ports.save_path = function() return path end
			helpers.assert_eq(ask("export_file", { name = "n", content = "c" }, ports), { ok = false, reason = "cancelled" })
		end
		for _, data in ipairs({ { content = "c" }, { name = "", content = "c" }, { name = "n" } }) do
			helpers.assert_eq(ask("export_file", data, ports), { ok = false, reason = "invalid_request" })
		end
	end)

	helpers.it("reads and writes the editor's own file", function()
		local function read(content, status)
			return ask("store_read", nil, { read_store = function() return content, status end })
		end
		helpers.assert_eq(read("t", "ok"), { ok = true, content = "t" })
		helpers.assert_eq(read(nil, "absent"), { ok = true, content = "" })
		helpers.assert_eq(read(nil, "error"), { ok = false, reason = "unreadable" })
		local written = {}
		local ports = { write_store = function(text) written[#written + 1] = text; return false end }
		-- A failed write is answered; a request without its text is only refused.
		helpers.assert_eq(ask("store_write", { content = "x" }, ports), { ok = false, reason = "save_failed" })
		for _, data in ipairs({ { content = "" }, {} }) do
			helpers.assert_nil((ask("store_write", data, ports)))
		end
		helpers.assert_eq(written, { "x" })
		helpers.assert_eq(Requests.store_path("/d/personal.toml"), "/d/personal.editor.json")
		helpers.assert_throws(function() Requests.store_path("/d/personal.json") end)
	end)

	helpers.it("sends the picked files as Base64 and names the unreadable", function()
		helpers.assert_eq(ask("import_pick", {}), { ok = false, reason = "unsupported" })
		local reply, page = ask("import_pick", {}, { pick_files = function() return { "/a/ok", "/a/no" } end,
			read_file = function(path) return path == "/a/ok" and "ab" or nil end })
		helpers.assert_eq({ page, reply }, { "importFiles",
			{ ok = true, files = { { name = "ok", data = "YWI=" } }, unread = { "no" } } })
	end)
end)

helpers.describe("common shared defaults", function()
	local function sections()
		return { colors = { global_default = "g", neutral = "n", personal = "p" },
			glyphs = { max_codepoints = "1", global_default = "•", global_default_name_key = "a.b",
				personal = "✎", personal_name_key = "a.c" } }
	end

	helpers.it("reads every default", function()
		helpers.assert_eq(Defaults.read(sections(), "f", "0.5"), { delay = 0.5, global_color = "g",
			neutral_color = "n", personal_color = "p", glyph_max_codepoints = 1, glyph = "•",
			glyph_name_key = "a.b", personal_glyph = { glyph = "✎", name_key = "a.c" } })
	end)

	helpers.it("raises on a missing key, an invalid glyph or delay", function()
		local function refused(part, change, delay)
			local value = sections()
			change(value)
			helpers.assert_contains(helpers.assert_throws(function() Defaults.read(value, "f.toml", delay or "1") end), part)
		end
		refused("[colors].neutral", function(v) v.colors.neutral = nil end)
		refused("[colors].global_default", function(v) v.colors = nil end)
		for _, key in ipairs({ "global_default", "global_default_name_key", "personal", "personal_name_key" }) do
			refused("invalid glyph", function(v) v.glyphs[key] = " " end)
		end
		refused("expansion_delay", function() end, "x")
	end)
end)
