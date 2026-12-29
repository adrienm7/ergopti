--- tests/unit/shortcuts/lifecycle/test_keep_awake_child_programs.lua

--- ==============================================================================
--- MODULE: The programs of the inhibited child (Linux)
--- DESCRIPTION:
--- The shell and the cat systemd-inhibit holds the lock with are named by their
--- trusted paths. They were bare names: with no cat on PATH the child printed
--- its ready marker and exited 127, so keep-awake was announced then lost.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

--- Toggles a fresh inhibitor whose resolver only knows the given programs.
--- @param known table Program name -> trusted path.
--- @return boolean admitted, table seen
local function toggled(known)
	local replace, put_back = World.replacements()
	local seen = { notices = {}, pipes = 0 }
	replace("core.process.engine.system_commands", {
		resolve = function(name)
			if known[name] then return known[name] end
			return nil, "not found in the trusted system folders"
		end,
	})
	local previous = package.loaded["shortcuts.engine.keep_awake"]
	package.loaded["shortcuts.engine.keep_awake"] = nil
	local owner = require("shortcuts.engine.keep_awake").new({
		has_command = function() return true end,
		pipe = function()
			seen.pipes = seen.pipes + 1
			return { cancel = function() return true end }
		end,
		start = function(_, args)
			seen.args = args
			return { started = true, is_running = function() return true end,
				is_settled = function() return false end, on_settled = function() return true end,
				cancel = function() return false end }
		end,
		scheduler = { every = function() return { armed = true } end, cancel = function() return true end },
		notify = function(key) seen.notices[#seen.notices + 1] = key end,
	})
	local admitted = owner.toggle()
	package.loaded["shortcuts.engine.keep_awake"] = previous
	put_back()
	return admitted, seen
end

helpers.describe("Linux idle inhibition: the child's programs (keepawake-bare-cat)", function()
	helpers.it("(keepawake-bare-cat) the child runs the trusted shell and cat", function()
		local admitted, seen = toggled({ sh = "/trusted/sh", cat = "/trusted/cat" })
		helpers.assert_eq(admitted, true)
		local tail = { seen.args[#seen.args - 2], seen.args[#seen.args - 1], seen.args[#seen.args] }
		helpers.assert_eq(tail, { "/trusted/sh", "-c", "printf 'ERGOPTI_INHIBITED\n'; exec /trusted/cat >/dev/null" })
	end)

	helpers.it("(keepawake-bare-cat) without a trusted shell or cat nothing is started", function()
		for _, known in ipairs({ { sh = "/trusted/sh" }, { cat = "/trusted/cat" } }) do
			local admitted, seen = toggled(known)
			helpers.assert_eq(admitted, false)
			helpers.assert_eq(seen.args, nil, "no child")
			helpers.assert_eq(seen.pipes, 0, "no pipe left open")
			helpers.assert_eq(seen.notices, { "notify.keep_awake_failed" })
		end
	end)
end)
