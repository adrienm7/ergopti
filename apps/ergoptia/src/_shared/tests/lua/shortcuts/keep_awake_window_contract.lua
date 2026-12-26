--- _shared/tests/lua/shortcuts/keep_awake_window_contract.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Library Window Refusals Contract
--- DESCRIPTION:
--- What the library window's host answers and reports at its edges: ids it
--- makes, ports it needs, requests it refuses, images and preset files it
--- cannot keep, and the lines it logs. The nominal paths are in
--- keep_awake_library_host_contract.lua.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Base64 = require("core.lifecycle.engine.compat.base64")
local Library = require("shortcuts.engine.keep_awake.library")

local HOST = "shortcuts.engine.keep_awake.library_host"
local SHIM = "core.logger.engine.shim"
local PNG = "\137PNG\r\n\26\n" .. "body"
local IMAGES = "/cfg/auto_click/images/"
local INDEX = "/cfg/auto_click/presets.json"

--- A private copy of the host whose log lines are kept.
local function host_module()
	local logs, tags = {}, {}
	local logger = setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			logs[#logs + 1], tags[tag] = level .. " " .. string.format(message, ...), true
		end
	end })
	local saved_shim, saved_host = package.loaded[SHIM], package.loaded[HOST]
	package.loaded[SHIM], package.loaded[HOST] = logger, nil
	local ok, Host = pcall(require, HOST)
	package.loaded[SHIM], package.loaded[HOST] = saved_shim, saved_host
	assert(ok, Host)
	return Host, logs, tags
end

--- A host over an in-memory folder; every page call and file read is kept.
local function world(shared, separator)
	local Host, logs, tags = host_module()
	local w = { files = {}, pushes = {}, reads = {}, logs = logs, tags = tags, Host = Host }
	w.library = Library.new({
		os_name = "linux", separator = "/",
		read_shared = function(relative)
			local handle = assert(io.open(shared(relative), "rb"))
			local text = handle:read("*a")
			handle:close()
			return assert(Json.decode(text))
		end,
		config_dir = function() return "/cfg" end,
		exists = function(path) return w.files[path] ~= nil end,
		read = function(path) return w.files[path] end,
		ensure_dirs = function() return true end,
		write_atomic = function(path, text)
			if w.no_document then return false end
			w.files[path] = text
			return true
		end,
		encode = Json.encode, decode = Json.decode, text = function(key) return key end, log = function() end,
		unavailable_reason = function() end, problems = function() return {} end, clicks = function() return 0 end,
	})
	w.ports = {
		library = w.library, os_name = "linux", separator = separator,
		push = function(name, payload) w.pushes[#w.pushes + 1] = { name = name, payload = payload } end,
		translate = function(key) return key end,
		capture_region = function(callback) callback(w.pick, w.why, w.scale) end,
		convert_image = function(callback) callback(w.pick, w.why, w.scale) end,
		save_path = function(name) w.offered = name; return w.target end,
		open_path = function() return w.source end,
		read_file = function(path) w.reads[#w.reads + 1] = path; return w.files[path] end,
		write_file = function(path, bytes)
			if w.no_write then return false end
			w.files[path] = bytes
			return true
		end,
		remove_file = function(path) w.files[path] = nil end,
		close = function() w.closed = (w.closed or 0) + 1 end,
	}
	w.host = Host.new(w.ports)
	function w.send(action, extra)
		local message = { action = action }
		for key, value in pairs(extra or {}) do message[key] = value end
		w.host.on_message(message)
	end
	--- The last page call, as « name ok reason ».
	function w.answered()
		local push = w.pushes[#w.pushes]
		if not push then return "nothing" end
		return push.name .. " " .. tostring(push.payload.ok) .. " " .. tostring(push.payload.reason)
	end
	--- The answer to an image request: the call before the document refresh.
	function w.of(name)
		for index = #w.pushes, 1, -1 do
			if w.pushes[index].name == name then return w.pushes[index].payload end
		end
	end
	function w.logged() return table.concat(w.logs, "\n") end
	--- Adds an image target through the window.
	function w.capture(preset, source)
		w.files["/tmp/x.png"], w.pick = PNG, "/tmp/x.png"
		w.send("add_image", { preset = preset or "simple", source = source or "capture" })
		return w.of("onImage")
	end
	return w
end

local function identity(helpers, shared)
	helpers.it("window host: its app id and bridge are the manifest's", function()
		local Host = host_module()
		helpers.assert_eq(Host.APP_ID .. " " .. Host.BRIDGE, "keep_awake_library hsKeepAwake", "names")
		local keys = Host.string_keys({ page_keys = { "b", "a" } }, { presets = { { name_key = "a.name" } } })
		helpers.assert_eq(table.concat(keys, " "), "a.name keepawake.library.a keepawake.library.b", "sorted keys")
	end)

	helpers.it("window host: a fresh id is clean, bounded and free", function()
		local Host = host_module()
		local function fresh(base, ...)
			local taken = {}
			for _, id in ipairs({ ... }) do taken[id] = true end
			return Host.fresh_id(base, function(id) return taken[id] == true end)
		end
		helpers.assert_eq(fresh("a b.c-d_1"), "a_b_c-d_1", "other characters become _")
		helpers.assert_eq(fresh(string.rep("x", 60)), string.rep("x", 48), "48 characters")
		helpers.assert_eq(fresh(""), "item", "never empty")
		helpers.assert_eq(fresh("a", "a"), "a_2", "taken once")
		helpers.assert_eq(fresh("a", "a", "a_2", "a_3"), "a_4", "the first free number")
		helpers.assert_eq(fresh(12), "12", "a number as base")
	end)

	helpers.it("window host: it needs the store and every port", function()
		local w = world(shared)
		for _, ports in ipairs({ false, {}, { library = 1 } }) do
			local ok, err = pcall(w.Host.new, ports or nil)
			helpers.assert_eq(ok, false, "refused")
			helpers.assert_true(tostring(err):find("a library window host needs the store", 1, true) ~= nil, tostring(err))
		end
		for _, name in ipairs({ "push", "translate", "capture_region", "convert_image", "save_path", "open_path",
			"read_file", "write_file", "remove_file", "close" }) do
			local ports = {}
			for key, value in pairs(w.ports) do ports[key] = value end
			ports[name] = nil
			local ok, err = pcall(w.Host.new, ports)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(err):find("a library window host needs the port " .. name, 1, true) ~= nil,
				tostring(err))
		end
	end)
end

local function requests(helpers, shared)
	helpers.it("window host: an edit it may not make is refused and reported", function()
		local w = world(shared)
		for label, message in pairs({
			op = { op = "load", args = { {} } }, args = { op = "set_active", args = "vscode" },
			number = { op = "set_active", args = 5 }, letter = { op = "set_active", args = "v" },
			few = { op = "set_active", args = {} }, many = { op = "set_active", args = { "vscode", 1 } },
		}) do
			w.send("edit", message)
			helpers.assert_eq(w.answered(), "onDoc false invalid_request", label)
		end
		helpers.assert_true(w.logged():find("warn The library window asked for an edit it may not make: load.", 1, true)
			~= nil, "reported")
		helpers.assert_eq(w.tags["keep_awake.library_window"], true, "under the window's name")
		w.send("edit", { op = "set_active", args = { "vscode" } })
		helpers.assert_eq(w.answered(), "onDoc true nil", "a permitted one")
	end)

	helpers.it("window host: a broken message or a failure is answered and logged", function()
		local w = world(shared)
		for _, message in ipairs({ false, "ready", {}, { action = 4 } }) do
			w.pushes[#w.pushes + 1] = nil
			local before = #w.pushes
			w.host.on_message(message or nil)
			helpers.assert_eq(#w.pushes, before + 1, "answered once")
			helpers.assert_eq(w.answered(), "onFailure nil invalid_request", "as invalid")
		end
		helpers.assert_eq(w.logs[1], "warn The library window sent a message without an action.", "reported")
		w.send("nope")
		helpers.assert_eq(w.logs[#w.logs], "warn The library window sent an unknown action 'nope'.", "named")
		w.ports.close = function() error("synthetic", 0) end
		w.send("close")
		helpers.assert_eq(w.answered(), "onFailure nil host_error", "a failure")
		helpers.assert_eq(w.logs[#w.logs], "error The library window's 'close' failed: synthetic.", "logged")
	end)

	helpers.it("window host: close closes the window, once", function()
		local w = world(shared)
		w.send("close")
		helpers.assert_eq(w.closed .. " " .. #w.pushes, "1 0", "closed, nothing pushed")
	end)

	helpers.it("window host: each library PNG is read once, and only a PNG becomes a thumbnail", function()
		local w = world(shared, "\\")
		local function add(preset, id, file)
			assert(w.library.edit("put_target", preset, "images", { id = id, file = file, enabled = true }))
		end
		add("simple", "a", "one.png")
		add("vscode", "b", "one.png")
		add("vscode", "c", "bad.png")
		add("vscode", "d", "gone.png")
		w.files["/cfg/auto_click/images\\one.png"] = PNG
		w.files["/cfg/auto_click/images\\bad.png"] = "GIF89a"
		w.send("ready")
		local thumbnails = w.of("initData").thumbnails
		helpers.assert_eq(thumbnails["one.png"], Base64.encode(PNG), "read with the driver's separator")
		helpers.assert_nil(thumbnails["bad.png"], "not a PNG")
		helpers.assert_nil(thumbnails["gone.png"], "missing")
		helpers.assert_eq(#w.reads, 3, "a shared file is read once")
		helpers.assert_eq(w.of("initData").defaults.threshold_min, 0.5, "the defaults")
	end)
end

local function images(helpers, shared)
	helpers.it("window host: an added image is logged with its scale and shown", function()
		local w = world(shared)
		w.scale = 2
		local first = w.capture()
		helpers.assert_eq(tostring(first.ok) .. " " .. first.id, "true button", "added")
		helpers.assert_eq(w.logs[1], "info Library image button added to preset simple (capture scale 2).", "logged")
		helpers.assert_eq(w.answered(), "onDoc nil nil", "then the document")
		helpers.assert_eq(w.library.document().presets[1].images[1].enabled, true, "switched on")
		w.scale = nil
		w.capture("simple", "import")
		helpers.assert_eq(w.logs[2], "info Library image image added to preset simple (capture scale unknown).", "import")
	end)

	helpers.it("window host: an id free among every preset's targets is taken", function()
		local w = world(shared)
		assert(w.library.edit("put_target", "vscode", "texts",
			{ id = "button", variants = { "a" }, max_distance = 0, enabled = true }))
		assert(w.library.edit("put_target", "vscode", "images", { id = "button_2", file = "b.png", enabled = true }))
		helpers.assert_eq(w.capture().id, "button_3", "past a caption and an image of another preset")
	end)

	helpers.it("window host: an image it cannot keep leaves nothing behind", function()
		local w = world(shared)
		w.capture("nope")
		helpers.assert_eq(w.answered(), "onImage false preset_unknown", "an unknown preset, nothing more")
		helpers.assert_nil(w.files[IMAGES .. "button.png"], "no file written")
		w.logs[1] = nil
		w.no_write = true
		w.capture()
		helpers.assert_eq(w.answered(), "onImage false presets_write_failed", "unwritable image")
		helpers.assert_eq(w.logs[1], "error The library image could not be written.", "reported")
		w.no_write, w.no_document = false, true
		local answer = w.capture()
		helpers.assert_eq(tostring(answer.ok) .. " " .. answer.reason, "false presets_write_failed", "refused by the store")
		helpers.assert_nil(w.files[IMAGES .. "button.png"], "no orphan file")
		helpers.assert_eq(w.logs[2], "warn Library image button refused for preset simple: reason=presets_write_failed.",
			"reported")
		helpers.assert_nil(w.files["/tmp/x.png"], "the temporary file is gone")
	end)

	helpers.it("window host: what is no PNG, or no file at all, is named", function()
		local w = world(shared)
		w.files["/tmp/b.png"], w.pick = "GIF89a..", "/tmp/b.png"
		w.send("add_image", { preset = "simple", source = "import" })
		helpers.assert_eq(w.answered(), "onImage false import_failed", "not a PNG")
		w.pick = "/tmp/absent.png"
		w.send("add_image", { preset = "simple", source = "import" })
		helpers.assert_eq(w.answered(), "onImage false import_failed", "unreadable")
		helpers.assert_eq(w.logs[2], "warn The new library image is not a PNG.", "reported")
		w.logs[1], w.logs[2] = nil, nil
		w.pick, w.why = nil, "cancel" .. "led"
		w.send("add_image", { preset = "simple", source = "capture" })
		helpers.assert_eq(w.answered(), "onImage false " .. w.why, "the user gave up")
		helpers.assert_eq(w.logged(), "", "which is no fault")
		w.why = "no_tool"
		w.send("add_image", { preset = "simple", source = "capture" })
		helpers.assert_eq(w.answered(), "onImage false no_tool", "the driver's reason")
		helpers.assert_eq(w.logged(), "warn No library image: reason=no_tool.", "reported")
		w.why = nil
		w.send("add_image", { preset = "simple", source = "import" })
		helpers.assert_eq(w.answered(), "onImage false import_failed", "no reason given")
	end)
end

--- An exported preset file, as the window writes it, with one part replaced.
local function preset_file(change)
	local file = { format = "ergopti.keep_awake_preset", version = 1,
		preset = { id = "p", name = "P", keep_awake = true, auto_click = false,
			allowed_apps = { macos = Json.array({}), windows = Json.array({}), linux = Json.array({}) },
			images = { { id = "a", file = "a.png", enabled = true } }, texts = Json.array({}) },
		images = { ["a.png"] = Base64.encode(PNG) } }
	if change then change(file) end
	return Json.encode(file)
end

local function exports(helpers, shared)
	helpers.it("window host: an export says whether it was written", function()
		local w = world(shared)
		w.capture()
		w.send("export", { preset = "nope" })
		helpers.assert_eq(w.answered(), "onExported false preset_unknown", "unknown")
		local before = #w.pushes
		w.send("export", { preset = "simple" })
		helpers.assert_eq(#w.pushes, before, "a dismissed dialog says nothing")
		helpers.assert_eq(w.offered, "simple.json", "the name offered")
		w.target, w.logs[1] = "/out/s.json", nil
		w.send("export", { preset = "simple" })
		helpers.assert_eq(w.answered(), "onExported true nil", "written")
		helpers.assert_eq(w.logs[#w.logs], "info Preset simple exported with 1 image(s).", "logged")
		local file = Json.decode(w.files["/out/s.json"])
		helpers.assert_eq(file.format .. " " .. file.version, "ergopti.keep_awake_preset 1", "tagged")
		helpers.assert_eq(file.images["button.png"], Base64.encode(PNG), "with its image")
		helpers.assert_nil(w.logged():find("error", 1, true), "no error for a written file")
		w.no_write = true
		w.files[IMAGES .. "button.png"] = nil
		w.send("export", { preset = "simple" })
		helpers.assert_eq(w.answered(), "onExported false presets_write_failed", "not written")
		w.no_write = false
		w.send("export", { preset = "simple" })
		helpers.assert_eq(w.answered(), "onExported true nil", "a lost image does not stop the export")
		helpers.assert_nil(Json.decode(w.files["/out/s.json"]).images["button.png"], "it is left out")
		helpers.assert_true(w.logged():find("error The preset export could not be written.", 1, true) ~= nil, "reported")
	end)

	helpers.it("window host: a file that is no exported preset imports nothing", function()
		local w = world(shared)
		local before = #w.pushes
		w.send("import")
		helpers.assert_eq(#w.pushes, before, "a dismissed dialog says nothing")
		w.source = "/in.json"
		for label, content in pairs({
			absent = false, syntax = "{", scalar = "5",
			format = preset_file(function(f) f.format = "other" end),
			version = preset_file(function(f) f.version = 2 end),
			preset = preset_file(function(f) f.preset = "p" end),
			images = preset_file(function(f) f.images = 1 end),
		}) do
			w.files["/in.json"] = content or nil
			w.send("import")
			helpers.assert_eq(w.answered(), "onImported false presets_document_invalid", label)
		end
		helpers.assert_eq(w.logs[1], "warn The preset file is not an exported anti-sleep preset.", "reported")
		w.files["/in.json"] = preset_file(function(f) f.preset.keep_awake = nil end)
		w.send("import")
		helpers.assert_eq(w.answered(), "onImported false preset_invalid_switch", "an invalid preset is named")
	end)

	helpers.it("window host: an imported image never overwrites one, and every image must be a PNG", function()
		local w = world(shared)
		w.source = "/in.json"
		for label, encoded in pairs({ missing = false, number = 4, other = Base64.encode("GIF89a..") }) do
			w.files["/in.json"] = preset_file(function(f) f.images["a.png"] = encoded or nil end)
			w.send("import")
			helpers.assert_eq(w.answered(), "onImported false presets_document_invalid", label)
		end
		w.files["/in.json"] = preset_file()
		w.no_write = true
		w.send("import")
		helpers.assert_eq(w.answered(), "onImported false presets_write_failed", "unwritable image")
		w.no_write = false
		w.files[IMAGES .. "p_a.png"] = "kept"
		w.send("import")
		local answer = w.of("onImported")
		helpers.assert_eq(tostring(answer.ok) .. " " .. answer.id, "true p", "imported")
		helpers.assert_eq(w.files[IMAGES .. "p_a.png"], "kept", "the file there stays")
		helpers.assert_eq(w.files[IMAGES .. "p_a_2.png"], PNG, "a free name")
		helpers.assert_eq(w.library.document().presets[3].images[1].file, "p_a_2.png", "which the preset holds")
		helpers.assert_eq(w.logs[#w.logs], "info Preset file imported as p: true.", "logged")
		helpers.assert_eq(w.answered(), "onDoc nil nil", "then the document")
		w.no_document = true
		w.send("import")
		answer = w.of("onImported")
		helpers.assert_eq(tostring(answer.ok) .. " " .. answer.reason, "false presets_write_failed", "refused by the store")
		helpers.assert_eq(w.logs[#w.logs], "info Preset file imported as p_2: false.", "and said so")
	end)
end

--- Registers the contract.
--- @param helpers table The suite's test helpers.
--- @param shared function Resolves a path under _shared/.
function M.register(helpers, shared)
	helpers.describe("anti-sleep library window: its ids and ports", function() identity(helpers, shared) end)
	helpers.describe("anti-sleep library window: requests", function() requests(helpers, shared) end)
	helpers.describe("anti-sleep library window: images", function() images(helpers, shared) end)
	helpers.describe("anti-sleep library window: preset files", function() exports(helpers, shared) end)
end

return M
