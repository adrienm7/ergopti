--- tests/unit/clipboard/engine/test_history_refusals.lua

--- ==============================================================================
--- MODULE: Clipboard History Refusals (macOS)
--- DESCRIPTION:
--- What the history does when this Mac refuses it something: a child that takes no
--- input, a write cut by a stop, a pasteboard that raises, a setting of another
--- type, a lock nobody watches. Nothing is recorded or lost in silence.
--- ==============================================================================

local helpers = require("tests.helpers")
local lfs = require("lfs")
local World = require("tests.unit.clipboard.history_world")

local PICTURE = "\137PNG\r\n\26\n" .. string.rep("pixels\0\255", 50)

--- Whether a line of the log holds a text.
local function logged(world, text)
	for _, line in ipairs(world.logs) do
		if line:find(text, 1, true) then return true end
	end
	return false
end

--- Runs a case on a started history.
local function started(options, run)
	World.with(options, function(world)
		local Owner = require("clipboard.engine.history_owner")
		Owner.start(world.ports)
		run(world, Owner)
	end)
end

--- The files of the running history, opened a second time.
local function files_of(Owner)
	return require("clipboard.adapters.history_files").new({ folder = Owner.folder(), pictures = "pictures",
		digest = require("clipboard.engine.history_cipher").digest })
end

helpers.describe("the files of the clipboard history when something refuses (macOS)", function()
	helpers.it("gives no picture back, and ends the child, when the key cannot be handed to it", function()
		started(nil, function(world, Owner)
			world.see({ [world.PNG] = PICTURE })
			world.tick()
			local id = Owner.service().history.clips[1].id
			local Shell = require("core.process.adapters.shell_runner")
			local ended = 0
			Shell.spawn = function()
				return { set_input = function() return false end, start = function() return true end,
					terminate = function() ended = ended + 1; return true end }
			end
			local answer = "none"
			files_of(Owner).pictures.open(id, Owner.service().key, function(bytes) answer = bytes end)
			helpers.assert_eq({ answer or "refused", ended }, { "refused", 1 })
		end)
	end)

	helpers.it("removes what a stop left of a picture, and lists the whole ones alone", function()
		started(nil, function(world, Owner)
			world.see({ [world.PNG] = PICTURE })
			world.tick()
			local left = Owner.folder() .. "/pictures/7.part"
			assert(io.open(left, "wb")):close()
			helpers.assert_eq(files_of(Owner).pictures.list(), { Owner.service().history.clips[1].id })
			helpers.assert_nil(lfs.attributes(left))
		end)
	end)

	helpers.it("says that a temporary file is still to be removed, though the history is written", function()
		for _, case in ipairs({ { false, true }, { true, false } }) do
			started(nil, function(world, Owner)
				local FileSystem = require("core.fs.adapters.file_system")
				local write = FileSystem.write_private_if_unchanged
				FileSystem.write_private_if_unchanged = function(...)
					return write(...), nil, function() return case[1] end
				end
				helpers.assert_eq(files_of(Owner).write("other", "text"), true)
				helpers.assert_eq(logged(world, "is still to be removed"), case[2])
			end)
		end
	end)
end)

helpers.describe("the pasteboard of the clipboard history when it refuses (macOS)", function()
	helpers.it("records nothing of a picture it cannot read, and says so", function()
		started(nil, function(world)
			hs.pasteboard.readDataForUTI = function() error("no data", 0) end
			world.see({ [world.PNG] = PICTURE })
			helpers.assert_eq(world.texts(), {})
			helpers.assert_true(logged(world, "A copied picture could not be read."))
		end)
	end)

	helpers.it("says whether a picture was put on the clipboard", function()
		World.with(nil, function(world)
			local Pasteboard = require("clipboard.adapters.history_pasteboard")
			helpers.assert_eq(Pasteboard.write_picture(PICTURE), true)
			helpers.assert_eq(world.board.data, { [world.PNG] = PICTURE })
			helpers.assert_eq(logged(world, "could not be put on the clipboard"), false)
			for _, write in ipairs({ function() return false end, function() error("no pasteboard", 0) end }) do
				world.logs = {}
				hs.pasteboard.writeDataForUTI = write
				helpers.assert_eq(Pasteboard.write_picture(PICTURE), false)
				helpers.assert_true(logged(world, "could not be put on the clipboard"))
			end
		end)
	end)

	helpers.it("gives the page the base64 of a picture", function()
		World.with(nil, function()
			helpers.assert_eq(require("clipboard.adapters.history_pasteboard").base64("abc"), "YWJj")
		end)
	end)
end)

helpers.describe("the owner of the clipboard history when something refuses (macOS)", function()
	helpers.it("keeps its settings when one has another type", function()
		started(nil, function(world, Owner)
			local enabled = Owner.STATE_KEYS[require("settings._generated.keys").KEY.CLIPBOARD_HISTORY_ENABLED]
			helpers.assert_eq(Owner.apply_state({ [enabled] = "no" }), false)
			helpers.assert_true(logged(world, "its value has another type"))
			world.see("still recorded")
			helpers.assert_eq(world.texts(), { "still recorded" })
			helpers.assert_eq(Owner.apply_state({ [enabled] = false }), true, "control: a boolean is taken")
		end)
	end)

	helpers.it("does not start without knowing whether a pause is on", function()
		World.with(nil, function()
			local Owner = require("clipboard.engine.history_owner")
			for _, options in ipairs({ false, {}, { paused = true } }) do
				local ok, detail = pcall(Owner.start, options or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(detail, "needs to know whether a pause is on")
			end
			helpers.assert_nil(Owner.service())
		end)
	end)

	helpers.it("records nothing when the lock and the sleep are not watched", function()
		for refused = 1, 2 do
			local made = 0
			started({ stubs = { ["core.events.wake_watcher"] = { new = function()
				made = made + 1
				local starts = made ~= refused
				return { start = function() return starts end, stop = function() return true end }
			end } } }, function(world, Owner)
				helpers.assert_eq(Owner.is_away(), true)
				helpers.assert_true(logged(world, "The lock and the sleep are not watched"))
				world.see("behind the lock")
				helpers.assert_eq(world.texts(), {})
			end)
		end
	end)
end)
