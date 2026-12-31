--- tests/unit/metrics/engine/journal/test_log_manager_waiting_rows.lua

--- ==============================================================================
--- MODULE: Waiting Row Tests
--- DESCRIPTION:
--- What stays in memory of the rows waiting for today.log, and what a stop answers
--- while they wait.
---
--- FEATURES & RATIONALE:
--- 1. A row kept after its write leaves the user's text in memory; a stop that
---    calls itself complete while rows wait loses them without a word.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged, fire = World.logged, World.fire

local function rotation() return package.loaded["metrics.engine.journal.rotation"] end

local function collect()
	collectgarbage("collect")
	collectgarbage("collect")
end





-- =========================
-- =========================
-- ======= 1/ Memory =======
-- =========================
-- =========================

helpers.describe("the memory of a waiting row", function()
	helpers.it("forgets a typed row once it is written", function()
		World.with(nil, function(manager, world)
			local held = setmetatable({}, { __mode = "v" })
			rotation().append_batch = function() return true end
			held.entry = { type = "typing", text = "typed" }
			manager.append_log(held.entry)
			collect()
			helpers.assert_true(held.entry ~= nil, "a row waiting for its write is kept")
			fire(world)
			collect()
			helpers.assert_nil(held.entry)
		end)
	end)

	helpers.it("forgets the builder of a row once the row is built", function()
		World.with(nil, function(manager, world)
			local held = setmetatable({}, { __mode = "v" })
			world.disk_full = true
			do
				local typed = { "typed" }
				held.captured = typed
				manager.defer_entry_builder(function() return { type = "shortcut", key = #typed } end)
			end
			fire(world)
			collect()
			helpers.assert_nil(held.captured)
			world.disk_full = false
			fire(world)
			helpers.assert_eq(world.appended, { { type = "shortcut", key = 1 } })
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Stopping =======
-- ===========================
-- ===========================

helpers.describe("a stop while rows wait", function()
	helpers.it("is incomplete while the vault is being asked", function()
		World.with(nil, function(manager, world)
			world.vault_waiting = true
			manager.log_shortcut("a", "A")
			helpers.assert_eq(manager.stop({ process_exit = true }), false)
			helpers.assert_true(logged(world, "error Deferred log cleanup remains pending: false.") ~= nil)
			helpers.assert_eq(#world.appended, 0)
		end)
	end)

	helpers.it("is incomplete when asked in the middle of a write", function()
		World.with(nil, function(manager, world)
			local answer
			world.on_append = function()
				if answer == nil then answer = manager.stop({ process_exit = true }) end
			end
			manager.log_shortcut("a", "A")
			fire(world)
			helpers.assert_eq({ answer, #world.appended }, { false, 1 })
		end)
	end)

	helpers.it("is incomplete when the journal's receipt is not the oldest row", function()
		World.with(nil, function(manager)
			rotation().pending_entries = function() return { {} } end
			manager.log_shortcut("a", "A")
			helpers.assert_eq(manager.stop({ process_exit = true }), false)
		end)
	end)

	helpers.it("is reported even when the failure cannot be put into words", function()
		World.with(nil, function(manager, world)
			local mute = setmetatable({}, { __tostring = function() error("no words for it") end })
			rotation().pending_entries = function() error(mute) end
			manager.log_shortcut("a", "A")
			fire(world)
			local line = logged(world, "error Deferred keystats drain failed: ")
			helpers.assert_true(line ~= nil and line:find("no words for it", 1, true) ~= nil, tostring(line))
			rotation().pending_entries = function() end
			fire(world)
			helpers.assert_eq(#world.appended, 1)
		end)
	end)
end)
