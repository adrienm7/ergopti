--- tests/unit/clipboard/engine/test_recorder.lua

--- ==============================================================================
--- MODULE: Clipboard Recorder Tests (Linux)
--- DESCRIPTION:
--- What of the clipboard's changes becomes a copy of the history: never a password
--- manager's, never Ergopti's own use, never what was copied while the session was
--- locked; and the user's own copies, each once.
--- ==============================================================================

local helpers = require("tests.helpers")
local OwnUse = require("clipboard.adapters.own_use")
local Recorder = require("clipboard.engine.recorder")

--- A desktop whose clipboard, application and lock the test sets, and a recorder over it.
local function desktop(options)
	options = options or {}
	OwnUse._reset_for_tests()
	local world = { held = options.held, app = "org.example.Editor", locked = false, kept = {}, reads = 0, waiting = {} }
	--- Puts something on the clipboard, as an application does.
	function world.put(held) world.held = held end
	local function read(kind)
		return function(most, done)
			world.reads = world.reads + 1
			local content = world.held and world.held[kind]
			if world.during_read then
				local during = world.during_read
				world.during_read = nil
				during()
			end
			done(content and #content <= most and content or nil)
		end
	end
	local settings = { longest = 1000, pictures = true, pictureSize = 1000 }
	for name, value in pairs(options.settings or {}) do settings[name] = value end
	world.recorder = Recorder.new({
		service = {
			history = { settings = settings, takes = function(_, place)
				return not place.locked and not (place.private and options.no_private)
			end },
			copied = function(_, text, place)
				world.kept[#world.kept + 1] = { text = text, place = place }
				return true
			end,
			copied_picture = function(_, picture, place)
				world.kept[#world.kept + 1] = { picture = picture, place = place }
				return true
			end,
		},
		reader = {
			offers = function(done)
				local held = world.held
				done(held and { concealed = held.concealed == true, text = held.text ~= nil, picture = held.picture ~= nil } or nil)
			end,
			text = read("text"), picture = read("picture"), cancel = function() end,
		},
		place = function()
			return { app = world.app, secure = world.app == "org.keepassxc.KeePassXC", password = world.password == true,
				private = world.private == true }
		end,
		locked = function(done) done(world.locked) end,
		after = function(_, fn)
			world.waiting[#world.waiting + 1] = fn
			return #world.waiting
		end,
		cancel = function(handle) world.waiting[handle] = nil end,
	})
	--- The clipboard changed, and the moment to look at it came.
	function world.change(held)
		if held then world.put(held) end
		world.recorder:changed()
		world.wait()
	end
	function world.wait()
		local due = true
		while due do
			due = false
			for handle, fn in pairs(world.waiting) do
				world.waiting[handle] = nil
				fn()
				due = true
				break
			end
		end
	end
	world.recorder:begin()
	return world
end

helpers.describe("clipboard recorder: what is copied", function()
	helpers.it("keeps a text and a picture with where they were copied", function()
		local world = desktop()
		world.change({ text = "hello" })
		world.change({ picture = "PNG bytes" })
		helpers.assert_eq(#world.kept, 2)
		helpers.assert_eq(world.kept[1].text, "hello")
		helpers.assert_eq(world.kept[1].place.app, "org.example.Editor")
		helpers.assert_eq(world.kept[2].picture.data, "PNG bytes")
		helpers.assert_eq(world.kept[2].picture.mime, "image/png")
	end)

	helpers.it("prefers the text of a copy that offers both", function()
		local world = desktop()
		world.change({ text = "cells", picture = "PNG bytes" })
		helpers.assert_eq(world.kept[1].text, "cells")
	end)

	helpers.it("keeps the same text copied again", function()
		local world = desktop()
		world.change({ text = "again" })
		world.change({ text = "other" })
		world.change({ text = "again" })
		helpers.assert_eq(#world.kept, 3)
	end)

	helpers.it("does not record what the clipboard held before it started", function()
		local world = desktop({ held = { text = "from yesterday" } })
		world.change()
		helpers.assert_eq(#world.kept, 0)
		world.change({ text = "new" })
		world.change({ text = "from yesterday" })
		helpers.assert_eq(#world.kept, 2, "copied again after another copy, it is a copy")
	end)

	helpers.it("looks once at a copy announced as several changes", function()
		local world = desktop()
		world.put({ text = "once" })
		world.recorder:changed()
		world.recorder:changed()
		world.recorder:changed()
		world.wait()
		helpers.assert_eq(#world.kept, 1)
	end)

	helpers.it("leaves out a content that is not text although it was announced so", function()
		local world = desktop()
		world.change({ text = "\255\254 broken" })
		helpers.assert_eq(#world.kept, 0)
	end)

	helpers.it("never reads a picture when pictures are not kept", function()
		local world = desktop({ settings = { pictures = false } })
		world.change({ picture = "PNG bytes" })
		helpers.assert_eq(world.reads, 0)
		helpers.assert_eq(#world.kept, 0)
	end)
end)

helpers.describe("clipboard recorder: what is never kept", function()
	helpers.it("never reads a copy a password manager marked", function()
		local world = desktop()
		world.change({ text = "hunter2", concealed = true })
		helpers.assert_eq(world.reads, 0)
		helpers.assert_eq(#world.kept, 0)
	end)

	helpers.it("drops what it read when a marked copy came meanwhile", function()
		local world = desktop()
		world.during_read = function() world.put({ text = "hunter2", concealed = true }) end
		world.change({ text = "plain" })
		helpers.assert_eq(world.reads, 1)
		helpers.assert_eq(#world.kept, 0)
	end)

	helpers.it("never reads a copy made in a password manager that marks nothing", function()
		local world = desktop()
		world.app = "org.keepassxc.KeePassXC"
		world.change({ text = "hunter2" })
		helpers.assert_eq(world.reads, 0)
		helpers.assert_eq(#world.kept, 0)
	end)

	helpers.it("refuses it when the user left the password manager at once", function()
		local world = desktop()
		world.app = "org.keepassxc.KeePassXC"
		world.put({ text = "hunter2" })
		world.recorder:changed()
		world.app = "org.example.Editor"
		world.wait()
		helpers.assert_eq(#world.kept, 0)
	end)

	helpers.it("does not take a refused password for a copy when a paste gives it back", function()
		local world = desktop()
		world.change({ text = "before" })
		world.app = "org.keepassxc.KeePassXC"
		world.change({ text = "hunter2" })
		world.app = "org.example.Editor"
		OwnUse.borrowed("an expansion")
		world.change({ text = "an expansion" })
		OwnUse.gave_back("hunter2")
		world.change({ text = "hunter2" })
		helpers.assert_eq(#world.kept, 1, "only the first copy")
	end)

	helpers.it("records nothing while the session is locked, and tells the history why", function()
		local world = desktop()
		world.locked = true
		world.change({ text = "behind the lock" })
		helpers.assert_eq(world.reads, 0)
		helpers.assert_eq(#world.kept, 0)
		world.locked = false
		world.change({ text = "after" })
		helpers.assert_eq(#world.kept, 1)
	end)

	helpers.it("tells the history of a password field and of a private window", function()
		local world = desktop()
		world.password = true
		world.change({ text = "typed secret" })
		world.password, world.private = false, true
		world.change({ text = "private" })
		helpers.assert_true(world.kept[1].place.password)
		helpers.assert_true(world.kept[2].place.private)
		local closed = desktop({ no_private = true })
		closed.private = true
		closed.change({ text = "private" })
		helpers.assert_eq(closed.reads, 0)
	end)
end)

helpers.describe("clipboard recorder: Ergopti's own use", function()
	helpers.it("records neither the pasted expansion nor the clipboard given back", function()
		local world = desktop()
		world.change({ text = "mine" })
		OwnUse.borrowed("an expansion")
		world.change({ text = "an expansion" })
		OwnUse.gave_back("mine")
		world.change({ text = "mine" })
		helpers.assert_eq(#world.kept, 1)
	end)

	helpers.it("records a copy too quick to be seen before a paste gave it back", function()
		local world = desktop()
		world.change({ text = "first" })
		OwnUse.borrowed("an expansion")
		OwnUse.gave_back("quick")
		world.change({ text = "quick" })
		helpers.assert_eq(#world.kept, 2)
	end)

	helpers.it("never records what was picked in the history, even given back by a later paste", function()
		local world = desktop()
		OwnUse.wrote("picked")
		world.change({ text = "picked" })
		OwnUse.borrowed("an expansion")
		world.change({ text = "an expansion" })
		OwnUse.gave_back("picked")
		world.change({ text = "picked" })
		helpers.assert_eq(#world.kept, 0)
	end)

	helpers.it("records the user's copy of a text Ergopti wrote, once another copy came", function()
		local world = desktop()
		OwnUse.wrote("shared words")
		world.change({ text = "shared words" })
		world.change({ text = "else" })
		world.change({ text = "shared words" })
		helpers.assert_eq(#world.kept, 2)
	end)

	helpers.it("ignores the answer to its own Ctrl+C, and that answer given back later", function()
		local world = desktop()
		OwnUse.probed(1000)
		world.change({ text = "a selection it read" })
		helpers.assert_eq(world.reads, 0)
		local still_probing = OwnUse.is_probing
		OwnUse.is_probing = function() return false end
		OwnUse.borrowed("an expansion")
		OwnUse.gave_back("a selection it read")
		world.change({ text = "a selection it read" })
		OwnUse.is_probing = still_probing
		helpers.assert_eq(#world.kept, 0)
	end)

	helpers.it("reads again when Ergopti used the clipboard during the read", function()
		local world = desktop()
		world.change({ text = "before" })
		world.during_read = function()
			OwnUse.borrowed("an expansion")
			world.put({ text = "an expansion" })
		end
		world.change({ text = "mine" })
		helpers.assert_eq(#world.kept, 1, "what was read may be the driver's")
		OwnUse.gave_back("mine")
		world.change({ text = "mine" })
		helpers.assert_eq(#world.kept, 2)
	end)
end)
