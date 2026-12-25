--- tests/unit/apps/test_cloner_core_writing_mutation.lua

--- ==============================================================================
--- MODULE: Linux App Cloner Core Writer Boundary Tests
--- DESCRIPTION:
--- Pins the success and undo paths of the apps/cloner_core.lua writer on a real
--- folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.cloner_core")
local quote = require("core.text.engine.utils_core").shell_quote
local Files = require("tests.support.apps.cloner_files")
local shell, write, read, with_dir = Files.shell, Files.write, Files.read, Files.with_dir

local function is_path(flag, path) return shell("test -" .. flag .. " " .. quote(path)) end





-- ==========================
-- ==========================
-- ======= 5/ Writing =======
-- ==========================
-- ==========================

--- A plan of real paths beneath a folder, without the planner.
local function disk_plan(dir)
	local root = dir .. "/data/clone root"
	return {
		launcher_path = root .. "/launch.sh", desktop_path = dir .. "/data/applications/c.desktop",
		launcher_text = "#!/bin/sh\nexit 0\n", desktop_text = "[Desktop Entry]\n",
		folders = { root .. "/profile" }, links = {},
	}, root
end

--- Runs M.write with os.execute observed, and optionally failed per command.
local function observed_write(plan, available, fail)
	local real, commands = os.execute, {}
	os.execute = function(command)
		commands[#commands + 1] = command
		if fail and command:find(fail, 1, true) then return 256 end
		if command:find("update-desktop-database", 1, true) then return 0 end
		return real(command)
	end
	local results
	local ok, err = pcall(helpers.with_available_programs, available or {}, function()
		results = { Core.write(plan) }
	end)
	os.execute = real
	if not ok then error(err, 0) end
	return results, commands
end

--- Every refusal reports its step and removes what the run wrote.
local function refused(prepare, expected, fail)
	with_dir(function(dir)
		local plan, root = disk_plan(dir)
		assert(shell("mkdir -p " .. quote(dir .. "/data")))
		write(dir .. "/data/keep", "k")
		prepare(plan, root, dir)
		local results = observed_write(plan, {}, fail)
		helpers.assert_eq(results[1], false)
		local reason = expected(plan, root, dir)
		helpers.assert_eq(results[2]:sub(1, #reason), reason)
		helpers.assert_eq(is_path("e", root), false, "the clone's folder is removed")
		helpers.assert_eq(is_path("f", plan.desktop_path), false, "no desktop entry is left")
		helpers.assert_eq(read(dir .. "/data/keep"), "k")
	end)
end

local function register_successful_writes()
	helpers.it("writes both files, a private profile and the settings link", function()
		with_dir(function(dir)
			local plan, root = disk_plan(dir)
			assert(shell("mkdir " .. quote(dir .. "/settings")))
			plan.links = { { target = dir .. "/settings", link = root .. "/profile/User" },
				{ target = dir .. "/absent", link = root .. "/profile/Other" } }
			local results, commands = observed_write(plan)
			helpers.assert_eq(results, { true })
			helpers.assert_eq(read(plan.launcher_path), plan.launcher_text)
			helpers.assert_eq(read(plan.desktop_path), plan.desktop_text)
			local luv = require("luv")
			helpers.assert_eq(luv.fs_stat(plan.launcher_path).mode % 512, 493, "launcher is 0755")
			helpers.assert_eq(luv.fs_stat(root .. "/profile").mode % 512, 448, "profile is 0700")
			helpers.assert_eq(luv.fs_readlink(root .. "/profile/User"), dir .. "/settings")
			helpers.assert_nil(luv.fs_lstat(root .. "/profile/Other"), "an absent target is not linked")
			for _, command in ipairs(commands) do
				helpers.assert_nil(command:find("update-desktop-database", 1, true), "absent tool is not run")
			end
		end)
	end)

	helpers.it("leaves an existing link path alone", function()
		with_dir(function(dir)
			local plan, root = disk_plan(dir)
			assert(shell("mkdir -p " .. quote(dir .. "/settings") .. " " .. quote(root .. "/profile")))
			write(root .. "/profile/User", "mine")
			plan.links = { { target = dir .. "/settings", link = root .. "/profile/User" } }
			helpers.assert_eq(observed_write(plan), { true })
			helpers.assert_eq(read(root .. "/profile/User"), "mine")
		end)
	end)

	helpers.it("refreshes the desktop database of the applications folder where installed", function()
		with_dir(function(dir)
			local plan = disk_plan(dir)
			local results, commands = observed_write(plan, { ["update-desktop-database"] = true })
			helpers.assert_eq(results, { true })
			helpers.assert_eq(commands[#commands], require("core.process.engine.system_commands")
				.path("update-desktop-database") .. " " .. quote(dir .. "/data/applications") .. " >/dev/null 2>&1")
		end)
	end)
end

local function register_refused_writes()
	helpers.it("undoes the run when the applications folder cannot be made", function()
		refused(function(_, _, dir) write(dir .. "/data/applications", "a file") end,
			function(_, _, dir) return "cannot create " .. dir .. "/data/applications" end)
	end)

	helpers.it("undoes the run when the clone folder cannot be made", function()
		with_dir(function(dir)
			local plan, root = disk_plan(dir)
			assert(shell("mkdir -p " .. quote(dir .. "/data/applications")))
			write(plan.desktop_path, "old")
			assert(shell("chmod 555 " .. quote(dir .. "/data")))
			local results = observed_write(plan)
			assert(shell("chmod 755 " .. quote(dir .. "/data")))
			helpers.assert_eq(results, { false, "cannot create " .. root })
			helpers.assert_nil(read(plan.desktop_path), "the undo removes the entry")
		end)
	end)

	helpers.it("undoes the run when a planned folder cannot be made", function()
		refused(function(plan, _, dir)
			write(dir .. "/blocker", "")
			plan.folders = { dir .. "/blocker/below" }
		end, function(plan) return "cannot create " .. plan.folders[1] end)
	end)

	helpers.it("undoes the run when a link cannot be made", function()
		refused(function(plan, _, dir)
			plan.links = { { target = dir, link = dir .. "/no/such/parent" } }
		end, function(plan) return "cannot link " .. plan.links[1].link end)
	end)

	helpers.it("undoes the run when the launcher cannot be opened", function()
		refused(function(plan) plan.folders = { plan.launcher_path } end,
			function(plan) return "cannot write the launcher: " .. plan.launcher_path .. ": Is a directory" end)
	end)

	helpers.it("names the system's reason when the launcher cannot be written", function()
		with_dir(function(dir)
			local plan, root = disk_plan(dir)
			assert(shell("mkdir -p " .. quote(root)))
			assert(shell("ln -s /dev/full " .. quote(plan.launcher_path)))
			-- Larger than the stream buffer, so the write itself fails.
			plan.launcher_text = string.rep("x", 1048576)
			local results = observed_write(plan)
			helpers.assert_eq(results, { false, "cannot write the launcher: No space left on device" })
			helpers.assert_eq(is_path("e", root), false)
		end)
	end)

	helpers.it("undoes the run when the launcher cannot be made executable", function()
		refused(function() end, function() return "cannot write the launcher: " end, "chmod")
	end)

	helpers.it("undoes the run when the desktop entry cannot be written", function()
		with_dir(function(dir)
			local plan, root = disk_plan(dir)
			assert(shell("mkdir -p " .. quote(plan.desktop_path)))
			local results = observed_write(plan)
			helpers.assert_eq(results[1], false)
			helpers.assert_eq(results[2], "cannot write the desktop entry: " .. plan.desktop_path .. ": Is a directory")
			helpers.assert_eq(is_path("e", root), false)
		end)
	end)
end

helpers.describe("App Cloner core: writing", function()
	register_successful_writes()
	register_refused_writes()
end)
