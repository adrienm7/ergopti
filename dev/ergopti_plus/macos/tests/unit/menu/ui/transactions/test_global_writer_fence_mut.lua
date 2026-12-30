--- tests/unit/menu/ui/transactions/test_global_writer_fence_mut.lua

--- ==============================================================================
--- MODULE: Global Writer Fence Admission
--- DESCRIPTION:
--- Pins the dependency contract of the global owner and every outcome of
--- run_exclusive: refusals, raised callbacks, retained owners and their retry.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reset = require("tests.support.menu.ui.global_reset_world_mut")

local ERROR = "error|menu_global_actions|"
local WARN = "warn|menu_global_actions|"
local INFO = "info|menu_global_actions|"

--- A scoped owner whose replies the test scripts.
local function scoped()
	local owner = { debt = false, retries = 0 }
	function owner.pending()
		if owner.raise then error("pending raised", 0) end
		return owner.debt
	end
	function owner.retry_restore()
		owner.retries = owner.retries + 1
		if owner.on_retry then owner.on_retry() end
		if owner.refuse then return false end
		if not owner.keep then owner.debt = false end
		return true
	end
	return owner
end

--- Leaves one scoped owner in debt behind the fence.
local function retained()
	local world, owner = Reset.build(), scoped()
	helpers.assert_eq(world.owner.run_exclusive("scope", function() owner.debt = true; return true end, owner), false)
	helpers.assert_eq({ world.owner.is_exclusive_blocked(), world.owner.is_pending() }, { true, true })
	world.clear()
	return world, owner
end

helpers.describe("global owner dependency contract", function()
	helpers.it("refuses each missing port and each malformed container", function()
		local paths = { "state", "capture_preferences", "sync_runtime", "restore_state", "settings", "file_mover",
			"reset_journal", "gestures", "shortcuts", "karabiner", "request_reload", "terminal_pending" }
		for container, ports in pairs({
			settings = { "get", "set", "get_keys" },
			file_mover = { "capture", "move", "restore" },
			reset_journal = { "prepare", "mark_commit", "mark_prepared", "clear" },
			gestures = { "get_action", "set_action", "enable_all", "disable_all" },
			shortcuts = { "set_shortcut_action", "get_keyboard_action", "set_keyboard_action", "get_keyboard_assignments" },
			karabiner = { "snapshot_settings", "reset_to_defaults", "restore_settings" },
		}) do
			for _, port in ipairs(ports) do paths[#paths + 1] = container .. "." .. port end
		end
		local world = Reset.build()
		for _, path in ipairs(paths) do
			local container, port = path:match("^([^.]+)%.(.+)$")
			local bag = container and world.deps[container] or world.deps
			local key = port or path
			local kept = bag[key]
			bag[key] = 12
			world.clear()
			helpers.assert_eq(world.module.create(world.deps), nil, path)
			helpers.assert_eq(world.logs, { ERROR .. "Global action transaction dependencies are incomplete." }, path)
			bag[key] = kept
		end
		world.clear()
		helpers.assert_eq(world.module.create(12), nil)
		helpers.assert_eq(#world.logs, 1)
		helpers.assert_type(world.module.create(world.deps), "table")
	end)
end)

helpers.describe("global writer fence admission", function()
	helpers.it("runs one writer and returns its exact result", function()
		local world = Reset.build()
		local observed
		helpers.assert_eq(world.owner.run_exclusive("edit", function()
			observed = { world.owner.is_exclusive_blocked(), world.owner.is_pending() }
			return "result"
		end), "result")
		helpers.assert_eq(observed, { true, true })
		helpers.assert_eq({ world.owner.is_exclusive_blocked(), world.owner.is_pending() }, { false, false })
		helpers.assert_eq(world.journal, { "terminal?" })
		helpers.assert_eq(world.logs, {})
	end)

	helpers.it("refuses a missing callback and a malformed retained owner", function()
		local world = Reset.build()
		helpers.assert_eq(world.owner.run_exclusive("edit", 12), false)
		helpers.assert_eq(world.logs, { ERROR .. "Global external writer 'edit' has no callback." })
		world.clear()
		local ran = false
		for _, owner in ipairs({ 12, false, { pending = print }, { retry_restore = print } }) do
			helpers.assert_eq(world.owner.run_exclusive("edit", function() ran = true end, owner), false)
		end
		helpers.assert_eq({ ran, world.journal, world.logs }, { false, {}, {} })
	end)

	helpers.it("refuses a second writer and a reset while one runs", function()
		local world = Reset.build()
		local nested, reset
		world.owner.run_exclusive("outer", function()
			nested = world.owner.run_exclusive("inner", function() return "never" end)
			reset = world.owner.reset_defaults()
		end)
		helpers.assert_eq({ nested, reset }, { false, false })
		helpers.assert_eq(world.logs, {
			WARN .. "Global external writer 'inner' refused while another owner is active.",
			WARN .. "Global reset action refused while external writer 'outer' is active." })
	end)

	helpers.it("refuses a writer while a reset owns the fence", function()
		local world = Reset.build()
		world.owner.reset_defaults()
		world.clear()
		helpers.assert_eq(world.owner.run_exclusive("edit", function() return true end), false)
		helpers.assert_eq(world.journal, {})
		helpers.assert_eq(world.logs, { WARN .. "Global external writer 'edit' refused while another owner is active." })
	end)

	helpers.it("defers a writer during a reload, and refuses one it cannot judge", function()
		for _, case in ipairs({
			{ { value = true }, INFO .. "Global external writer 'edit' deferred: a reload or quit is in progress." },
			{ { value = 1 }, WARN .. "Global external writer 'edit' refused because terminal quiescence was not proved: 1." },
			{ {}, WARN .. "Global external writer 'edit' refused because terminal quiescence was not proved: nil." },
			{ { raise = "boom" }, WARN
				.. "Global external writer 'edit' refused because terminal quiescence was not proved: boom <traceback>" },
			{ { raise = true }, WARN
				.. "Global external writer 'edit' refused because terminal quiescence was not proved: true." },
			{ { raise = false }, WARN
				.. "Global external writer 'edit' refused because terminal quiescence was not proved: false." },
		}) do
			local world = Reset.build({ script = { ["terminal?"] = case[1] } })
			local ran = false
			helpers.assert_eq(world.owner.run_exclusive("edit", function() ran = true; return true end), false)
			helpers.assert_eq(ran, false)
			helpers.assert_eq(world.logs, { case[2] })
			helpers.assert_eq(world.owner.is_exclusive_blocked(), false)
		end
	end)

	helpers.it("frees the fence when the writer raises", function()
		local world = Reset.build()
		helpers.assert_eq(world.owner.run_exclusive("edit", function() error("boom", 0) end), false)
		helpers.assert_eq(world.logs, { ERROR .. "Global external writer 'edit' raised: boom <traceback>" })
		helpers.assert_eq(world.owner.is_exclusive_blocked(), false)
	end)
end)

helpers.describe("global writer fence retained owner", function()
	helpers.it("frees the fence of an owner without debt", function()
		local world, owner = Reset.build(), scoped()
		helpers.assert_eq(world.owner.run_exclusive("scope", function() return "done" end, owner), "done")
		helpers.assert_eq(world.owner.is_exclusive_blocked(), false)
		helpers.assert_eq(owner.retries, 0)
	end)

	helpers.it("retains an owner whose debt is unreadable", function()
		for _, spoil in ipairs({ function(owner) owner.raise = true end, function(owner) owner.debt = 1 end }) do
			local world, owner = Reset.build(), scoped()
			helpers.assert_eq(world.owner.run_exclusive("scope", function() spoil(owner); return true end, owner), false)
			helpers.assert_eq(world.owner.is_exclusive_blocked(), true)
		end
	end)

	helpers.it("takes a raised false for no proof of settlement", function()
		local world, owner = Reset.build(), scoped()
		owner.pending = function() error(false) end
		helpers.assert_eq(world.owner.run_exclusive("scope", function() return true end, owner), false)
		helpers.assert_eq(world.owner.is_exclusive_blocked(), true)
		local ran = false
		helpers.assert_eq(world.owner.run_exclusive("scope", function() ran = true end, owner), false)
		helpers.assert_eq({ ran, owner.retries }, { false, 1 }, "no writer runs over an unreadable debt")
	end)
end)

helpers.describe("global writer fence retained debt", function()
	helpers.it("admits nobody else while the debt is retained", function()
		local world, owner = retained()
		for _, other in ipairs({ scoped(), false }) do
			helpers.assert_eq(world.owner.run_exclusive("edit", function() return true end, other or nil), false)
		end
		helpers.assert_eq(owner.retries, 0)
		helpers.assert_eq(world.logs, {
			WARN .. "Global external writer 'edit' refused while another owner is active.",
			WARN .. "Global external writer 'edit' refused while another owner is active." })
		helpers.assert_eq(world.owner.reset_defaults(), false)
		helpers.assert_eq(world.logs[3], WARN .. "Global reset action refused while external writer 'scope' is active.")
	end)

	helpers.it("settles the debt, then runs the owner's new writer", function()
		local world, owner = retained()
		helpers.assert_eq(world.owner.run_exclusive("scope", function() return "done" end, owner), "done")
		helpers.assert_eq(owner.retries, 1)
		helpers.assert_eq(world.journal, { "terminal?", "terminal?" })
		helpers.assert_eq({ world.logs, world.owner.is_exclusive_blocked() }, { {}, false })
	end)

	helpers.it("keeps the debt while a terminal is pending or unreadable", function()
		for _, script in ipairs({ { value = true }, { raise = "boom" }, { raise = false } }) do
			local world, owner = retained()
			world.script["terminal?"] = script
			helpers.assert_eq(world.owner.run_exclusive("scope", function() return true end, owner), false)
			helpers.assert_eq({ owner.retries, world.owner.is_exclusive_blocked(), #world.logs }, { 0, true, 0 })
			helpers.assert_eq(world.owner.run_exclusive("scope", function() return "done" end, owner), "done",
				"the same owner may retry")
		end
	end)

	helpers.it("keeps the debt while the inverse is refused, unproved or unreadable", function()
		for _, case in ipairs({ { "refuse", 1 }, { "keep", 0 } }) do
			local world, owner = retained()
			owner[case[1]] = true
			local ran = false
			helpers.assert_eq(world.owner.run_exclusive("scope", function() ran = true end, owner), false)
			helpers.assert_eq({ ran, owner.retries, world.owner.is_exclusive_blocked() }, { false, 1, true })
			helpers.assert_eq(#world.logs, case[2])
			if case[2] == 1 then
				helpers.assert_eq(world.logs[1], ERROR .. "Scoped compensation did not commit: false.")
			end
			owner[case[1]] = nil
			helpers.assert_eq(world.owner.run_exclusive("scope", function() return "done" end, owner), "done")
		end
		-- A refused inverse keeps the debt even when the owner claims none, and an
		-- unreadable claim is no proof of settlement.
		local world, owner = retained()
		owner.refuse, owner.on_retry = true, function() owner.debt = false end
		helpers.assert_eq(world.owner.run_exclusive("scope", function() return true end, owner), false)
		helpers.assert_eq(world.owner.is_exclusive_blocked(), true)
		world, owner = retained()
		owner.on_retry = function() owner.pending = function() error(false) end end
		helpers.assert_eq(world.owner.run_exclusive("scope", function() return true end, owner), false)
		helpers.assert_eq(world.owner.is_exclusive_blocked(), true)
	end)

	helpers.it("retries the inverse once when it re-enters the fence", function()
		local world, owner = retained()
		local nested
		owner.on_retry = function()
			owner.on_retry = nil
			nested = world.owner.run_exclusive("nested", function() return true end, owner)
		end
		helpers.assert_eq(world.owner.run_exclusive("scope", function() return "done" end, owner), "done")
		helpers.assert_eq({ nested, owner.retries }, { false, 1 })
	end)
end)

return true
