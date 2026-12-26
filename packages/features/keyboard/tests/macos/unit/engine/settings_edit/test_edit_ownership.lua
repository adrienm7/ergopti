--- tests/unit/keyboard/engine/settings_edit/test_edit_ownership.lua

--- ==============================================================================
--- MODULE: Who Owns A Remap Edit While It Waits
--- DESCRIPTION:
--- A remap edit can wait for a deploy that only comes later, or fail while
--- another edit has taken over. It is then settled once, as saved or as failed,
--- and never touches the edit that followed it.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")
local with_guardian = require("tests.support.guardian_recovery_fixture").with_remap

local LABEL = "Clear-all bindings"
local WHEN = "at the next launch"

local function deploys(on_done)
	on_done(true, "ready")
	return true
end

local function loses_worker(on_done)
	on_done(false, "worker-lost")
	return true
end

--- The private functions behind every edit of the desk.
local function internals(desk)
	local _, apply = Fixture.upvalue(desk.remap.clear_combo_binding, "apply_bulk_settings_transaction")
	local _, dispatch = Fixture.upvalue(apply, "dispatch_bulk_regeneration")
	local _, reject = Fixture.upvalue(apply, "reject_bulk_settings_candidate")
	local _, waiters = Fixture.upvalue(dispatch, "_bulk_guardian_waiters")
	return { dispatch = dispatch, reject = reject, waiters = waiters }
end

--- Clears every binding.
--- @return any accepted, table received
local function clear(desk)
	local on_done, received = desk.outcomes()
	return desk.remap.clear_all_bindings(on_done), received
end





helpers.describe("a remap edit that waits for a later deploy", function()
	helpers.it("settles as saved, inside its request or after it", function()
		for _, inside in ipairs({ true, false }) do
			Fixture.with_desk(function(desk)
				local waiters = internals(desk).waiters
				local function save() waiters[desk.terminals[1]]("persisted-lifecycle-ending", WHEN) end
				desk.regenerate_answers = { function() if inside then save() end; return true end }
				local accepted, received = clear(desk)
				helpers.assert_eq(accepted, true)
				if not inside then
					helpers.assert_eq(#received, 0)
					save()
				end
				Fixture.assert_outcome(received, { true, "persisted-lifecycle-ending", 3 })
				helpers.assert_eq(desk.remap.settings_pending(), false)
				helpers.assert_eq(#desk.saves, 1, "the edit is kept")
				helpers.assert_eq(desk.logged("info", LABEL .. " persisted", WHEN), 1)
				desk.terminals[1](false, "late")
				helpers.assert_eq(desk.logged("warn", "Duplicate " .. LABEL), 1)
				helpers.assert_eq(#desk.saves, 1)
			end)
		end
	end)

	helpers.it("is not saved for later once its deploy answered or was refused", function()
		local cases = {
			answered = { function(on_done, save) on_done(true, "ready"); save(); return true end, true, "ready" },
			refused = { function(_, save) save(); return false end, false, "regeneration-request-refused" },
		}
		for name, case in pairs(cases) do
			Fixture.with_desk(function(desk)
				local waiters = internals(desk).waiters
				local save
				desk.regenerate_answers = { function(on_done)
					save = waiters[on_done]
					return case[1](on_done, function() save("persisted-lifecycle-ending", WHEN) end)
				end, deploys }
				local _, received = clear(desk)
				Fixture.assert_outcome(received, { case[2], case[3], 3 }, name)
				helpers.assert_eq(desk.logged("info", WHEN), 0, name)
				save("persisted-lifecycle-ending", WHEN)
				helpers.assert_eq(#received, 1, name)
				helpers.assert_nil(next(waiters), name .. ": nothing stays registered")
			end)
		end
	end)

	helpers.it("keeps its failure when only the recovery waits", function()
		Fixture.with_desk(function(desk)
			local waiters = internals(desk).waiters
			desk.regenerate_answers = { loses_worker, function(on_done)
				waiters[on_done]("persisted-lifecycle-ending", WHEN)
				return true
			end }
			local _, received = clear(desk)
			Fixture.assert_outcome(received, { false, "worker-lost", 3 })
			helpers.assert_eq(desk.logged("info", LABEL .. " inverse persisted", WHEN, "persisted-lifecycle-ending"), 1)
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)
end)

helpers.describe("a remap edit that waits for the remap helper", function()
	helpers.it("says so when the remap helper is not approved", function()
		with_guardian({ initial_phase = "idle", guardian_status = "requires_approval",
			guardian_probe_default_status = "requires_approval" }, function(remap, calls)
			helpers.assert_true(remap.regenerate(function() end))
			local received = {}
			helpers.assert_true(remap.reset_to_defaults(function(...) received[#received + 1] = table.pack(...) end))
			Fixture.assert_outcome(received, { true, "persisted-guardian-requires_approval", 2 })
			helpers.assert_eq(remap.settings_pending(), false)
			local lines = 0
			for _, line in ipairs(calls.logs) do
				if line.message:find("once the remap guardian is ready", 1, true) then lines = lines + 1 end
			end
			helpers.assert_eq(lines, 1)
		end)
	end)

	helpers.it("lets the bridge stop before the helper answered", function()
		for name, stop in pairs({
			revoke = function(remap) return remap.revoke("reload") end,
			teardown = function(remap) return remap.teardown_local() end,
		}) do
			with_guardian({ initial_phase = "idle", guardian_status = "requires_approval",
				guardian_probe_deferred = true }, function(remap)
				helpers.assert_true(remap.regenerate(function() end))
				local received = {}
				helpers.assert_true(remap.reset_to_defaults(function(...) received[#received + 1] = table.pack(...) end))
				helpers.assert_eq(#received, 0)
				helpers.assert_eq(stop(remap), true, name)
				Fixture.assert_outcome(received, { true, "persisted-lifecycle-ending", 2 }, name)
			end)
		end
	end)
end)

helpers.describe("a remap edit another one replaced", function()
	local OTHER = { label = "another edit", phase = "candidate-regeneration-pending" }

	helpers.it("leaves the other edit alone, whatever answers it late", function()
		local answers = {
			saved = function(desk, waiters) waiters[desk.terminals[1]]("persisted-lifecycle-ending", WHEN) end,
			ready = function(desk) desk.terminals[1](true, "ready") end,
			failed = function(desk) desk.terminals[1](false, "worker-lost") end,
		}
		for name, answer in pairs(answers) do
			Fixture.with_desk(function(desk)
				local waiters = internals(desk).waiters
				local _, received = clear(desk)
				local leave = desk.force("_bulk_settings_transaction", OTHER)
				answer(desk, waiters)
				helpers.assert_eq(desk.remap.settings_pending(), true, name)
				helpers.assert_eq(#received, 0, name)
				helpers.assert_eq(#desk.saves, 1, name)
				leave()
			end)
		end
		for _, ok in ipairs({ true, false }) do
			Fixture.with_desk(function(desk)
				desk.regenerate_answers = { loses_worker }
				local _, received = clear(desk)
				desk.force("_bulk_settings_transaction", OTHER)
				desk.terminals[2](ok, "late")
				helpers.assert_eq(desk.remap.settings_pending(), true)
				helpers.assert_eq(#received, 0)
			end)
		end
	end)

	helpers.it("deploys and restores nothing", function()
		Fixture.with_desk(function(desk)
			local private = internals(desk)
			local on_terminal, received = desk.outcomes()
			local stale = { label = LABEL, snapshot = Fixture.neutral_settings() }
			helpers.assert_eq(private.dispatch(stale, LABEL .. " regeneration", on_terminal), false)
			Fixture.assert_outcome(received, { false, "stale-bulk-transaction" })
			helpers.assert_eq(desk.logged("error", LABEL, "stale"), 1)
			helpers.assert_eq(desk.regenerations, 0)
			private.reject(stale, "worker-lost")
			helpers.assert_eq(#desk.saves, 0)
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings())
		end)
	end)
end)

helpers.describe("the recovery of a remap edit", function()
	helpers.it("never writes the Karabiner switch back", function()
		Fixture.with_desk(function(desk)
			clear(desk)
			local _, state = Fixture.upvalue(desk.remap.is_running, "_state")
			state.enabled = false
			desk.terminals[1](false, "worker-lost")
			helpers.assert_eq(desk.saves[2].settings.enabled, false, "the switch has an owner of its own")
			helpers.assert_eq(desk.saves[2].settings.tap_hold_config, Fixture.user_settings().tap_hold_config)
		end)
	end)

	helpers.it("names a failure even when its cause was lost", function()
		for _, ok in ipairs({ true, false }) do
			Fixture.with_desk(function(desk)
				local on_done, received = desk.outcomes()
				desk.force("_bulk_settings_transaction", { label = LABEL, phase = "rollback-regeneration",
					on_done = on_done, change_count = 1 })
				desk.regenerate_answers = { function(done) done(ok, "answer"); return true end }
				helpers.assert_eq(desk.remap.retry_settings_recovery(), ok)
				Fixture.assert_outcome(received, { false, "candidate-regeneration-failed", 1 })
			end)
		end
	end)

	helpers.it("only releases the file of a first launch, then lets the bridge start", function()
		Fixture.with_desk(function(desk)
			local function start() return desk.remap.init({ expand_path = function(path) return path end }) end
			local load, free = desk.config.load_user_config, false
			desk.config.load_user_config = function(...) return (load(...)), "absent" end
			desk.save_answers = { Fixture.published(desk, false, function()
				if free then return true, nil, true end
				return false, "still locked"
			end) }
			helpers.assert_eq(start(), false)
			helpers.assert_eq(desk.remap.settings_pending(), true)
			helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
			helpers.assert_eq(start(), false)
			helpers.assert_eq(desk.logged("error", "Karabiner initialization refused while", "'rollback-sibling'"), 1)
			free = true
			helpers.assert_eq(desk.remap.retry_settings_recovery(), true)
			helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.CANDIDATE, "the defaults written stay")
			helpers.assert_eq(desk.remap.settings_pending(), false)
			helpers.assert_eq(start(), true)
		end, { skip_init = true, seed = false })
	end)
end)

helpers.describe("the keys a first-run wizard saves for another folder", function()
	helpers.it("give the file back when their save is refused, without touching the live keys", function()
		for _, held in ipairs({ false, true }) do
			Fixture.with_desk(function(desk)
				package.loaded["keyboard.engine.runtime.defaults"].tap_hold = { [Fixture.KEY] = { "copy", "shift" } }
				local settings = Fixture.neutral_settings()
				desk.config.load_user_config = function() return settings, "ok" end
				local free = not held
				desk.save_answers = { Fixture.published(desk, false, held and function()
					if free then return true, nil, true end
					return false, "still locked"
				end or nil) }
				helpers.assert_eq(desk.remap.save_recommended_keys({ keys = { Fixture.KEY },
					path = Fixture.SETTINGS, backup_path = "/remap/wizard.backup" }), false)
				helpers.assert_eq(#desk.saves, 1)
				helpers.assert_eq(desk.remap.settings_pending(), held)
				if held then
					helpers.assert_eq(desk.remap.retry_settings_recovery(), false)
					free = true
					helpers.assert_eq(desk.remap.retry_settings_recovery(), true)
				end
				helpers.assert_eq(desk.files[Fixture.SETTINGS], Fixture.SOURCE)
				helpers.assert_eq(desk.regenerations, 0)
				helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings())
				helpers.assert_eq(desk.remap.settings_pending(), false)
			end)
		end
	end)
end)
