--- tests/unit/keyboard/engine/settings_edit/test_copy_taps.lua

--- ==============================================================================
--- MODULE: Copying The Taps Of The Combinations To Their Chords
--- DESCRIPTION:
--- « Copy the taps to the chords » starts from the file as it is now, not from
--- the settings in memory: the remap owns the edit before it reads that file,
--- and writes it only while nothing moved meanwhile, neither the file's place
--- nor the bridge.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")
local COMBO = Fixture.COMBO

local LABEL = "Tap-to-combo propagation"

local function deploys(on_done)
	on_done(true, "ready")
	return true
end

--- What the fresh file gives: every value differs from the user's.
local function plan(changes)
	local prepared = {
		path = Fixture.SETTINGS,
		changes = 4,
		mod_combos_config = { [COMBO] = { tap = "paste", hold = "none", combo = "paste" } },
		mod_combos_enabled = false,
		settings = { simultaneous_threshold_ms = 66, combo_symmetric = false },
	}
	for name, value in pairs(changes or {}) do prepared[name] = value end
	return prepared
end

--- Chooses what the copy ports answer and records what they receive.
local function use_copy(desk, prepare, publish)
	desk.published = {}
	desk.config.prepare_copy_taps_to_chords = function(...)
		desk.prepared = { ... }
		return prepare(desk)
	end
	desk.config.publish_copy_taps_to_chords = function(...)
		desk.published[#desk.published + 1] = { ... }
		return publish(desk, ...)
	end
end

--- Runs a body over a desk with these copy ports.
local function with_copy(prepare, publish, body)
	Fixture.with_desk(function(desk)
		use_copy(desk, prepare, publish)
		body(desk)
	end)
end

--- @return any accepted, table received
local function copy(desk)
	local on_done, received = desk.outcomes()
	return desk.remap.copy_tap_actions_to_combos(on_done), received
end

local function accepts() return true end





helpers.describe("copying the taps to the chords", function()
	helpers.it("puts the fresh combinations in force and leaves the keys", function()
		with_copy(function() return plan() end, accepts, function(desk)
			desk.regenerate_answers = { deploys }
			local accepted, received = copy(desk)
			helpers.assert_eq(accepted, true)
			Fixture.assert_outcome(received, { true, "ready", 4 })
			helpers.assert_eq(desk.prepared[3], Fixture.SETTINGS)
			helpers.assert_eq({ desk.published[1][1], desk.published[1][2] }, { plan(), Fixture.SETTINGS })
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings({
				mod_combos_config = plan().mod_combos_config, mod_combos_enabled = false,
				simultaneous_threshold_ms = 66, combo_symmetric = false,
			}))
			helpers.assert_eq(#desk.saves, 0, "the copy has a writer of its own")
			desk.regenerate_answers = { deploys }
			desk.remap.copy_tap_actions_to_combos(function() error("the window closed") end)
			helpers.assert_eq(desk.logged("error", LABEL, "the window closed"), 1)
		end)
	end)

	helpers.it("owns the edit before it reads the file", function()
		local during
		with_copy(function(desk)
			during = { desk.remap.settings_pending(), desk.remap.set_tap_hold_timeout(333),
				desk.remap.retry_settings_recovery(), desk.remap.revoke("quit") }
			return plan()
		end, accepts, function(desk)
			helpers.assert_eq(copy(desk), true)
			helpers.assert_eq(during, { true, false, false, false })
			helpers.assert_eq(desk.logged("error", "Karabiner setting mutation refused", "'copy-source-preparation'"), 1)
			helpers.assert_eq(desk.logged("error", LABEL, "'copy-source-preparation'"), 1)
		end)
	end)

	helpers.it("is refused when the file gives no plan, or the bridge stops meanwhile", function()
		local sources = {
			raised = function() error("unreadable") end,
			no_plan = function() return nil end,
			word = function() return "plan" end,
			stopped = function(desk) desk.force("_running", false); return plan() end,
			stopping = function(desk) desk.force("_shutdown_requested", true); return plan() end,
			taken_over = function(desk) desk.force("_bulk_settings_transaction", nil); return plan() end,
		}
		Fixture.each(sources, function(desk, name, source)
			use_copy(desk, source, accepts)
			local accepted, received = copy(desk)
			helpers.assert_eq(accepted, false, name)
			Fixture.assert_outcome(received, { false, "copy-source-refused", 0 }, name)
			helpers.assert_eq(#desk.published, 0, name)
			helpers.assert_eq(desk.remap.settings_pending(), false, name)
			helpers.assert_eq(desk.regenerations, 0, name)
		end)
	end)

	helpers.it("leaves another owner that took over while the file was read", function()
		local other = { label = "another edit", phase = "candidate-regeneration-pending" }
		with_copy(function(desk) desk.force("_bulk_settings_transaction", other); return plan() end, accepts, function(desk)
			local _, received = copy(desk)
			Fixture.assert_outcome(received, { false, "copy-source-refused", 0 })
			helpers.assert_eq(desk.remap.settings_pending(), true)
		end)
	end)
end)

helpers.describe("a copy of the taps that fails", function()
	helpers.it("is refused when its changes cannot be counted", function()
		with_copy(function()
			local prepared = plan()
			prepared.changes = nil
			return setmetatable(prepared, { __index = function() error("no count") end })
		end, accepts, function(desk)
			local accepted, received = copy(desk)
			helpers.assert_eq(accepted, false)
			Fixture.assert_outcome(received, { false, "candidate-construction-failed", 0 })
			helpers.assert_eq(desk.remap.settings_pending(), false)
			helpers.assert_eq(#desk.published, 0)
		end)
	end)

	helpers.it("is not in force when its write is refused", function()
		local writes = {
			refused = function() return false end,
			truthy = function() return 1 end,
			raised = function() error("no volume") end,
			undone = function(desk) return table.unpack(Fixture.published(desk, false)(), 1, 3) end,
		}
		Fixture.each(writes, function(desk, name, publish)
			use_copy(desk, function() return plan() end, publish)
			local accepted, received = copy(desk)
			helpers.assert_eq(accepted, false, name)
			Fixture.assert_outcome(received, { false, "candidate-persistence-failed", 4 }, name)
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings(), name)
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE, name)
			helpers.assert_eq(desk.regenerations, 0, name)
		end)
	end)

	helpers.it("gives the exact file back when its deploy fails", function()
		with_copy(function() return plan() end, function(desk)
			return table.unpack(Fixture.published(desk, true)(), 1, 3)
		end, function(desk)
			desk.regenerate_answers = { function(on_done) on_done(false, "worker-lost"); return true end, deploys }
			local _, received = copy(desk)
			Fixture.assert_outcome(received, { false, "worker-lost", 4 })
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE)
			helpers.assert_eq(#desk.saves, 0)
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings())
		end)
	end)
end)

helpers.describe("the writer of the copied chords", function()
	helpers.it("lets its writer publish only while nothing moved", function()
		local moved = {
			{ "_running", false }, { "_shutdown_requested", true }, { "_enabled_preflight", {} },
			{ "_enabled_transition", {} }, { "_bulk_settings_transaction", {} },
		}
		local checked = false
		with_copy(function() return plan() end, function(desk, _, _, admitted)
			local paths = package.loaded["settings.engine.paths"]
			local get = paths.get
			helpers.assert_eq(admitted(), true)
			for _, change in ipairs(moved) do
				local put_back = desk.force(change[1], change[2])
				local asked = 0
				paths.get = function(...) asked = asked + 1; return get(...) end
				helpers.assert_eq(admitted(), false, change[1])
				helpers.assert_eq(asked, 0, change[1] .. ": the place is not even looked up")
				put_back()
				-- The same change while the place of the file is being looked up.
				paths.get = function(...) put_back = desk.force(change[1], change[2]); return get(...) end
				helpers.assert_eq(admitted(), false, change[1])
				put_back()
			end
			paths.get = function() return "/moved/tap_hold.toml" end
			helpers.assert_eq(admitted(), false)
			paths.get = get
			helpers.assert_eq(admitted(), true)
			checked = true
			return true
		end, function(desk)
			desk.regenerate_answers = { deploys }
			local accepted = copy(desk)
			helpers.assert_eq({ accepted, checked }, { true, true })
		end)
	end)
end)

helpers.describe("the owner of the remap edits", function()
	helpers.it("refuses an edit that changes nothing it can call", function()
		Fixture.with_desk(function(desk)
			local _, apply = Fixture.upvalue(desk.remap.clear_combo_binding, "apply_bulk_settings_transaction")
			local on_done, received = desk.outcomes()
			helpers.assert_eq(apply("An edit", nil, on_done), false)
			Fixture.assert_outcome(received, { false, "invalid-mutator", 0 })
			helpers.assert_eq(desk.logged("error", "An edit refused an invalid settings mutator"), 1)
			helpers.assert_eq(#desk.saves, 0)
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)
end)
