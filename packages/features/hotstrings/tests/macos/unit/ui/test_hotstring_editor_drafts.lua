--- tests/unit/hotstrings/ui/test_hotstring_editor_drafts.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Drafts After a Refused Save
--- DESCRIPTION:
--- The page drops the draft a form completes as soon as it has sent the save,
--- without waiting for the answer. A refused save must leave that draft in the
--- file, and a write of the drafts that fails must be said to the user.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_editor = require("tests.support.hotstrings.editor_fixture").with_editor
local Json = require("core.text.engine.json")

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

--- Runs `run(world)` with the page open over a drafts file and a writer that
--- refuses the personal file when `world.refuse_save` is set.
local function with_drafts(run)
	with_editor(function(editor, state)
		local world = { notices = {} }
		package.loaded["core.logger.engine.logger"].warn = function() end
		package.loaded["core.logger.engine.logger"].info = function() end
		package.loaded["core.ui.engine.notifications"].notify = function(text)
			world.notices[#world.notices + 1] = text
		end
		local files = package.loaded["core.fs.adapters.file_system"]
		files.read_with_status = function(path)
			if path:match("%.editor%.json$") then return world.store, world.store and "ok" or "absent" end
			return "source", "ok"
		end
		files.write = function(_, text)
			if world.refuse_store then return false end
			world.store = text
			return true
		end
		local writer = package.loaded["core.text.engine.toml.writer"]
		writer.write_if_unchanged = function()
			if world.refuse_save then return false, "source changed" end
			return true, nil, "source"
		end
		helpers.assert_eq(editor.open(), true)
		function world.send(action, data) state.callbacks[1]({ body = { action = action, data = data } }) end
		function world.save() world.send("save", { sections_order = { "a" }, sections = { a = { entries = {} } } }) end
		run(world)
	end)
end

helpers.describe("hotstring editor: a draft and a refused save", function()
	helpers.it("keeps in the file the draft of a hotstring that was not saved", function()
		with_drafts(function(world)
			world.store = store({ draft("2026-01-01T00:00:00.000Z", "kept") })
			world.refuse_save = true
			world.save()
			world.send("store_write", { content = store({}) })
			helpers.assert_eq(outputs(world.store), { "kept" })
			world.send("store_write", { content = store({ draft("2026-01-02T00:00:00.000Z", "newer") }) })
			helpers.assert_eq(outputs(world.store), { "kept", "newer" })
		end)
	end)

	helpers.it("lets a draft go once its hotstring is saved", function()
		with_drafts(function(world)
			world.store = store({ draft("2026-01-01T00:00:00.000Z", "done") })
			world.refuse_save = true
			world.save()
			world.refuse_save = false
			world.save()
			world.send("store_write", { content = store({}) })
			helpers.assert_eq(outputs(world.store), {})
		end)
	end)

	helpers.it("writes the page's text unchanged when no draft is at stake", function()
		with_drafts(function(world)
			world.refuse_save = true
			world.save()
			world.send("store_write", { content = store({ draft("2026-01-01T00:00:00.000Z", "first") }) })
			helpers.assert_eq(world.store, store({ draft("2026-01-01T00:00:00.000Z", "first") }))
			world.store = "not json"
			world.send("store_write", { content = store({}) })
			helpers.assert_eq(world.store, store({}))
		end)
	end)
end)

helpers.describe("hotstring editor: a drafts file that cannot be written", function()
	helpers.it("tells the user", function()
		with_drafts(function(world)
			world.refuse_store = true
			world.send("store_write", { content = store({}) })
			helpers.assert_eq(world.notices, { "editor.hotstrings.save_error" })
		end)
	end)
end)
