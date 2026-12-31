--- tests/unit/menu/ui/shortcuts/test_scope_owners.lua

--- ==============================================================================
--- MODULE: Shortcuts Scope — Owner Contract
--- DESCRIPTION:
--- Drives the runtime ports shortcuts/ui/menu/scope.lua hands the scoped
--- preference transaction, over owners that answer from memory: what a restore
--- or a clear applies to each owner, when it refuses, and what it leaves alone.
--- The persisted, composed behavior is test_scope.lua's.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.shortcuts.scope_owners_desk")

local KEY = require("settings._generated.keys").KEY

--- One case over a fresh scope and fresh owners.
local function case(name, body)
	helpers.it(name, function() Desk.run(body) end)
end

--- Asserts that a call raises an error naming this text.
local function raises(call, text)
	local ok, detail = pcall(call)
	helpers.assert_eq(ok, false, "expected a refusal naming " .. text)
	helpers.assert_true(tostring(detail):find(text, 1, true) ~= nil, tostring(detail))
end

--- Captures, then applies rows; answers what apply answered.
local function apply(world, rows)
	world.ports.runtime.capture()
	return world.ports.runtime.apply({}, rows)
end

local function row(section, key, value) return { section = section, key = key, value = value } end
local function deleted(section, key) return { section = section, key = key, delete = true } end

helpers.describe("the Shortcuts scope's runtime owners", function()
	case("refuses to be built without its admission and script acquisition", function(world)
		local Scope = require("shortcuts.ui.menu.scope")
		for _, missing in ipairs({ "start_script_control", "idle" }) do
			local options = world.options()
			options[missing] = nil
			raises(function() Scope.new(options) end, "needs script-control acquisition and menu admission owners")
		end
	end)

	case("hands the transaction its caller's options as the Shortcuts scope", function(world)
		helpers.assert_eq(world.ports.scope, "shortcuts")
		helpers.assert_eq(world.ports.demotion_feature, "shortcuts")
		helpers.assert_eq(world.ports.path, "config.toml")
	end)

	for name, spoil in pairs({
		["a busy menu"] = function(world) world.idle = false end,
		["a pause in transition"] = function(world) world.pause_pending = true end,
		["a binding pause debt"] = function(world) world.pause_debt = true end,
	}) do
		case("captures nothing over " .. name, function(world)
			spoil(world)
			raises(world.ports.runtime.capture, "shortcut scope has unsettled ownership")
		end)
	end

	case("captures nothing when an owner does not say whether it is started", function(world)
		world.bindings.is_started = function() return nil end
		raises(world.ports.runtime.capture, "shortcut native ownership is ambiguous")
	end)

	case("captures nothing when bindings and keyboard disagree", function(world)
		world.keyboard_started = false
		raises(world.ports.runtime.capture, "shortcut children have inconsistent native posture")
	end)

	case("captures nothing when a key does not say whether it is on", function(world)
		world.bindings.is_enabled = function() return nil end
		raises(world.ports.runtime.capture, "shortcut preference posture is unavailable")
	end)

	case("captures the loaded tap keys, the defaulted keys and the CapsWord in force", function(world)
		local snapshot = world.ports.runtime.capture()
		helpers.assert_eq(snapshot.native.tap_keys, { number_row_left = "send_text" })
		helpers.assert_eq(snapshot.native.keys, { ctrl_g = true, ctrl_h = false })
		helpers.assert_eq(snapshot.state.caps_word_idle, 5, "the running CapsWord, not the menu's copy")
		helpers.assert_eq(snapshot.native.url, "https://example.test")
		helpers.assert_eq(snapshot.native.master, true)
		helpers.assert_eq(snapshot.native.script_started, true)
	end)
end)

helpers.describe("the rows the Shortcuts scope applies", function()
	case("applies every declared row to its owner and publishes the state", function(world)
		world.state.shortcut_keys, world.state.script_control_shortcuts = nil, nil
		world.state.personal_shortcuts = nil
		helpers.assert_eq(apply(world, {
			row(KEY.GESTURES_ACTION_PARAMETERS, "keyboard__primary_a__send_text", "typed"),
			row(KEY.SHORTCUTS_KEYBOARD, "primary_a", "open_url"),
			row(KEY.SHORTCUTS_TAP_KEYS, "number_row_left", "open_url"),
			row(KEY.SHORTCUTS_KEYS, "ctrl_g", false),
			row(KEY.SHORTCUTS_KEYS, "ctrl_h", true),
			row(KEY.SHORTCUTS_SCRIPT_CONTROL, "script_altgr_enter", "none"),
			row(KEY.SHORTCUTS_SCRIPT_CONTROL, "chords_enabled", false),
			row("shortcuts", require("settings._generated.keys").LEAF.CHATGPT_URL, "https://new.test"),
			row("shortcuts.personal", "mine", false),
			row("shortcuts.caps_word.pointer", "click", false),
			row("shortcuts.caps_word.keys", "arrows", false),
			row(KEY.SHORTCUTS_CAPS_WORD, "idle_timeout_seconds", 9),
		}), true)
		helpers.assert_eq(world.assignments.primary_a, "open_url")
		helpers.assert_eq(world.claims.primary_a, true)
		helpers.assert_eq(world.taps_actions.number_row_left, "open_url")
		helpers.assert_eq(world.enabled, { ctrl_g = false, ctrl_h = true, fixed = true })
		helpers.assert_eq(world.script_actions.script_altgr_enter, "none")
		helpers.assert_eq(world.chords, false)
		helpers.assert_eq(world.url, "https://new.test")
		helpers.assert_eq(world.state.chatgpt_url, "https://new.test")
		helpers.assert_eq(world.state.shortcut_keys, { ctrl_g = false, ctrl_h = true })
		helpers.assert_eq(world.state.script_control_enabled, false)
		helpers.assert_eq(world.state.script_control_shortcuts, { script_altgr_enter = "none" })
		helpers.assert_eq(world.state.personal_shortcuts, { mine = false })
		helpers.assert_eq(world.state.caps_word_pointer, { click = false })
		helpers.assert_eq(world.state.caps_word_keys, { arrows = false })
		helpers.assert_eq(world.state.caps_word_idle, 9)
		helpers.assert_eq(world.state.caps_word_terminators, { "." })
		helpers.assert_eq(world.state.shortcuts, true)
		helpers.assert_eq(world.state.shortcut_keys, world.caps.applied[#world.caps.applied].shortcut_keys)
		helpers.assert_eq(#world.deferred, 0, "no sequence row, no sequence reload")
	end)

	case("publishes each state field the scope owns", function(world)
		world.state.shortcuts, world.state.chatgpt_url = false, "stale"
		world.state.shortcut_keys = { stale = true }
		world.ports.runtime.capture()
		local snapshot = { native = world.ports.runtime.capture().native, state = {
			shortcuts = true, chatgpt_url = "u", shortcut_keys = { a = true }, script_control_enabled = false,
			script_control_shortcuts = { b = "none" }, personal_shortcuts = { c = true }, caps_word_idle = 1,
			caps_word_terminators = { "!" }, caps_word_pointer = { d = true }, caps_word_keys = { e = true },
		} }
		helpers.assert_eq(world.ports.runtime.restore(snapshot), true)
		helpers.assert_eq(world.state, snapshot.state)
	end)

	case("gives a deleted row its default, and a deleted physical slot none", function(world)
		world.assignments.physical_1, world.claims.physical_1 = "send_text", true
		helpers.assert_eq(apply(world, {
			deleted(KEY.SHORTCUTS_KEYBOARD, "physical_1"),
			deleted(KEY.SHORTCUTS_KEYBOARD, "primary_a"),
			deleted(KEY.SHORTCUTS_TAP_KEYS, "number_row_left"),
		}), true)
		helpers.assert_nil(world.assignments.physical_1)
		helpers.assert_nil(world.claims.primary_a)
		helpers.assert_nil(world.assignments.primary_a)
		helpers.assert_eq(world.taps_actions.number_row_left, "default of shortcuts.tap_keys.number_row_left")
	end)

	case("refuses when a deleted physical slot still runs an action", function(world)
		world.keyboard.get_action = function(id)
			return id == "physical_1" and "send_text" or world.assignments[id]
		end
		helpers.assert_eq(apply(world, { deleted(KEY.SHORTCUTS_KEYBOARD, "physical_1") }), false)
	end)
end)

helpers.describe("what the Shortcuts scope starts again", function()
	case("turns the whole feature off without resuming or restarting anything", function(world)
		helpers.assert_eq(apply(world, { row("shortcuts", "enabled", false) }), true)
		helpers.assert_eq(world.state.shortcuts, false)
		helpers.assert_eq(world.bindings_started, false)
		helpers.assert_eq(world.resumed, nil)
	end)

	case("leaves a stopped script control stopped", function(world)
		world.script_started = false
		helpers.assert_eq(apply(world, {}), true)
		helpers.assert_eq(world.script_started, false)
		helpers.assert_eq(world.started_script, 0)
	end)

	case("resumes the bindings with the candidate configuration and claims", function(world)
		helpers.assert_eq(apply(world, { row(KEY.SHORTCUTS_KEYBOARD, "primary_a", "open_url") }), true)
		helpers.assert_eq(world.resumed.reason, "feature_toggle")
		helpers.assert_eq(world.resumed.configuration.shortcuts.keyboard.primary_a, "open_url")
		helpers.assert_eq(world.resumed.claims.primary_a, true)
		helpers.assert_eq(world.paused_reason, "feature_toggle")
	end)

	for _, section in ipairs({ KEY.SHORTCUTS_SEQUENCE_SETTINGS, KEY.SHORTCUTS_SEQUENCES }) do
		case("reads the sequences again after a " .. section .. " row", function(world)
			helpers.assert_eq(apply(world, { row(section, "leader", "x") }), true)
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_eq(world.deferred[1].delay, 0)
			helpers.assert_eq(world.reloaded, 0, "after the scope has written config.toml")
			world.deferred[1].fn()
			helpers.assert_eq(world.reloaded, 1)
		end)
	end
end)

helpers.describe("the candidates the Shortcuts scope refuses", function()
	for name, bad in pairs({
		["scope key has no native binding owner: ghost"] = row(KEY.SHORTCUTS_KEYS, "ghost", true),
		["CapsWord scope row has no settings owner: ghost"] = row(KEY.SHORTCUTS_CAPS_WORD, "ghost", 1),
		["shortcut scope has no runtime owner: shortcuts.ghost"] = row("shortcuts", "ghost", 1),
		["invalid script action in scope candidate"] = row(KEY.SHORTCUTS_SCRIPT_CONTROL, "script_altgr_enter", "ghost"),
		["invalid script chords switch in scope candidate"] = row(KEY.SHORTCUTS_SCRIPT_CONTROL, "chords_enabled", "yes"),
	}) do
		case("refuses a candidate: " .. name, function(world)
			raises(function() apply(world, { bad }) end, name)
			helpers.assert_eq(#world.log, 0, "no owner is touched")
		end)
	end

	case("refuses a script action that is not text", function(world)
		world.assignable = function() return true end
		raises(function() apply(world, { row(KEY.SHORTCUTS_SCRIPT_CONTROL, "script_altgr_enter", 3) }) end,
			"invalid script action in scope candidate")
	end)

	case("keeps a script action it declares no default for as it runs", function(world)
		world.script_actions.foreign = "ghost"
		helpers.assert_eq(apply(world, {}), true)
		helpers.assert_eq(world.script_actions.foreign, "ghost")
	end)

	case("touches no native owner when CapsWord refuses the candidate", function(world)
		world.caps.refuse = true
		helpers.assert_eq(apply(world, {}), false)
		helpers.assert_eq(#world.log, 0)
	end)

	for _, refusal in ipairs(Desk.NATIVE_REFUSALS) do
		case("refuses and restores CapsWord when " .. refusal.name, function(world)
			world.state.shortcut_keys = { untouched = true }
			refusal.spoil(world)
			helpers.assert_eq(apply(world, {
				row(KEY.SHORTCUTS_KEYS, "ctrl_h", true),
				row(KEY.SHORTCUTS_SCRIPT_CONTROL, "script_altgr_enter", "none"),
				row(KEY.SHORTCUTS_CAPS_WORD, "idle_timeout_seconds", 9),
			}), false)
			helpers.assert_eq(world.state.shortcut_keys, { untouched = true })
			helpers.assert_eq(world.caps.applied[#world.caps.applied].caps_word_idle, 5)
		end)
	end

	case("restores a snapshot, and says when CapsWord or an owner refuses it", function(world)
		local snapshot = world.ports.runtime.capture()
		world.url = "https://changed.test"
		world.caps.refuse = true
		helpers.assert_eq(world.ports.runtime.restore(snapshot), false)
		helpers.assert_eq(world.url, "https://changed.test")
		world.caps.refuse = false
		world.refuse.set_url = true
		helpers.assert_eq(world.ports.runtime.restore(snapshot), false)
		world.refuse.set_url = nil
		helpers.assert_eq(world.ports.runtime.restore(snapshot), true)
		helpers.assert_eq(world.url, "https://example.test")
	end)
end)

helpers.describe("the Shortcuts scope transaction and groups", function()
	case("lists the keyboard and registered personal paths as its own", function(world)
		local config = world.ports.transaction_factory({})
		helpers.assert_true(config.gestures == world.gestures)
		helpers.assert_eq(config.owned_paths(), { "shortcuts.keyboard.primary_a" })
		world.personal_initialised = true
		helpers.assert_eq(config.owned_paths(), { "shortcuts.keyboard.primary_a", "shortcuts.personal.mine" })
		helpers.assert_eq(config.owned_paths(), { "shortcuts.keyboard.primary_a", "shortcuts.personal.mine" },
			"the keyboard owner's own list is not grown")
	end)

	case("leaves the key combinations to the remap engine", function(world)
		local all = world.ports.transaction_factory({})
		helpers.assert_eq(all.select(KEY.MOD_COMBOS), false)
		helpers.assert_eq(all.select(KEY.MOD_COMBOS .. ".a"), false)
		helpers.assert_eq(all.select(KEY.CATEGORY_ENABLED_KEY_COMBINATIONS), false)
		helpers.assert_eq(all.select(KEY.MOD_COMBOS .. "_other"), true)
		helpers.assert_eq(all.select("shortcuts.enabled"), true)
		local narrowed = world.ports.transaction_factory({ select = function(path) return path == "a" end })
		helpers.assert_eq(narrowed.select("a"), true)
		helpers.assert_eq(narrowed.select("b"), false)
		helpers.assert_eq(narrowed.select(KEY.MOD_COMBOS), false)
	end)

	case("owns a physical slot's parameter only when the keyboard describes it", function(world)
		local config = world.ports.transaction_factory({})
		helpers.assert_eq(config.parameter_name_owned("keyboard", "physical_1"), true)
		helpers.assert_eq(config.parameter_name_owned("keyboard", "physical_9"), false)
		helpers.assert_nil(config.parameter_name_owned("keyboard", "primary_a"))
		helpers.assert_nil(config.parameter_name_owned("script", "physical_1"))
	end)

	case("preserves obsolete parents on a full reset, not on a narrowed one", function(world)
		world.ports.transaction_factory({}).prepare_rows("source", { "rows" })
		helpers.assert_true(world.prepared[1].containers == world.containers)
		helpers.assert_eq(world.prepared[1].source, "source")
		world.ports.transaction_factory({ select = function() return true end }).prepare_rows("source", {})
		helpers.assert_nil(world.prepared[2].containers)
	end)

	case("narrows a keyboard group to its slots and their parameters", function()
		local Scope = require("shortcuts.ui.menu.scope")
		local select = Scope.keyboard_group_rows({ "primary_a" }, function(slot) return "keyboard__" .. slot end)
		helpers.assert_eq(select("shortcuts.keyboard.primary_a"), true)
		helpers.assert_eq(select("shortcuts.keyboard.primary_ab"), false)
		helpers.assert_eq(select("gestures.action_parameters.keyboard__primary_a__send_text"), true)
		helpers.assert_eq(select("gestures.action_parameters.keyboard__primary_ab__send_text"), false)
	end)

	case("refuses a keyboard group without slots or identity", function()
		local Scope = require("shortcuts.ui.menu.scope")
		local identity = function(slot) return slot end
		local needs = "a keyboard group scope needs its slots and their binding identity"
		raises(function() Scope.keyboard_group_rows("a", identity) end, needs)
		raises(function() Scope.keyboard_group_rows({}, identity) end, needs)
		raises(function() Scope.keyboard_group_rows({ "a" }, nil) end, needs)
		for _, slot in ipairs({ "", 3 }) do
			raises(function() Scope.keyboard_group_rows({ slot }, identity) end,
				"keyboard group slot ids must be strings")
		end
	end)
end)
