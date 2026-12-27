--- tests/unit/keyboard/engine/enable_transaction/test_setting_accessors.lua

--- ==============================================================================
--- MODULE: Remap Setting Accessors
--- DESCRIPTION:
--- Each setting the menu writes reaches the settings file and is read back, with
--- the one leaf the user set named and nothing redeployed; a refused save, a
--- value outside the setting's domain and a call before the bridge starts leave
--- the file and the setting in force alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.keyboard.enabled_state_world")
local Cases = require("tests.support.keyboard.remap_setting_cases")

local KEY, COMBO = "left_shift", "left_shift+right_shift"

--- Loads a bridge whose shipped defaults declare one tap-dance slot.
--- @param options table World options.
--- @param body function Receives the world.
local function with_settings(options, body)
	World.with_world(options, function(world)
		Cases.declare_dance_field()
		body(world, world.remap, world.calls)
	end)
end

helpers.describe("a remap setting written from the menu", function()
	helpers.it("is saved with the leaf the user set, read back, and deploys nothing", function()
		with_settings({}, function(_, remap, calls)
			for index, case in ipairs(Cases.CASES) do
				helpers.assert_eq(Cases.read(remap, case), case.reset, case.get)
				helpers.assert_eq(Cases.write(remap, case), true, case.set)
				helpers.assert_eq(Cases.read(remap, case), case.value, case.get)
				helpers.assert_eq(calls.save, index, case.set)
				helpers.assert_eq(case.saved(calls.saved_payloads[index]), case.value, case.set)
				helpers.assert_eq(calls.saved_intents[index],
					case.leaf and { leaves = { [case.leaf] = true } } or false, case.set)
			end
			helpers.assert_eq(calls.build + calls.deploy, 0, "the caller regenerates once it is ready")
			helpers.assert_eq(remap.get_enabled(), true)
		end)
	end)

	helpers.it("keeps the previous value when the save is refused", function()
		with_settings({ save_succeeds = false }, function(_, remap)
			for _, case in ipairs(Cases.CASES) do
				helpers.assert_eq(Cases.write(remap, case), false, case.set)
				helpers.assert_eq(Cases.read(remap, case), case.reset, case.get)
			end
		end)
	end)

	helpers.it("is refused by name before the bridge starts", function()
		with_settings({ skip_init = true }, function(world, remap, calls)
			for _, case in ipairs(Cases.CASES) do
				helpers.assert_eq(Cases.write(remap, case), false, case.set)
				helpers.assert_eq(Cases.read(remap, case), case.early, case.get)
				helpers.assert_eq(world.logged("error", "'" .. case.set .. "' called before M.init()"), 1)
				helpers.assert_eq(world.logged("error", "'" .. case.get .. "' called before M.init()"), 1)
			end
			for name, neutral in pairs({ claims_tap = false, has_tap_dance = false, get_mod_combos_enabled = false }) do
				helpers.assert_eq(remap[name](KEY), neutral, name)
				helpers.assert_eq(world.logged("error", "'" .. name .. "' called before M.init()"), 1)
			end
			helpers.assert_eq(remap.get_nav_layer(), {})
			helpers.assert_eq(world.logged("error", "'get_nav_layer' called before M.init()"), 1)
			local edited = false
			helpers.assert_eq(remap.edit_document(function() edited = true end), false)
			helpers.assert_eq(edited, false)
			helpers.assert_eq(world.logged("error", "'edit_document' called before M.init()"), 1)
			helpers.assert_eq(calls.save, 0)
		end)
	end)
end)

helpers.describe("a remap setting outside its domain", function()
	helpers.it("is refused, named in the log, and nothing is written", function()
		local not_a_number = 0 / 0
		local refused = {
			set_tap_timeout = { 0.5, 250.5, "250", true, not_a_number, math.huge },
			set_tap_hold_timeout = { 0, -5, 0.5, "250", true, math.huge },
			set_lone_modifier_tap_max_ms = { -5, 0.5, "250", math.huge },
			set_sticky_timeout = { -5, 0.5, "250", math.huge },
			set_simultaneous_threshold = { 0, -5, 0.5, "70", math.huge },
			set_tap_holds_enabled = { "on", 1 },
			set_key_combinations_enabled = { "on", 1 },
			set_close_other_instances = { "on", 1 },
		}
		with_settings({}, function(world, remap, calls)
			for _, case in ipairs(Cases.CASES) do
				for _, value in ipairs(refused[case.set] or {}) do
					local label = case.set .. " " .. tostring(value)
					local lines = world.logged("error", case.set)
					helpers.assert_eq(Cases.write(remap, case, value), false, label)
					helpers.assert_eq(Cases.read(remap, case), case.reset, label)
					helpers.assert_eq(world.logged("error", case.set), lines + 1, label)
					if type(value) == "number" and case.set:find("_enabled") == nil and value ~= 1 then
						helpers.assert_true(world.logged("error", "'" .. tostring(value) .. "'") > 0, label)
					end
				end
			end
			helpers.assert_eq(calls.save, 0)
		end)
	end)

	helpers.it("names why a delay is refused", function()
		with_settings({}, function(world, remap)
			for _, name in ipairs({ "set_tap_hold_timeout", "set_simultaneous_threshold" }) do
				remap[name]("fast")
				helpers.assert_eq(world.logged("error", name .. ": value 'fast' refused (nil)"), 0, "a reason is given")
				helpers.assert_eq(world.logged("error", name .. ": value 'fast' refused ("), 1)
			end
			remap.set_tap_timeout(KEY, "fast")
			helpers.assert_eq(world.logged("error", "set_tap_timeout: value 'fast' refused (nil)"), 0)
		end)
	end)

	helpers.it("is admitted up to its declared bounds and no further", function()
		with_settings({}, function(_, remap)
			local bounds = {
				{ function(value) return remap.set_simultaneous_threshold(value) end, 1, 1000 },
				{ function(value) return remap.set_tap_hold_timeout(value) end, 1, 10000 },
				{ function(value) return remap.set_tap_timeout(KEY, value) end, 1, 10000 },
			}
			for index, bound in ipairs(bounds) do
				helpers.assert_eq({ bound[1](bound[2]), bound[1](bound[3]), bound[1](bound[3] + 1) },
					{ true, true, false }, "bound " .. index)
			end
		end)
	end)

	helpers.it("a tap-dance slot no file declares is refused", function()
		with_settings({}, function(world, remap, calls)
			helpers.assert_eq(remap.set_dance_slot(KEY, "sextuple_tap", "copy"), false)
			helpers.assert_eq(world.logged("error", "'sextuple_tap' is no tap-dance slot"), 1)
			helpers.assert_eq(calls.save, 0)
		end)
	end)

	helpers.it("no chord runs a one-shot Shift", function()
		with_settings({}, function(world, remap, calls)
			for _, action in ipairs({ "one_shot_shift", "sticky_shift" }) do
				helpers.assert_eq(remap.set_combo_combo_action(COMBO, action), false)
				helpers.assert_eq(remap.get_combo_combo_action(COMBO), "none")
				helpers.assert_eq(world.logged("warn", "'" .. COMBO .. "': the action '" .. action .. "' cannot run"), 1)
			end
			helpers.assert_eq(calls.save, 0)
		end)
	end)
end)

helpers.describe("the slots of one key or combination", function()
	helpers.it("a shared delay of zero or less gives the key back to the general delay", function()
		with_settings({}, function(_, remap, calls)
			for _, inherited in ipairs({ 0, -40 }) do
				remap.set_tap_timeout(KEY, 1)
				helpers.assert_eq(remap.get_tap_timeout(KEY), 1)
				helpers.assert_eq(remap.set_tap_timeout(KEY, inherited), true)
				helpers.assert_nil(remap.get_tap_timeout(KEY))
				helpers.assert_nil(calls.saved_payloads[#calls.saved_payloads].tap_hold_config[KEY].timeout_ms)
			end
			remap.set_tap_timeout(KEY, 1)
			helpers.assert_eq(remap.set_tap_timeout(KEY, nil), true)
			helpers.assert_nil(remap.get_tap_timeout(KEY))
			helpers.assert_nil(remap.get_tap_timeout("caps_lock"))
		end)
	end)

	helpers.it("each write keeps the other slots", function()
		with_settings({}, function(_, remap, calls)
			remap.set_combo_tap_action(COMBO, "escape")
			remap.set_combo_hold_action(COMBO, "shift")
			remap.set_combo_combo_action(COMBO, "copy")
			local function saved() return calls.saved_payloads[#calls.saved_payloads].mod_combos_config[COMBO] end
			helpers.assert_eq(saved(), { tap = "escape", hold = "shift", combo = "copy" })
			remap.set_combo_tap_action(COMBO, "paste")
			helpers.assert_eq(saved(), { tap = "paste", hold = "shift", combo = "copy" })
			remap.set_combo_hold_action(COMBO, "none")
			helpers.assert_eq(saved(), { tap = "paste", hold = "none", combo = "copy" })
			remap.set_combo_combo_action("other+pair", "copy")
			helpers.assert_eq(calls.saved_payloads[#calls.saved_payloads].mod_combos_config["other+pair"],
				{ tap = "none", hold = "none", combo = "copy" })
		end)
	end)

	helpers.it("only a tap or a tap dance takes the taps of a key", function()
		with_settings({}, function(_, remap)
			helpers.assert_eq({ remap.claims_tap(KEY), remap.has_tap_dance(KEY) }, { false, false })
			remap.set_hold_action(KEY, "shift")
			helpers.assert_eq({ remap.claims_tap(KEY), remap.has_tap_dance(KEY) }, { false, false })
			remap.set_dance_slot(KEY, Cases.DANCE_FIELD, "copy")
			helpers.assert_eq({ remap.claims_tap(KEY), remap.has_tap_dance(KEY) }, { true, true })
			remap.set_dance_slot(KEY, Cases.DANCE_FIELD, "none")
			remap.set_tap_action(KEY, "escape")
			helpers.assert_eq({ remap.claims_tap(KEY), remap.has_tap_dance(KEY) }, { true, false })
		end)
	end)

	helpers.it("the navigation layer is refused as a hold while its file cannot be created", function()
		with_settings({}, function(world, remap, calls)
			local folder = package.loaded["settings.engine.paths"].get_config_dir
			package.loaded["settings.engine.paths"].get_config_dir = function() return "/nowhere/remap" end
			helpers.assert_eq(remap.set_hold_action(KEY, "layer"), false)
			helpers.assert_eq(remap.set_dance_slot(KEY, Cases.DANCE_FIELD, "layer"), false)
			helpers.assert_eq(remap.set_combo_hold_action(COMBO, "layer"), false)
			package.loaded["settings.engine.paths"].get_config_dir = folder
			helpers.assert_eq(calls.save, 0)
			helpers.assert_eq(remap.get_hold_action(KEY), "none")
			helpers.assert_eq(world.logged("error", "Key hold refused"), 2)
			helpers.assert_eq(world.logged("error", "Combination hold refused"), 1)
		end)
	end)
end)

helpers.describe("an edit of the tables other windows own", function()
	local RELAYED = "keyboard.engine.runtime.relayed_actions"

	--- Loads a bridge whose saves hand the edited document over as the file does.
	--- @param body function Receives the world, the document and `built`, the state
	---   the next build of the rules reads.
	local function with_document(body)
		helpers.with_stub_scope({ RELAYED }, function() with_settings({}, function(world, remap, calls)
			-- The keys relayed through Hammerspoon need its own native timers.
			package.loaded[RELAYED] = { provide = function() end, wanted = function() return false end,
				sync = function() return true end, stop = function() return true end,
				follow_ai_switch = function() return function() end end }
			local document = {}
			local save = world.config.save_user_config
			world.config.save_user_config = function(state, ...)
				if state.edit_document then state.edit_document(document) end
				return save(state, ...)
			end
			calls.lease_phase = "prepared"
			body(world, document, function()
				local state
				package.loaded["keyboard.engine.runtime.generator"].build_karabiner_json = function(given)
					state = given
					return nil, "read only"
				end
				remap.regenerate()
				return assert(state, "the build must run")
			end)
		end) end)
	end

	helpers.it("is held for the next build of the rules once it is saved", function()
		with_document(function(world, document, built)
			helpers.assert_nil(built().home_row)
			helpers.assert_eq(world.remap.edit_document(function(edited)
				edited.keyboards = { built_in = { keys = { ShiftLeft = { tap_action = "copy" } } } }
				edited.home_row = { enabled = true }
			end), true)
			helpers.assert_eq(document.home_row, { enabled = true }, "the file's own document is edited")
			helpers.assert_eq(built().home_row.enabled, true)
			helpers.assert_eq(built().keyboards_apart.built_in.keys.left_shift.tap, "copy")
		end)
	end)

	helpers.it("is dropped when the save is refused", function()
		with_document(function(world, _, built)
			world.calls.set_save_succeeds(false)
			helpers.assert_eq(world.remap.edit_document(function(edited) edited.home_row = { enabled = true } end), false)
			helpers.assert_nil(built().home_row)
			helpers.assert_nil(built().keyboards_apart)
		end)
	end)
end)
