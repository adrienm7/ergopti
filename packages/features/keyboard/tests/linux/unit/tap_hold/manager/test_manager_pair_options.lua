--- tests/unit/keyboard/tap_hold/manager/test_manager_pair_options.lua

--- ==============================================================================
--- MODULE: Pairs That Change While The Hook Lets The Engine Go (Linux)
--- DESCRIPTION:
--- Taking an engine out of the hook runs the hook's own code, which may change
--- what the manager was about to install. The manager then installs nothing and
--- says so. Options it did not make are never vouched for.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")
local replace = World.replace

local PAIR = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'
local CHORD = '[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n'
local CHANGED = "managed pair getter or loaded catalogue changed"
local GONE = "original managed pair constructor required"

--- Pauses nothing, but takes the engine out and back: `change` runs once, when
--- the hook lets it go.
local function while_leaving(s, world, change)
	local undo
	world.install = function(engine)
		if engine == nil and change then
			local once = change
			change = nil
			undo = once()
		end
		return true
	end
	local ok, answer = pcall(s.manager.set_paused, false)
	world.install = nil
	if undo then undo() end
	return ok, tostring(answer)
end

local function leaving_cases()
	helpers.it("installs no pairs whose source or keys changed as the engine left", function()
		World.session({ config = PAIR }, function(s, world)
			local loaded, own = s.manager.configuration_snapshot().loaded, s.owner.engine_options
			for _, change in ipairs({
				{ "getter", function() return replace(s.owner, "engine_options", function(...) return own(...) end) end },
				{ "metatable", function() setmetatable(s.owner, {}); return function() setmetatable(s.owner, nil) end end },
				{ "catalogue", function() return replace(loaded.catalog[1], "id", "other") end },
				{ "keys", function() return replace(loaded.keys, "invented", {}) end },
				{ "hold picker", function() return replace(loaded.hold_picker, "modifiers", {}) end },
			}) do
				local ok, why = while_leaving(s, world, change[2])
				helpers.assert_eq({ change[1], ok, why:sub(-#CHANGED) }, { change[1], false, CHANGED })
				helpers.assert_eq(s.manager.set_paused(false), true, "after " .. change[1])
			end
		end)
	end)

	helpers.it("installs no pairs once the pair source itself was withdrawn", function()
		World.session({ config = PAIR }, function(s, world)
			local snapshot = s.manager.configuration_snapshot()
			local ok, why = while_leaving(s, world, function()
				assert(s.manager.restore_configuration({ loaded = snapshot.loaded, one_shot = snapshot.one_shot }))
			end)
			helpers.assert_eq({ ok, why:sub(-#GONE) }, { false, GONE })
			helpers.assert_eq({ s.manager.restore_configuration(snapshot), s.manager.is_active() }, { true, true })
		end)
	end)
end

local function vouching_cases()
	helpers.it("vouches for no options over a configuration that answers for itself, nor with a nameless chord", function()
		World.session({ config = PAIR .. CHORD, public_chords = true }, function(s, world)
			local manager, options = s.manager, world.pair.options
			local loaded = manager.configuration_snapshot().loaded
			local function vouched() return manager.managed_pair_options_current(s.owner, options) end
			helpers.assert_eq(vouched(), true)
			setmetatable(loaded, {})
			local seen = vouched()
			setmetatable(loaded, nil)
			helpers.assert_eq({ seen, vouched() }, { false, true })
			local restore = replace(options.chords, "extra", "")
			seen = vouched()
			restore()
			helpers.assert_eq({ seen, vouched() }, { false, true })
			for _, given in ipairs({ 3, {}, { chords = {} }, { chords = 3 }, setmetatable({ chords = {} }, {}) }) do
				helpers.assert_eq(manager.managed_pair_options_current(s.owner, given), false)
			end
			manager._reset_for_test()
			helpers.assert_eq(vouched(), false)
		end)
	end)
end

local function replaced_cases()
	helpers.it("vouches for the options of the source in force, and again for a restored one", function()
		World.session({ config = PAIR .. CHORD, public_chords = true }, function(s, world)
			local manager, first = s.manager, { owner = s.owner, options = world.pair.options }
			local snapshot = manager.configuration_snapshot()
			assert(manager.reload())
			local second = { owner = manager.configuration_snapshot().combinations, options = world.pair.options }
			local function vouched()
				local answers = {}
				for _, owner in ipairs({ first.owner, second.owner }) do
					for _, options in ipairs({ first.options, second.options }) do
						answers[#answers + 1] = manager.managed_pair_options_current(owner, options)
					end
				end
				return answers
			end
			helpers.assert_eq(vouched(), { false, false, false, true })
			assert(manager.restore_configuration(snapshot))
			first.options = world.pair.options
			helpers.assert_eq(vouched(), { true, false, false, false })
		end)
	end)
end

helpers.describe("tap-hold manager: a change while an engine leaves (manager-pair-options)", leaving_cases)
helpers.describe("tap-hold manager: the pair options it vouches for (manager-pair-options)", vouching_cases)
helpers.describe("tap-hold manager: options of a replaced source (manager-pair-options)", replaced_cases)
