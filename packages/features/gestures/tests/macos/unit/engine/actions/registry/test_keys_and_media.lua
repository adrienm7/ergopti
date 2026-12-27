--- tests/unit/gestures/engine/actions/registry/test_keys_and_media.lua

--- ==============================================================================
--- MODULE: What each key and media action presses
--- DESCRIPTION:
--- Every direction of every axis and every single action that ends in a key
--- press, a media key or a deferred key, against the exact keys that reach the
--- system, and what an axis answers when the system refuses them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("tests.support.gestures.registry_fixture")
local eq = helpers.assert_eq

-- Axis -> what its previous and next directions press, and whether a longer
-- swipe repeats it.
local KEY_AXES = {
	tabs = { "ctrl+shift:tab", "ctrl:tab", true },
	char = { ":left", ":right", true },
	char_sel = { "shift:left", "shift:right", true },
	line_arrow = { ":up", ":down", true },
	line_sel = { "shift:up", "shift:down", true },
	words = { "alt:left", "alt:right", true },
	words_sel = { "shift+alt:left", "shift+alt:right", true },
	windows = { "cmd+shift:`", "cmd:`", false },
	spaces = { "ctrl:123", "ctrl:124", false },
	paragraphs = { "alt:up", "alt:down", true },
	document = { "cmd:up", "cmd:down", false },
}

local MEDIA_AXES = {
	volume = { "SOUND_DOWN", "SOUND_UP", true },
	brightness = { "BRIGHTNESS_DOWN", "BRIGHTNESS_UP", true },
	tracks = { "PREVIOUS", "NEXT", false },
}

-- Axis -> the label and the keys of each direction, pressed after the callback.
local DEFERRED_AXES = {
	lines = { { "line up", "alt:up" }, { "line down", "alt:down" }, true },
	line_bounds = { { "line start", "cmd:left" }, { "line end", "cmd:right" }, false },
}

--- The media key posts since the last call, « MUTE down ».
local function take_posts(calls)
	local out = {}
	for index, post in ipairs(calls.system_key_posts) do
		out[index] = post.key .. (post.is_down and " down" or " up")
		calls.system_key_posts[index] = nil
	end
	return out
end

--- Fires the one deferred key and returns its label, delay, parent and keys.
local function take_deferred(world)
	eq(#world.calls.after, 1, "one deferred key")
	eq(world.take_keys(), {}, "nothing is pressed inside the callback")
	local entry = table.remove(world.calls.after)
	entry.callback()
	return { label = entry.label, delay = entry.delay, parent = entry.parent, keys = world.take_keys() }
end

helpers.describe("axis actions", function()
	Registry.it("press the keys of the direction swiped", function(open)
		local world = open()
		for name, axis in pairs(KEY_AXES) do
			for index, go_next in ipairs({ false, true }) do
				eq(world.axis(name, go_next), true, name)
				eq(world.take_keys(), { axis[index] }, name)
			end
			eq(world.actions.is_scalable(name), axis[3], name .. " repeats on a longer swipe")
		end
	end)

	Registry.it("press the media key of the direction swiped, down then up", function(open)
		local world = open()
		for name, axis in pairs(MEDIA_AXES) do
			for index, go_next in ipairs({ false, true }) do
				eq(world.axis(name, go_next), true, name)
				eq(take_posts(world.calls), { axis[index] .. " down", axis[index] .. " up" }, name)
			end
			eq(world.actions.is_scalable(name), axis[3], name .. " repeats on a longer swipe")
		end
	end)

	Registry.it("leave the callback before moving by line", function(open)
		local world = open()
		for name, axis in pairs(DEFERRED_AXES) do
			for index, go_next in ipairs({ false, true }) do
				eq(world.axis(name, go_next), true, name)
				eq(take_deferred(world), { label = axis[index][1], delay = 0, parent = "gestures",
					keys = { axis[index][2] } }, name)
			end
			eq(world.actions.is_scalable(name), axis[3], name .. " repeats on a longer swipe")
		end
	end)

	Registry.it("say a refused brightness key or line move was not done", function(open)
		local world = open({ system_key_post_mode = "false", prepare_mode = "false" })
		for _, name in ipairs({ "brightness", "lines", "line_bounds" }) do
			for _, go_next in ipairs({ false, true }) do
				eq(world.axis(name, go_next), false, name .. " was refused")
			end
		end
	end)
end)

helpers.describe("single key actions", function()
	Registry.it("press what the macOS catalogue declares, once each", function(open)
		local world = open()
		local rows = require("_generated.gesture_emit_actions")
		helpers.assert_true(#rows >= 20, "the generated rows must be there")
		for _, row in ipairs(rows) do
			world.run(row.id)
			eq(world.take_keys(), { table.concat(row.mods, "+") .. ":" .. row.key }, row.id)
		end
	end)

	Registry.it("move one desktop and show the desktop", function(open)
		local world = open()
		world.run("space_prev")
		world.run("space_next")
		eq(world.run("show_desktop"), true)
		eq(world.take_keys(), { "ctrl:123", "ctrl:124", "cmd:160" },
			"160 is the Mission Control key: Command with it is Show Desktop")
	end)

	Registry.it("press nothing for none", function(open)
		local world = open()
		eq(world.run("none"), nil)
		eq(world.take_keys(), {})
		world.expect_quiet()
	end)

	Registry.it("defer the line moves under the parent that asked", function(open)
		local world = open()
		for action, expected in pairs({
			line_up = { "line up", "alt:up" }, line_down = { "line down", "alt:down" },
			line_start = { "line start", "cmd:left" }, line_end = { "line end", "cmd:right" },
		}) do
			for binding, parent in pairs({ [Registry.GESTURE] = "gestures", [Registry.KEYBOARD] = "shortcut_bindings" }) do
				eq(world.run(action, binding), true, action)
				eq(take_deferred(world), { label = expected[1], delay = 0, parent = parent, keys = { expected[2] } }, action)
			end
		end
	end)
end)

helpers.describe("media actions", function()
	Registry.it("post their own media key, down then up", function(open)
		local world = open()
		for action, key in pairs({ vol_up = "SOUND_UP", vol_down = "SOUND_DOWN", mute = "MUTE",
			track_play = "PLAY", track_next = "NEXT", track_prev = "PREVIOUS" }) do
			world.run(action)
			eq(take_posts(world.calls), { key .. " down", key .. " up" }, action)
		end
	end)

	Registry.it("answer whether the brightness key was taken", function(open)
		for mode, answer in pairs({ ["true"] = true, ["false"] = false }) do
			local world = open({ system_key_post_mode = mode })
			for action, key in pairs({ brightness_up = "BRIGHTNESS_UP", brightness_down = "BRIGHTNESS_DOWN" }) do
				eq(world.run(action), answer, action)
				eq(take_posts(world.calls), { key .. " down", key .. " up" }, action)
			end
		end
	end)
end)
