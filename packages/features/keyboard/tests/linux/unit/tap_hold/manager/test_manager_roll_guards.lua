--- tests/unit/keyboard/tap_hold/manager/test_manager_roll_guards.lua

--- ==============================================================================
--- MODULE: What A Rolled Key May Still Run (Linux)
--- DESCRIPTION:
--- A typing key rolled over another is replayed later, under a proof of the
--- configuration it was struck in. The proof is refused once anything it was
--- made of changed: the files, a switch, a key, the action itself or one of the
--- manager's own observers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")
local replace = World.replace

local CAPS = "tap_hold__caps_lock"

--- Each change makes `observe` answer false or nil; undone, it answers true again.
local function each(changes, observe)
	helpers.assert_eq(observe(), true, "before any change")
	for _, change in ipairs(changes) do
		local restore = change[2]()
		local ok, seen = pcall(observe)
		restore()
		helpers.assert_eq({ change[1], ok, seen or false }, { change[1], true, false })
		helpers.assert_eq(observe(), true, "after " .. change[1])
	end
end

local function export_changes(manager)
	local changes = { { "manager module", function()
		return replace(package.loaded, "tap_hold.engine.manager", {})
	end } }
	for _, name in ipairs({ "is_active", "capture_configuration_edit", "capture_tap_action", "get_tap_action" }) do
		local original = manager[name]
		changes[#changes + 1] = { name, function()
			return replace(manager, name, function(...) return original(...) end)
		end }
	end
	return changes
end

local function runtime_cases()
	helpers.it("proves nothing through a replaced observer, reads nothing for it and keeps the proof", function()
		World.session({}, function(s, world)
			local roll = world.pair.roll
			each(export_changes(s.manager), roll.current)
			local proof = assert(roll.capture_runtime())
			helpers.assert_true(rawequal(roll.capture_runtime(), proof), "one proof serves while it holds")
			for _, change in ipairs(export_changes(s.manager)) do
				local restore = change[2]()
				local runtime, tap
				local reads = World.reads(function()
					runtime, tap = roll.capture_runtime(), roll.capture_tap(CAPS, "enter")
				end)
				restore()
				helpers.assert_eq({ runtime, tap, reads }, { nil, nil, 0 }, change[1])
				helpers.assert_eq(assert(roll.capture_tap(CAPS, "enter"), change[1]).current(), true)
			end
		end)
	end)

	helpers.it("holds only while the loaded configuration and the pair source stay as they were", function()
		World.session({}, function(s, world)
			local inventory
			world.inventory = function(own) inventory = own; return own end
			local roll, manager = world.pair.roll, s.manager
			local proof = assert(roll.capture_runtime())
			local loaded = manager.configuration_snapshot().loaded
			local changes = {
				{ "file switch", function() return replace(loaded, "enabled", false) end },
				{ "lone tap", function() return replace(loaded, "lone_tap_max_ms", 1) end },
				{ "one-shot delay", function() return replace(loaded, "one_shot_timeout_ms", 1) end },
				{ "source observer", function() return replace(s.owner, "capture_collision_inventory", function() end) end },
				{ "inventory currency", function() return replace(inventory, "current", function() return true end) end },
				{ "inventory seal", function() return replace(inventory, "sealed", function() return true end) end },
			}
			for _, name in ipairs({ "keys", "roll_keys", "catalog", "hold_picker" }) do
				changes[#changes + 1] = { name .. " replaced", function()
					local copy = {}
					for key, value in pairs(loaded[name]) do copy[key] = value end
					return replace(loaded, name, copy)
				end }
			end
			each(changes, proof.sealed)
			each(changes, proof.current)
			each({
				{ "a key added", function() return replace(loaded.keys, "invented", {}) end },
				{ "an action that is a table", function() return replace(loaded.keys.caps_lock, "tap_action", {}) end },
				{ "keys that answer for themselves", function()
					setmetatable(loaded.keys, {})
					return function() setmetatable(loaded.keys, nil) end
				end },
				{ "a typing key added", function() return replace(loaded.roll_keys, #loaded.roll_keys + 1, "x") end },
				{ "a key renamed", function() return replace(loaded.catalog[1], "id", "other") end },
				{ "no hold", function() return replace(loaded.hold_picker, "modifiers", {}) end },
			}, proof.current)
			for _, name in ipairs({ "set_enabled", "set_game" }) do
				proof = assert(roll.capture_runtime())
				manager[name](name == "set_game")
				helpers.assert_eq({ proof.sealed(), proof.current() }, { false, false }, name)
				manager[name](name ~= "set_game")
			end
			proof = assert(world.pair.roll.capture_runtime())
			manager.set_paused(true)
			helpers.assert_eq({ proof.sealed(), proof.current() }, { false, false })
		end)
	end)
end

local function source_cases()
	helpers.it("asks the pair source again, and hears it change its mind while asked", function()
		World.session({}, function(s, world)
			local live, sealed, during = true, true, nil
			world.inventory = function()
				return { current = function()
					if during then during() end
					return live
				end, sealed = function() return sealed end }
			end
			local proof = assert(world.pair.roll.capture_runtime())
			local loaded = s.manager.configuration_snapshot().loaded
			helpers.assert_eq({ proof.sealed(), proof.current() }, { true, true })
			live = false
			helpers.assert_eq({ proof.sealed(), proof.current() }, { true, false })
			live, sealed = true, false
			helpers.assert_eq({ proof.sealed(), proof.current() }, { false, false })
			sealed, during = true, function() sealed = false end
			helpers.assert_eq(proof.current(), false, "revoked while the source answers")
			sealed, during = true, function() loaded.keys.invented = {} end
			helpers.assert_eq(proof.current(), false, "a key changed while the source answers")
			loaded.keys.invented = nil
			local codes = package.loaded["tap_hold.engine.engine"].KEY_CODES
			local tab = codes.tab
			during = function() codes.tab = tab + 1 end
			helpers.assert_eq(proof.current(), false, "a key code changed while the source answers")
			codes.tab, during = tab, nil
			helpers.assert_eq(proof.current(), true)
		end)
	end)

	helpers.it("makes no proof from a source it did not build or that answers badly", function()
		World.session({}, function(s, world)
			local roll, owner = world.pair.roll, s.owner
			local own = owner.capture_collision_inventory
			local restore = replace(owner, "capture_collision_inventory", function() return own() end)
			helpers.assert_eq({ roll.capture_runtime(), World.reads(function() roll.capture_runtime() end) }, { nil, 0 })
			restore()
			local loaded = s.manager.configuration_snapshot().loaded
			restore = replace(loaded.catalog[1], "id", "other")
			helpers.assert_eq({ roll.capture_runtime(), World.reads(function() roll.capture_runtime() end) }, { nil, 0 })
			restore()
			local yes = function() return true end
			for _, answer in ipairs({ { false }, { { sealed = yes } }, { { current = yes } },
				{ { current = function() return false end, sealed = yes } } }) do
				world.inventory = function() return answer[1] or nil end
				helpers.assert_nil(roll.capture_runtime())
				helpers.assert_nil(roll.capture_tap(CAPS, "enter"))
			end
			world.inventory = nil
			helpers.assert_eq(assert(roll.capture_runtime()).current(), true)
		end)
	end)

	helpers.it("makes no proof over files it cannot read, and forgets the one before", function()
		World.session({}, function(s, world)
			local roll = world.pair.roll
			assert(roll.capture_runtime())
			local Files = require("core.fs.adapters.file_system")
			local read = Files.read_with_status
			Files.read_with_status = function(path)
				local text, status = read(path)
				return text, path == s.tap_path and "error" or status
			end
			local ok, proof = pcall(roll.capture_runtime)
			Files.read_with_status = read
			helpers.assert_eq({ ok, proof }, { true, nil })
			helpers.assert_nil(roll.capture_tap(CAPS, "enter"), "the proof before the refusal is not used again")
			assert(roll.capture_runtime())
			helpers.assert_eq(assert(roll.capture_tap(CAPS, "enter")).current(), true)
		end)
	end)
end

local function tap_cases()
	helpers.it("proves only the action the struck key runs", function()
		World.session({}, function(_, world)
			local roll = world.pair.roll
			helpers.assert_nil(roll.capture_tap(CAPS, "enter"), "no proof of the configuration yet")
			local proof = assert(roll.capture_runtime())
			for _, asked in ipairs({ { CAPS, "copy" }, { CAPS, nil }, { "tap_hold__nowhere", "enter" },
				{ "caps_lock", "enter" }, { "combination__caps_lock_then_tab", nil }, { 3, nil }, { nil, nil } }) do
				helpers.assert_nil(roll.capture_tap(asked[1], asked[2]), tostring(asked[1]))
			end
			for _, port in ipairs({ "current", "sealed" }) do
				local restore = replace(proof, port, nil)
				helpers.assert_nil(roll.capture_tap(CAPS, "enter"), port)
				restore()
			end
			local tap = assert(roll.capture_tap(CAPS, "enter"))
			helpers.assert_eq({ tap.sealed(), tap.current() }, { true, true })
		end)
	end)

	helpers.it("holds an action only while its key still runs it", function()
		World.session({}, function(s, world)
			local live, during = true, nil
			world.inventory = function()
				return { current = function()
					if during then during() end
					return live
				end, sealed = function() return true end }
			end
			local roll = world.pair.roll
			assert(roll.capture_runtime())
			local tap = assert(roll.capture_tap(CAPS, "enter"))
			local row = s.engine.by_code[58]
			each({ { "another action", function() return replace(row, "tap", "copy") end },
				{ "the manager's observer", export_changes(s.manager)[2][2] } }, tap.sealed)
			live = false
			helpers.assert_eq({ tap.sealed(), tap.current() }, { true, false })
			live, during = true, function() row.tap = "copy" end
			helpers.assert_eq(tap.current(), false, "the action changed while the configuration was proved")
			row.tap, during = "enter", nil
			helpers.assert_eq(tap.current(), true)
			s.manager.set_enabled(false)
			helpers.assert_eq({ tap.sealed(), tap.current() }, { false, false })
		end)
	end)
end

helpers.describe("tap-hold manager: the proof of a rolled key (manager-roll-guards)", runtime_cases)
helpers.describe("tap-hold manager: what its proof is made from (manager-roll-guards)", source_cases)
helpers.describe("tap-hold manager: the proof of its action (manager-roll-guards)", tap_cases)
