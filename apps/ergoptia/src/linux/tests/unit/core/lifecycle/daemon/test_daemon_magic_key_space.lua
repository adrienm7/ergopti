--- tests/unit/core/lifecycle/daemon/test_daemon_magic_key_space.lua

--- ==============================================================================
--- MODULE: The Space After The Magic Key In The Running Daemon
--- DESCRIPTION:
--- What the booted daemon does with the space it types after a magic-key
--- expansion (hotstrings.magic_key_space_enabled) where the key callbacks alone do
--- not decide: Enter, which the grab still holds, the dates and @-tags, and the
--- events that end the wait.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local STAR = "★"
local ENTER = { code = 28, key = "enter", mods = {} }
local MAPPINGS = { World.mapping("fb" .. STAR, "Facebook") }

--- Runs a case on a booted daemon with the setting on, in a text editor.
--- @param facts table World facts; `optional` names the dependencies to install.
--- @param body function(world)
local function with_space(facts, body)
	facts.mappings, facts.foreground = MAPPINGS, { appId = "gedit", windowTitle = "notes" }
	local prepare = Optional.with(facts.optional or {})
	facts.prepare = function(world)
		prepare(world)
		-- Typography is off: the rule only asks for its language.
		package.loaded["hotstrings.engine.dynamic.typography.layer"].typed = function() return nil end
		package.loaded["hotstrings.engine.dynamic.typography.typography_settings"].current = function()
			return { language = "fr" }
		end
	end
	World.ready(facts, function(world)
		assert(require("hotstrings.engine.word_reset").adopt_configuration({ hotstrings = { magic_key_space_enabled = true } }))
		body(world)
	end)
end

helpers.describe("Enter after the space of a magic-key expansion", function()
	helpers.it("erases it in the field that held the expansion, then goes through", function()
		with_space({ optional = { "lifecycle" } }, function(world)
			world.type("fb" .. STAR)
			helpers.assert_eq(world.screen, "Facebook ")
			helpers.assert_eq(world.cb.onConsume(ENTER), false, "the application still gets the key")
			helpers.assert_eq(world.screen, "Facebook")
			helpers.assert_eq(world.injected[2].destination, world.injected[1].destination)
			helpers.assert_eq(world.injected[2].private, false, "the log does not call an erased space a secret")
			world.cb.onConsume(ENTER)
			helpers.assert_eq(#world.injected, 2, "the next Enter erases nothing")
		end)
	end)

	helpers.it("erases nothing without the space, with a modifier, or once the caret moved", function()
		with_space({ optional = { "lifecycle" } }, function(world)
			world.type("word")
			world.cb.onConsume(ENTER)
			world.type(" fb" .. STAR)
			world.cb.onConsume({ code = 28, key = "enter", mods = { shift = true } })
			world.cb.onClick(272)
			world.cb.onConsume(ENTER)
			helpers.assert_eq(#world.injected, 1, "only the expansion was typed")
		end)
	end)

	helpers.it("keeps the space when the erase does not land", function()
		with_space({ optional = { "lifecycle" } }, function(world)
			world.type("fb" .. STAR)
			world.injection_result = { ok = false, cleanup_ok = true }
			helpers.assert_eq(world.cb.onConsume(ENTER), false)
			helpers.assert_eq(world.engine:current_buffer(), "Facebook ")
		end)
	end)
end)

helpers.describe("the space after a dynamic hotstring", function()
	--- A date rule that fires on the magic key, as the dynamic engine reports it.
	local function dated(world, text)
		return function(_, ch)
			if ch ~= STAR then return false end
			local space = world.space_after and world.space_after(text) or nil
			world.erase_screen(3)
			world.screen = world.screen .. text .. (space or "")
			return true, { trigger = "dt" .. STAR, replacement = text, h_type = "dynamic", backspace_count = 3,
				is_private = false, space = space }
		end
	end

	helpers.it("is offered to the dynamic engine, and the next sign takes it back", function()
		with_space({ optional = { "lifecycle", "dynamic" } }, function(world)
			local manager = require("hotstrings.engine.dynamic.manager")
			local original = manager.on_trigger
			manager.on_trigger = function(...)
				world.space_after = select(6, ...)
				return original(...)
			end
			world.dynamic_fire = dated(world, "27/12/2026")
			world.type("dt" .. STAR)
			helpers.assert_eq(world.screen, "27/12/2026 ")
			world.type(",")
			helpers.assert_eq(world.screen, "27/12/2026,")
		end)
	end)

	helpers.it("leaves nothing for Enter to erase after a text typed without it", function()
		with_space({ optional = { "lifecycle", "dynamic" } }, function(world)
			world.dynamic_fire = dated(world, "27/12/2026")
			world.type("dt" .. STAR)
			world.cb.onConsume(ENTER)
			helpers.assert_eq(world.screen, "27/12/2026")
		end)
	end)

	helpers.it("is not offered in a field nobody could read", function()
		with_space({ optional = { "lifecycle", "dynamic" }, mode = "window" }, function(world)
			local manager = require("hotstrings.engine.dynamic.manager")
			local offered = "not asked"
			manager.on_trigger = function(...)
				offered = select(6, ...)
				return false
			end
			world.type("dt" .. STAR)
			helpers.assert_eq(offered, nil)
		end)
	end)
end)
