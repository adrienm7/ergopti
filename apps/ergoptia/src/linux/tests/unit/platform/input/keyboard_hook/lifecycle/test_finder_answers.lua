--- tests/unit/platform/input/keyboard_hook/lifecycle/test_finder_answers.lua

--- ==============================================================================
--- MODULE: What The Device Finder Can Answer
--- DESCRIPTION:
--- The finder that lists every device may be missing, fail or answer only half.
--- The capture then follows the single keyboard and the single mouse the finder
--- names, and it waits, never ends, while nothing can be found at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, MOUSE, PAD = "/dev/input/event1", "/dev/input/event2", "/dev/input/event7", "/dev/input/event8"
local FINDER = "hotstrings.engine.device_finder"
local HEARD = { onClick = function() end }

local function raise() error("controlled finder failure", 0) end

--- The devices open now, sorted.
local function open_devices(w)
	local open = {}
	for slot in pairs(w.kernel) do open[#open + 1] = slot end
	table.sort(open)
	return open
end

--- A finder port answering these values.
local function answering(...)
	local answer, count = { ... }, select("#", ...)
	return function() return unpack(answer, 1, count) end
end

helpers.describe("device finder: when it cannot list every device", function()

	helpers.it("follows the one keyboard and the one mouse it names", function()
		local lists = {
			["it raises"] = raise, ["it has no list"] = false, ["it lists no keyboards"] = answering(nil, { PAD }),
			["it lists no mice"] = answering({ LEFT }, nil), ["it answers a text"] = answering("one", "two"),
		}
		for label, list in pairs(lists) do
			Session.run({ pointers = { MOUSE }, start = HEARD }, function(w)
				w.finder.find_devices = list or nil
				w.finder.find_keyboard, w.finder.find_pointer = answering(RIGHT), answering(PAD)
				helpers.assert_eq(w.check(), true, label)
				helpers.assert_eq(open_devices(w), { "keyboard:" .. RIGHT, "pointer:" .. PAD }, label)
			end)
		end
	end)

	helpers.it("does without the one it does not name", function()
		for _, named in ipairs({ "find_keyboard", "find_pointer", "neither" }) do
			for _, silent in ipairs({ true, false }) do
				Session.run({ pointers = { MOUSE }, start = HEARD }, function(w)
					w.finder.find_devices = nil
					if silent then w.finder.find_keyboard, w.finder.find_pointer = answering(nil), answering(nil) end
					if named ~= "neither" then w.finder[named] = answering(named == "find_keyboard" and RIGHT or PAD) end
					helpers.assert_eq(w.check(), true, named)
					local expected = { find_keyboard = { "keyboard:" .. RIGHT }, find_pointer = { "keyboard:" .. LEFT, "pointer:" .. PAD },
						neither = { "keyboard:" .. LEFT } }
					helpers.assert_eq(open_devices(w), expected[named], named)
				end)
			end
		end
	end)

	helpers.it("waits when the finder itself cannot be loaded", function()
		Session.run({}, function(w)
			local loaded, preloaded = package.loaded[FINDER], package.preload[FINDER]
			package.loaded[FINDER], package.preload[FINDER] = nil, raise
			local answer = w.check()
			package.loaded[FINDER], package.preload[FINDER] = loaded, preloaded
			helpers.assert_eq({ answer, w.hook.isRunning(), open_devices(w) }, { true, true, { "keyboard:" .. LEFT } })
		end)
	end)

end)

helpers.describe("device finder: the mice beside a device the user named", function()

	--- Starts on the named device; the finder's list of mice is `list`.
	local function named(list, pointer)
		local open
		Session.run({ idle = true, start = { onClick = HEARD.onClick, device = LEFT } }, function(w)
			w.finder.find_pointers, w.finder.find_pointer = list or nil, pointer
			helpers.assert_eq(w.hook.start(w.start_options), true)
			open = open_devices(w)
		end)
		return open
	end

	helpers.it("are the ones it lists, or the one it names", function()
		local with_pad = { "keyboard:" .. LEFT, "pointer:" .. PAD }
		helpers.assert_eq(named(answering({ PAD }), answering(MOUSE)), with_pad)
		for label, list in pairs({ ["it raises"] = raise, ["it has no list"] = false, ["it answers a text"] = answering("one") }) do
			helpers.assert_eq(named(list, answering(PAD)), with_pad, label)
		end
	end)

	helpers.it("are none when it names none", function()
		for _, pointer in ipairs({ false, answering(nil), "a name" }) do
			helpers.assert_eq(named(false, pointer or nil), { "keyboard:" .. LEFT })
		end
	end)

end)

helpers.describe("device check: a set that did not change", function()

	helpers.it("asks for no new lease on any device", function()
		Session.run({ pointers = { MOUSE }, start = HEARD }, function(w)
			local leases = 0
			w.on.capture_source_owner = function(capture, slot) leases = leases + 1; return capture(slot) end
			helpers.assert_eq({ w.check(), leases }, { true, 0 })
		end)
	end)

end)
