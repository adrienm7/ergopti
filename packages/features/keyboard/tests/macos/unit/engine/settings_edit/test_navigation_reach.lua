--- tests/unit/keyboard/engine/settings_edit/test_navigation_reach.lua

--- ==============================================================================
--- MODULE: Which Settings Reach The Navigation Layer
--- DESCRIPTION:
--- The layer's keys are claimed only when a deployed key or combination can
--- enter the layer. Switching Karabiner on compiles before it saves: the
--- inventory follows that one acknowledged save, and no other write.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.navigation_inventory_fixture"] = nil
local Fixture = require("tests.support.keyboard.navigation_inventory_fixture")
local set, meta = Fixture.set, Fixture.meta

local CANDIDATE = "# switched on\n"





helpers.describe("the navigation layer's keys", function()
	helpers.it("are claimed only when a deployed binding enters the layer", function()
		local function only(binding) return { left_pair = binding } end
		local layer = { tap = "none", hold = "layer" }
		local cases = {
			hold = { true, {} },
			tap = { true, { tap_hold_config = { left_shift = { tap = "layer", hold = "copy" } } } },
			nothing = { false, { tap_hold_config = {} } },
			leaves_it = { false, { tap_hold_config = { left_shift = { tap = "leave", hold = "copy" } } } },
			unknown_action = { false, { tap_hold_config = { left_shift = { tap = "from_the_future" } } } },
			karabiner_off = { false, { enabled = false } },
			keys_off = { false, { tap_holds_enabled = false } },
			right_command_with_keys_off = { true, { tap_holds_enabled = false, tap_hold_config = { right_command = layer } } },
			pair_tap = { true, { mod_combos_config = only({ tap = "layer" }) } },
			pair_hold = { true, { mod_combos_config = only({ hold = "layer" }) } },
			pair_chord = { true, { mod_combos_config = only({ combo = "layer" }) } },
			pair_unknown = { false, { mod_combos_config = { elsewhere = { tap = "layer" } } } },
			pair_else = { false, { mod_combos_config = only({ tap = "copy", hold = "leave", combo = "copy" }) } },
			pairs_off = { false, { key_combinations_enabled = false,
				mod_combos_config = only({ tap = "layer", hold = "layer", combo = "layer" }) } },
			chords_off = { false, { mod_combos_enabled = false, mod_combos_config = only({ combo = "layer" }) } },
			chords_off_tap = { true, { mod_combos_enabled = false, mod_combos_config = only({ tap = "layer" }) } },
			mirrored_chord = { false, { combo_symmetric = true, mod_combos_config = { right_pair = { combo = "layer" } } } },
			mirrored_tap = { true, { combo_symmetric = true, mod_combos_config = { right_pair = { tap = "layer" } } } },
			mirror_off = { true, { mod_combos_config = { right_pair = { combo = "layer" } } } },
			first_half = { true, { combo_symmetric = true, mod_combos_config = only({ combo = "layer" }) } },
			hidden = { false, { mod_combos_config = only({ tap = "layer", hold = "layer", combo = "layer" }) }, true },
		}
		Fixture.with_inventory(function(desk)
			for name, case in pairs(cases) do
				local put_back = {}
				if case[2].mod_combos_config then put_back[1] = set(desk.state, "tap_hold_config", {}) end
				for field, value in pairs(case[2]) do put_back[#put_back + 1] = set(desk.state, field, value) end
				if case[3] then put_back[#put_back + 1] = set(desk.remap.MOD_COMBOS[1], "menu_hidden", true) end
				local inventory = desk.capture()
				helpers.assert_eq(inventory.codes, case[1] and Fixture.CODES or {}, name)
				helpers.assert_eq(inventory.current(), true, name)
				for index = #put_back, 1, -1 do put_back[index]() end
			end
		end)
	end)

	helpers.it("are not given when a fact changes while they are worked out", function()
		Fixture.with_inventory(function(desk)
			desk.capture()
			local Binding = require("keyboard.engine.runtime.key_binding")
			local fields = Binding.action_fields
			Binding.action_fields = function() desk.nav.current = false; return fields() end
			local inventory = desk.remap.capture_configured_navigation_inventory()
			Binding.action_fields = fields
			helpers.assert_nil(inventory)
		end)
	end)
end)

--- Compiles while Karabiner is being switched on, then saves the switch.
--- @param desk table
--- @param change table|nil `start`, `begun`, `saved` and `committed`: a step made at that moment.
--- @return table|nil record The compilation still owned after the save.
local function switch_on(desk, change)
	change = change or {}
	local ports, step = desk.ports, nil
	desk.state.enabled = false
	desk.source = { status = "ok", content = "# off\n" }
	desk.nav = { current = true, sealed = true }
	local transaction = { kind = "enabling" }
	desk.transaction = transaction
	local leave = desk.force("_enabled_transition", transaction)
	step = change.start and change.start(desk)
	local frame = desk.prepare()
	if step then step() end
	desk.frame = frame
	step = change.begun and change.begun(desk, transaction)
	local owner = ports.begin_enable_save(change.asks and change.asks(transaction) or transaction)
	desk.owner = owner
	if step then step() end
	local receipt = { path = desk.path, candidate = CANDIDATE, verify_absence = true,
		source = { status = "ok", content = "# off\n" } }
	transaction.file = receipt
	local call = { owner, transaction, ports.save, ports.write, true, receipt }
	step = change.saved and change.saved(desk, call)
	ports.finish_enable_save(table.unpack(call, 1, 6))
	if step then step() end
	desk.source = { status = "ok", content = CANDIDATE }
	desk.state.enabled, transaction.committed = true, true
	step = change.committed and change.committed(desk, transaction, receipt)
	ports.commit_enabled(transaction)
	if step then step() end
	leave()
	return ports.record
end

helpers.describe("switching Karabiner on", function()
	helpers.it("hands the compiled layer over to the acknowledged save", function()
		Fixture.with_inventory(function(desk)
			local record = switch_on(desk)
			helpers.assert_type(record, "table")
			desk.ports.settle(record, true)
			local inventory = desk.remap.capture_configured_navigation_inventory()
			helpers.assert_eq(inventory.codes, Fixture.CODES)
			helpers.assert_eq(inventory.current(), true)
			desk.source.content = "# off\n"
			helpers.assert_eq(inventory.current(), false, "the saved file is the reference now")
			desk.source.content = CANDIDATE
			desk.state.enabled = false
			helpers.assert_eq(inventory.current(), false, "and the switch is on")
		end)
	end)

	helpers.it("works from a folder without settings too", function()
		Fixture.with_inventory(function(desk)
			local record = switch_on(desk, {
				start = function() desk.source = { status = "absent" } end,
				committed = function(_, _, receipt) receipt.source = { status = "absent" } end,
			})
			helpers.assert_type(record, "table")
			helpers.assert_eq(record.current(), true)
		end)
	end)

	helpers.it("offers its save only to the transaction that compiled", function()
		local cases = {
			no_compilation = { begun = function(desk) return set(desk.ports, "record", nil) end },
			other_transaction = { asks = function() return { kind = "enabling" } end },
			superseded = { begun = function(desk) return desk.force("_enabled_transition", { kind = "enabling" }) end },
			aborting = { begun = function(_, transaction) return set(transaction, "kind", "enable-aborting") end },
			committed = { begun = function(_, transaction) return set(transaction, "committed", true) end },
			already_on = { begun = function(desk)
				desk.frame.settings.enabled, desk.state.enabled = true, true
				return function() desk.frame.settings.enabled, desk.state.enabled = false, false end
			end },
			stale = { begun = function(desk) return set(desk.nav, "current", false) end },
			unreadable = { begun = function(desk) return set(desk.hooks, "read", function() error("no disk") end) end },
			replaced = { begun = function(desk)
				local frame, current = desk.frame, desk.frame.current
				frame.current = function() local answer = current(); desk.ports.record = {}; return answer end
				return function() frame.current = current end
			end },
			compiled_while_switching_off = { start = function(desk) return set(desk.transaction, "kind", "disabling") end },
			compiled_while_on = { start = function(desk) return set(desk.state, "enabled", true) end },
		}
		Fixture.with_inventory(function(desk)
			for name, change in pairs(cases) do
				switch_on(desk, change)
				helpers.assert_nil(desk.owner, name)
				helpers.assert_true(switch_on(desk) == desk.frame, name .. " was the only obstacle")
				helpers.assert_true(desk.owner == desk.frame, name)
			end
			helpers.assert_nil(desk.ports.begin_enable_save(nil), "no transaction owns a save")
			desk.ports.record = nil
			helpers.assert_nil(desk.ports.begin_enable_save(nil))
		end)
	end)
end)

helpers.describe("the save that switches Karabiner on", function()
	helpers.it("takes only the exact acknowledged save", function()
		local function argument(index, value)
			return { saved = function(_, call) call[index] = value end }
		end
		local cases = {
			no_owner = { saved = function(_, call) call[1] = nil end }, other_owner = argument(1, {}),
			other_transaction = argument(2, { kind = "enabling" }),
			other_save = argument(3, function() end), other_write = argument(4, function() end),
			refused = argument(5, false), truthy = argument(5, 1), other_receipt = argument(6, {}),
			superseded = { saved = function(desk) return desk.force("_enabled_transition", {}) end },
			aborting = { saved = function(desk) return set(desk.transaction, "kind", "enable-aborting") end },
			committed_before = { saved = function(desk) return set(desk.transaction, "committed", true) end },
			other_module = { saved = function() return set(package.loaded, "keyboard.engine", {}) end },
		}
		Fixture.with_inventory(function(desk)
			for name, change in pairs(cases) do
				helpers.assert_nil(switch_on(desk, change), name)
				helpers.assert_type(switch_on(desk), "table", name .. " was the only obstacle")
			end
		end)
	end)

	helpers.it("follows the save only while its receipt and its file agree", function()
		local function receipt_with(field, value)
			return { committed = function(_, _, receipt) return set(receipt, field, value) end }
		end
		local function state_with(make)
			return { committed = function(desk, transaction, receipt) return make(desk, transaction, receipt) end }
		end
		local function loaded(answer)
			return state_with(function(desk)
				return set(desk, "loaded", function(path) return answer(desk, path) end)
			end)
		end
		local function source(path, status, content) return { path = path, status = status, content = content } end
		local cases = {
			superseded = state_with(function(desk) return desk.force("_enabled_transition", { kind = "enabling" }) end),
			aborting = state_with(function(_, transaction) return set(transaction, "kind", "enable-aborting") end),
			not_committed = state_with(function(_, transaction) return set(transaction, "committed", 1) end),
			other_file = state_with(function(_, transaction, receipt) return set(transaction, "file", Fixture.clone(receipt)) end),
			no_file = state_with(function(_, transaction) return set(transaction, "file", nil) end),
			receipt_meta = state_with(function(_, _, receipt) return meta(receipt) end),
			source_meta = state_with(function(_, _, receipt) return meta(receipt.source) end),
			place = receipt_with("path", "/elsewhere"), candidate = receipt_with("candidate", nil),
			absence = receipt_with("verify_absence", nil), cleanup = receipt_with("publication_cleanup", function() end),
			source_word = receipt_with("source", "ok"),
			source_status = receipt_with("source", { status = "absent", content = "# off\n" }),
			source_content = receipt_with("source", { status = "ok", content = "# other\n" }),
			was_on = state_with(function(desk) return set(desk.frame.settings, "enabled", true) end),
			still_off = state_with(function(desk) return set(desk.state, "enabled", false) end),
			layer = state_with(function(desk) return set(desk.nav, "current", false) end),
			layer_truthy = state_with(function(desk) return set(desk.nav, "current", 1) end),
			unsealed = state_with(function(desk) return set(desk.nav, "sealed", false) end),
			raised = loaded(function() error("unreadable") end),
			absent = loaded(function(desk, path) return desk.state, "absent", source(path, "ok", CANDIDATE) end),
			no_source = loaded(function(desk) return desk.state, "ok" end),
			other_place = loaded(function(desk) return desk.state, "ok", source("/other", "ok", CANDIDATE) end),
			other_status = loaded(function(desk, path) return desk.state, "ok", source(path, "absent", CANDIDATE) end),
			other_bytes = loaded(function(desk, path) return desk.state, "ok", source(path, "ok", "# other\n") end),
			other_settings = loaded(function(desk, path)
				local other = Fixture.clone(desk.state)
				other.combo_symmetric = true
				return other, "ok", source(path, "ok", CANDIDATE)
			end),
		}
		Fixture.with_inventory(function(desk)
			for name, change in pairs(cases) do
				helpers.assert_nil(switch_on(desk, change), name)
				helpers.assert_type(switch_on(desk), "table", name .. " was the only obstacle")
			end
		end)
	end)
end)

helpers.describe("a change while Karabiner is switched on", function()
	helpers.it("refuses a change seen by one read of the saved file", function()
		Fixture.with_inventory(function(desk)
			local function glimpse(make)
				return function()
					local put_back
					desk.hooks.config = function() put_back = make() end
					desk.hooks.path = function() if put_back then put_back(); put_back = nil end end
					return function() desk.hooks = {} end
				end
			end
			local cases = {
				settings = function() return set(desk.state, "combo_symmetric", true) end,
				layer = function() return set(desk.nav, "current", false) end,
				record = function() return set(desk.ports, "record", {}) end,
			}
			for name, make in pairs(cases) do
				local load = desk.loaded
				local before = Fixture.clone(desk.state)
				before.enabled = true
				desk.loaded = function(path)
					if desk.source.content ~= CANDIDATE then return desk.state, "ok", { path = path, status = "ok", content = desk.source.content } end
					return before, "ok", { path = path, status = "ok", content = CANDIDATE }
				end
				local record = switch_on(desk, { committed = glimpse(make) })
				desk.loaded = load
				helpers.assert_nil(record and record.current and record or nil, name)
			end
		end)
	end)

	helpers.it("leaves another compilation alone", function()
		Fixture.with_inventory(function(desk)
			local record = switch_on(desk)
			desk.ports.commit_enabled({ kind = "enabling" })
			helpers.assert_true(desk.ports.record == record)
			desk.ports.record = nil
			desk.ports.commit_enabled({ kind = "enabling" })
			helpers.assert_nil(desk.ports.record)
			local successor = {}
			local owned = switch_on(desk, { committed = function()
				desk.hooks.config = function() desk.ports.record = successor; error("superseded") end
				return function() desk.hooks = {} end
			end })
			helpers.assert_true(owned == successor, "a successor brought in meanwhile stays")
		end)
	end)
end)
