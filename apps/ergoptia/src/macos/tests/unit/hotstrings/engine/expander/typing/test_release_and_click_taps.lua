--- tests/unit/hotstrings/engine/expander/typing/test_release_and_click_taps.lua

--- ==============================================================================
--- MODULE: Keymap Release, Modifier And Click Taps
--- DESCRIPTION:
--- Which releases and modifier edges reach the application, what a click and a
--- pointer movement do, and what the user is told when a feature fails there.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local KEY_A, F19, LEFT_SHIFT = 0, 80, 56
local SHIFT = { shift = true }
local FENCE = { events = { "older" } }
local CONSUMING = { consume_original = true, events = { "older" } }

--- A world whose selftest gate answers `admitted`.
local function with_selftest(admitted, body)
	World.with({ modules = { ["hotstrings.engine.expander.selftest_gate"] = {
		admits = function() return admitted end } } }, body)
end

helpers.describe("keymap releases", function()
	it("returns the fenced output, swallowing a release the fence consumes", function()
		World.with(function(w)
			helpers.assert_eq({ w.up(KEY_A, { fence = CONSUMING }) }, { true, { "older" } })
			helpers.assert_eq({ w.up(KEY_A, { fence = FENCE }) }, { false, { "older" } })
		end)
	end)

	it("swallows the release of a sentinel and of a driver loopback", function()
		World.with(function(w)
			helpers.assert_eq(w.up(F19), true)
			helpers.assert_eq(w.up(KEY_A, { provenance = { loopback = true } }), true)
			helpers.assert_eq(w.up(F19, { provenance = {} }), false)
			helpers.assert_eq(w.up(F19, { status = "unreadable" }), false)
		end)
	end)

	it("follows the selftest key rule for its release", function()
		with_selftest(true, function(w)
			helpers.assert_eq(w.up(KEY_A, { provenance = { selftest = true } }), false)
			helpers.assert_eq(w.up(F19, { provenance = { selftest = true } }), true,
				"an admitted release is read like the user's")
		end)
		with_selftest(false, function(w)
			helpers.assert_eq(w.up(KEY_A, { provenance = { selftest = true } }), true)
		end)
	end)

	--- Releases a key while the named owner raises, then runs the deferred report.
	local function failing_release(module, method, message)
		World.with(function(w)
			local resets = 0
			local owner = require(module)
			owner[method] = function() error("boom") end
			owner.reset = function() resets = resets + 1 end
			helpers.assert_eq(w.up(KEY_A), false)
			local labels = {}
			for _, item in ipairs(w.deferred) do labels[#labels + 1] = item.label end
			w.run_deferred()
			helpers.assert_eq(w.logged("error", message), 1)
			helpers.assert_eq({ resets, labels[1] ~= "" }, { 1, true })
		end)
	end

	it("resets the layout emulation that failed on a release and says so", function()
		failing_release("layouts.engine.registry.emulation", "key_up", "Layout emulation release failed")
	end)

	it("resets a one-shot Shift that failed on a release and says so", function()
		local resets = 0
		World.with({ modules = { ["keyboard.adapters.one_shot_shift"] = { new = function()
			return setmetatable({ key_up = function() error("boom") end,
				reset = function() resets = resets + 1 end },
				{ __index = function() return function() return false end end })
		end } } }, function(w)
			assert(w.keymap.start() == true)
			resets = 0
			helpers.assert_eq(w.up(KEY_A), false)
			w.run_deferred()
			helpers.assert_eq(resets, 1)
			helpers.assert_eq(w.logged("error", "One-shot Shift release failed"), 1)
		end)
	end)
end)

helpers.describe("keymap modifier edges", function()
	it("returns the fenced output, swallowing an edge the fence consumes", function()
		World.with(function(w)
			helpers.assert_eq({ w.edge(LEFT_SHIFT, { flags = SHIFT, fence = CONSUMING }) }, { true, { "older" } })
			helpers.assert_eq({ w.edge(LEFT_SHIFT, { flags = SHIFT, fence = FENCE }) }, { false, { "older" } })
		end)
	end)

	it("follows the selftest key rule for its edge", function()
		with_selftest(true, function(w)
			w.edge(LEFT_SHIFT, { flags = SHIFT, provenance = { selftest = true } })
			helpers.assert_eq(w.keymap.get_shift_side(), "left")
		end)
		with_selftest(false, function(w)
			local consumed, events = w.edge(LEFT_SHIFT,
				{ flags = SHIFT, provenance = { selftest = true }, fence = FENCE })
			helpers.assert_eq({ consumed, events }, { true, { "older" } })
			helpers.assert_eq(w.keymap.get_shift_side(), nil)
		end)
	end)

	it("only returns the fenced output once the keymap is stopped", function()
		World.with(function(w)
			w.keymap.stop()
			helpers.assert_eq({ w.edge(LEFT_SHIFT, { flags = SHIFT, fence = FENCE }) }, { false, { "older" } })
			helpers.assert_eq(w.keymap.get_shift_side(), nil)
		end)
	end)

	it("swallows the edge of a key the layout emulation holds", function()
		World.with(function(w)
			require("layouts.engine.registry.emulation").flags_changed = function() return true end
			helpers.assert_eq({ w.edge(LEFT_SHIFT, { flags = SHIFT, fence = FENCE }) }, { true, { "older" } })
			helpers.assert_eq(w.keymap.get_shift_side(), nil)
		end)
	end)

	it("forgets the held Shift when an edge cannot be read", function()
		World.with(function(w)
			w.edge(LEFT_SHIFT, { flags = SHIFT })
			local consumed, events = w.edge(LEFT_SHIFT, { status = "unreadable", fence = FENCE })
			helpers.assert_eq({ consumed, events }, { false, { "older" } })
			helpers.assert_eq(w.keymap.get_shift_side(), nil)
			w.edge(LEFT_SHIFT, { flags = SHIFT })
			helpers.assert_eq(w.keymap.get_shift_side(), "left", "neither side was left marked down")
		end)
	end)

	it("tells the chord sequences about each modifier edge", function()
		World.with(function(w)
			local seen = {}
			package.loaded["shortcuts.engine.sequences"] = {
				on_flags_changed = function(code) seen[#seen + 1] = code end }
			w.edge(LEFT_SHIFT, { flags = SHIFT })
			helpers.assert_eq(seen, { LEFT_SHIFT })
		end)
	end)
end)

helpers.describe("keymap clicks", function()
	it("returns the fenced output, swallowing a click the fence consumes", function()
		World.with(function(w)
			helpers.assert_eq({ w.pointer("leftMouseDown", { fence = CONSUMING }) }, { true, { "older" } })
		end)
	end)

	it("ignores a click the driver made itself", function()
		World.with(function(w)
			w.type("ab")
			helpers.assert_eq(w.pointer("leftMouseDown", { provenance = {} }), false)
			helpers.assert_eq(w.state.buffer, "ab")
		end)
	end)

	it("keeps the typed text for a click made while paused", function()
		World.with(function(w)
			w.keymap.pause_processing()
			w.state.buffer = "kept"
			helpers.assert_eq({ w.pointer("leftMouseDown", { fence = FENCE }) }, { false, { "older" } })
			helpers.assert_eq(w.state.buffer, "kept")
		end)
	end)

	it("tells the copy watch and the chord sequences that the pointer was used", function()
		local used, pointed = 0, 0
		World.with({ modules = { ["hotstrings.engine.expander.tap_copy"] = { new = function()
			return setmetatable({ activity = function() used = used + 1 end,
				watching = function() return false end },
				{ __index = function() return function() return false end end })
		end } } }, function(w)
			assert(w.keymap.start() == true)
			package.loaded["shortcuts.engine.sequences"] = { on_pointer = function() pointed = pointed + 1 end }
			w.pointer("leftMouseDown")
			helpers.assert_eq({ used, pointed }, { 1, 1 })
		end)
	end)

	it("forgets the text and the undo of the click's old place", function()
		World.with(function(w)
			w.type("ab")
			w.state.undoable = {}
			w.pointer("leftMouseDown")
			helpers.assert_eq({ w.state.buffer, w.state.undoable == nil }, { "", true })
			w.run_deferred()
			helpers.assert_eq(w.asked("reconcile_observation_gap"), 1)
		end)
	end)

	it("makes a focus change after a click a new word", function()
		for enabled, moved in pairs({ [true] = true, [false] = false }) do
			World.with(function(w)
				w.keymap.set_click_resets_word(enabled)
				w.type("ab")
				w.pointer("leftMouseDown")
				w.generation = 1
				w.down(KEY_A, "c")
				helpers.assert_eq(w.state.start_is_word_boundary, moved, tostring(enabled))
			end)
		end
	end)

	it("reports a deferred click reset that fails and recovers as from lost keys", function()
		World.with(function(w)
			w.answers.check_nav_reset = function() error("broken") end
			w.pointer("leftMouseDown")
			local ok, err = pcall(w.run_deferred)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err):find("broken", 1, true) ~= nil, true)
			w.run_timers()
			helpers.assert_eq(w.logged("warn", "keystrokes were missed"), 1)
		end)
	end)
end)

helpers.describe("keymap pointer movement", function()
	--- Whether a pointer event cancels a pending prediction.
	local function cancels(type_name, fields, setup)
		local count
		World.with(function(w)
			w.answers.has_pending_prediction = true
			if setup then setup(w) end
			helpers.assert_eq(w.pointer(type_name, fields), false)
			count = w.asked("note_user_activity")
		end)
		return count == 1
	end

	it("cancels it for every pointer gesture, not for the driver's own", function()
		for _, name in ipairs({ "mouseMoved", "leftMouseDragged", "rightMouseDragged", "otherMouseDragged",
			"scrollWheel" }) do
			helpers.assert_eq(cancels(name), name ~= "mouseMoved", name)
		end
		helpers.assert_eq(cancels("scrollWheel", { owned = true }), false)
	end)

	it("cancels it for a mouse that moved on either axis only", function()
		local moved
		World.with(function(w)
			local properties = hs.eventtap.event.properties
			for _, delta in ipairs({ { 1, 0 }, { 0, 1 }, { 0, 0 } }) do
				w.answers.has_pending_prediction = true
				w.clear()
				w.pointer("mouseMoved", { properties = { [properties.mouseEventDeltaX] = delta[1],
					[properties.mouseEventDeltaY] = delta[2] } })
				moved = w.asked("note_user_activity")
				helpers.assert_eq(moved, (delta[1] + delta[2]) > 0 and 1 or 0, delta[1] .. "," .. delta[2])
			end
		end)
	end)

	it("leaves it alone while paused or stopped", function()
		helpers.assert_eq(cancels("scrollWheel", nil, function(w) w.keymap.pause_processing() end), false)
		helpers.assert_eq(cancels("scrollWheel", nil, function(w) w.keymap.stop() end), false)
	end)
end)
