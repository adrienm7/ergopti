--- tests/unit/platform/input/keyboard_hook/lifecycle/test_device_pinned.lua

--- ==============================================================================
--- MODULE: A Device The User Named
--- DESCRIPTION:
--- A device given with --device is the only one the capture may ever read. The
--- check waits for that exact node when it goes away, refuses it when the
--- kernel gave its number to something else, and opens it again on its return.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local NAMED, OTHER, MOUSE = "/dev/input/event4", "/dev/input/event1", "/dev/input/event7"
local SLOT = "keyboard:" .. NAMED

--- Runs a body over a hook pinned to the named device.
--- @param options table
--- @param body function
local function pinned(options, body)
	options.start = options.start or {}
	options.start.device, options.start.pinned = NAMED, true
	options.keyboards = { OTHER }
	Session.run(options, body)
end

helpers.describe("keyboard hook: a pinned device", function()

	helpers.it("is never swapped for the device the finder prefers", function()
		pinned({}, function(w)
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.happened(), {})
			helpers.assert_eq({ w.reader.is_open(SLOT), w.reader.is_open("keyboard:" .. OTHER) }, { true, false })
		end)
	end)

	helpers.it("is followed by the finder when it is not pinned", function()
		for _, not_pinned in ipairs({ false, "yes" }) do
			Session.run({ keyboards = { OTHER }, start = { device = NAMED, pinned = not_pinned } }, function(w)
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq({ w.reader.is_open(SLOT), w.reader.is_open("keyboard:" .. OTHER) }, { false, true })
			end)
		end
	end)

	helpers.it("is waited for while it is away or something else, and said once", function()
		for _, why in ipairs({ "available", "kind" }) do
			pinned({}, function(w)
				w.refused[why][NAMED] = true
				helpers.assert_eq({ w.check(), w.check(), w.lines("warn") }, { true, true, 1 }, why)
				helpers.assert_eq({ w.happened(), w.hook.isRunning() }, { {}, true }, why .. ": nothing is swapped in")
				w.refused[why] = {}
				w.type(NAMED, { 30, 1 })
				w.happened()
				helpers.assert_eq(w.check(), true, why)
				helpers.assert_eq(w.happened(), { "emit 30:0", "retire " .. SLOT, "open " .. SLOT, "grab " .. SLOT, "xkb reset" },
					why .. ": the old descriptor reads nothing any more, so the node is opened again")
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.happened(), {}, why .. ": once")
				w.refused[why][NAMED] = true
				helpers.assert_eq({ w.check(), w.lines("warn") }, { true, 2 }, why .. ": a new absence is news")
			end)
		end
	end)

end)

helpers.describe("keyboard hook: what a pinned device is checked for", function()

	helpers.it("is asked the question of the running mode", function()
		for observe, question in pairs({ [false] = "interceptable ", [true] = "key " }) do
			pinned({ observe = observe }, function(w)
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.validated, { question .. NAMED })
			end)
		end
	end)

	helpers.it("ends the capture when nothing can tell what the node is", function()
		pinned({}, function(w)
			w.finder.is_interceptable_key_device = nil
			helpers.assert_eq(w.check(), false)
			helpers.assert_true(w.lines("error") >= 1)
			helpers.assert_eq({ w.hook.isRunning(), w.reader.is_open(SLOT) }, { false, false })
		end)
	end)

	helpers.it("still follows the mice, when someone listens", function()
		for listens, open in pairs({ [true] = true, [false] = false }) do
			pinned({ start = { onClick = listens and function() end or nil } }, function(w)
				w.pointers = { MOUSE }
				helpers.assert_eq(w.check(), true)
				helpers.assert_eq(w.reader.is_open("pointer:" .. MOUSE), open)
			end)
		end
	end)

	helpers.it("lets the engine and the held keys go before it opens again", function()
		pinned({ engine = function(w) return Session.engine(w, { [58] = 29 }) end }, function(w)
			w.type(NAMED, { 58, 1 })
			w.refused.available[NAMED] = true
			w.check()
			w.refused.available = {}
			w.happened()
			helpers.assert_eq(w.check(), true)
			helpers.assert_eq(w.happened(), { "engine release 1", "xkb 29:0", "emit 29:0", "engine activate",
				"retire " .. SLOT, "open " .. SLOT, "grab " .. SLOT, "xkb reset" })
		end)
	end)

end)
