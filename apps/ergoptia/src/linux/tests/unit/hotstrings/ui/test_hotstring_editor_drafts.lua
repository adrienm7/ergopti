--- tests/unit/hotstrings/ui/test_hotstring_editor_drafts.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Drafts
--- DESCRIPTION:
--- Drives the real editor bridge over a drafts file held in memory.
---
--- ROOT CAUSE ENCODED: the page drops the draft a form completes as soon as it
--- has sent the save, without waiting for the answer, so a refused save left
--- neither the hotstring nor its draft. A drafts file that could not be written
--- was only logged, while the page had already closed the form.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULES = { "core.text.engine.toml_codec.writer", "core.ui.ui.webview_manager",
	"core.fs.adapters.file_system", "hotstrings.ui.hotstring_editor.bridge" }

local function draft(at, output)
	return { at = at, section = "a", entry = { trigger = "", output = output } }
end

local function store(drafts)
	return Json.encode({ version = 1, drafts = Json.array(drafts), versions = {} })
end

local function outputs(text)
	local found = {}
	for _, item in ipairs(Json.decode(text).drafts) do found[#found + 1] = item.entry.output end
	table.sort(found)
	return found
end

--- Installs the writer, the page and the drafts file the bridge sees.
--- @param world table Switches and receipts of the case.
local function install(world)
	local real_writer = require("core.text.engine.toml_codec.writer")
	package.loaded["core.text.engine.toml_codec.writer"] = setmetatable({
		read_classified = function(path, ...)
			if path:find("^/virtual/") then return nil, "absent" end
			return real_writer.read_classified(path, ...)
		end,
		write = function()
			if world.refuse_save then return false, "conflict" end
			return true, nil, "committed bytes"
		end,
	}, { __index = real_writer })
	package.loaded["core.ui.ui.webview_manager"] = {
		current_epoch = function() return 73 end,
		page_current = function() return true end,
		eval_js = function(_, js)
			if js:find("showAlert", 1, true) then world.alerts = world.alerts + 1 end
			return true
		end,
	}
	-- The genuine adapter but for the files of the virtual folder.
	local real_files = require("core.fs.adapters.file_system")
	package.loaded["core.fs.adapters.file_system"] = setmetatable({
		read_with_status = function(path, ...)
			if not path:find("^/virtual/") then return real_files.read_with_status(path, ...) end
			return world.store, world.store and "ok" or "absent"
		end,
		write_if_unchanged = function(path, text)
			assert(path == "/virtual/hotstrings/personal.editor.json", "unexpected write")
			if world.refuse_store then return false end
			world.store = text
			return true
		end,
	}, { __index = real_files })
end

--- Opens the real bridge and runs `body(world)` against it.
local function with_drafts(body)
	local saved = {}
	for _, name in ipairs(MODULES) do saved[name] = package.loaded[name] end
	local world = { alerts = 0 }
	install(world)
	local ok, err = pcall(function()
		local handler = helpers.load_module("hotstrings.ui.hotstring_editor.bridge")
		local state = { config = {
			get_config_dir = function() return "/virtual/hotstrings" end,
			reload = function() return 1, true end,
		} }
		local context = { app_name = "hotstring_editor", epoch = 73 }
		helpers.assert_true(handler.push_init(state, context), "the test needs an accepted opening")
		function world.send(action, data)
			return handler.on_message({ action = action, data = data }, state, context)
		end
		function world.save() return world.send("save", { sections_order = {}, sections = {} }) end
		function world.reopen() helpers.assert_true(handler.push_init(state, context)) end
		body(world)
	end)
	for _, name in ipairs(MODULES) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("hotstring editor: a draft and a refused save", function()
	helpers.it("keeps in the file the draft of a hotstring that was not saved", function()
		with_drafts(function(world)
			world.store = store({ draft("2026-01-01T00:00:00.000Z", "kept") })
			world.refuse_save = true
			helpers.assert_eq(world.save(), { saved = false })
			world.send("store_write", { content = store({}) })
			helpers.assert_eq(outputs(world.store), { "kept" })
			world.send("store_write", { content = store({ draft("2026-01-02T00:00:00.000Z", "newer") }) })
			helpers.assert_eq(outputs(world.store), { "kept", "newer" })
		end)
	end)

	helpers.it("lets a draft go once its hotstring is saved or the page is opened anew", function()
		for _, forget in ipairs({ "save", "reopen" }) do
			with_drafts(function(world)
				world.store = store({ draft("2026-01-01T00:00:00.000Z", "done") })
				world.refuse_save = true
				world.save()
				world.refuse_save = false
				world[forget]()
				world.send("store_write", { content = store({}) })
				helpers.assert_eq(outputs(world.store), {}, forget)
			end)
		end
	end)

	helpers.it("writes the page's text unchanged when no draft is at stake", function()
		with_drafts(function(world)
			world.refuse_save = true
			world.save()
			local first = store({ draft("2026-01-01T00:00:00.000Z", "first") })
			world.send("store_write", { content = first })
			helpers.assert_eq(world.store, first)
			world.store = "not json"
			world.send("store_write", { content = store({}) })
			helpers.assert_eq(world.store, store({}))
		end)
	end)
end)

helpers.describe("hotstring editor: a drafts file that cannot be written", function()
	helpers.it("tells the user in the window", function()
		with_drafts(function(world)
			world.send("store_write", { content = store({}) })
			helpers.assert_eq(world.alerts, 0)
			world.refuse_store = true
			world.send("store_write", { content = store({}) })
			helpers.assert_eq(world.alerts, 1)
		end)
	end)
end)

return helpers
