--- tests/unit/core/fs/engine/test_file_watchers_records.lua

--- ==============================================================================
--- MODULE: File Watchers Records Tests (Linux)
--- DESCRIPTION:
--- "My edit was not picked up" is answered from the log alone: what is watched
--- and how, what a reload was for, and the cause of each refusal. These cases
--- also cover hosts whose programs answer nothing, or in another language.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")
local SystemCommands = require("core.process.engine.system_commands")
local Tree = require("tests.support.core.fs.watched_tree")

local EDIT = { change = true }
local SHELL = "core.process.adapters.shell_runner"
local with_personal = Tree.run_personal

--- Asserts that one record of a level holds every text.
--- @param world table
--- @param level string
--- @param texts table
local function assert_said(world, level, texts)
	for _, record in ipairs(world.logged(level)) do
		local held = true
		for _, text in ipairs(texts) do held = held and record:find(text, 1, true) ~= nil end
		if held then return end
	end
	error("no " .. level .. " record holds " .. helpers.inspect(texts) .. ": " .. helpers.inspect(world.logged(level)), 2)
end

helpers.describe("file watchers: what the log says is watched", function()
	helpers.it("names each folder, the backend, and what is not there", function()
		for host, backend in pairs({ luv = "inotify", shell = "poll" }) do
			Tree.run({ backend = host }, function(world)
				for _, name in ipairs({ "h", "b", "code", "code/deep" }) do world.mkdir(name) end
				world.start({ hotstrings_dir = world.at("h"), base_dir = world.at("b"), source_dirs = { world.at("code") },
					on_source_change = function() end })
				assert_said(world, "info", { "Arming", backend })
				assert_said(world, "debug", { "Hotstrings", world.at("h") })
				assert_said(world, "debug", { ".lua", world.at("b") })
				assert_said(world, "info", { "source tree", world.at("code"), "2 folder(s)" })
				if host == "luv" then assert_said(world, "debug", { "armed", world.at("code/deep") }) end
				world.watcher.stop()
				world.start({ hotstrings_dir = world.at("absent") })
				assert_said(world, "debug", { "not found", world.at("absent") })
			end)
		end
	end)

	helpers.it("names the source file a restart is for, and why a reload waits", function()
		Tree.run({ backend = "luv" }, function(world)
			world.mkdir("code")
			world.start({ source_dirs = { world.at("code") }, base_dir = world.at("code"), on_source_change = function() end })
			world.emit("code", "a.lua", EDIT)
			world.settle()
			assert_said(world, "info", { "source reload", "a.lua" })
			for _, name in ipairs({ "a", "b", "c", "d" }) do world.emit("code", name .. ".lua", EDIT) end
			world.pump(500)
			assert_said(world, "debug", { "held", "settling" })
		end)
	end)

	helpers.it("names whose watch did not stop or close", function()
		for _, call in ipairs({ "on_stop", "on_close" }) do
			with_personal(nil, function(world)
				world.start({ hotstrings_dir = world.at("p/sub") })
				world[call] = function() return false, "EBUSY" end
				world.on_close = world.on_close or function() return false, "EBUSY" end
				world.watcher.stop()
				assert_said(world, "warn", { "Personal", world.at("p/a.toml") })
				assert_said(world, "warn", { "Source", world.at("p/sub/b.toml") })
			end)
		end
	end)
end)

helpers.describe("file watchers: exact windows", function()
	helpers.it("ends the long quiet and reports a Git hold on their very instant", function()
		Tree.run({ backend = "luv" }, function(world)
			world.mkdir("h")
			world.start({ hotstrings_dir = world.at("h") })
			for _, name in ipairs({ "a.toml", "b.toml", "c.toml", "d.toml" }) do world.emit("h", name, EDIT) end
			helpers.assert_eq({ world.pump(2899), world.watcher.stop() }, { 0, true })
			world.start({ hotstrings_dir = world.at("h") })
			for _, name in ipairs({ "a.toml", "b.toml", "c.toml", "d.toml" }) do world.emit("h", name, EDIT) end
			helpers.assert_eq(world.pump(2900), 1)
		end)
		Tree.run({ backend = "luv" }, function(world)
			world.mkdir(".git"); world.write(".git/HEAD"); world.write(".git/index.lock"); world.mkdir("h")
			world.start({ hotstrings_dir = world.at("h"), base_dir = world.root })
			world.emit("h", "a.toml", EDIT)
			world.pump(500); world.pump(60000)
			helpers.assert_eq(#world.logged("warn"), 1)
		end)
	end)

	helpers.it("counts no edit of an earlier session", function()
		Tree.run({ backend = "luv" }, function(world)
			world.mkdir("h")
			world.start({ hotstrings_dir = world.at("h") })
			for _, name in ipairs({ "a.toml", "b.toml", "c.toml" }) do world.emit("h", name, EDIT) end
			world.watcher.stop()
			world.start({ hotstrings_dir = world.at("h") })
			world.emit("h", "d.toml", EDIT)
			helpers.assert_eq(world.settle(), 1)
			world.emit("h", "", EDIT)
			helpers.assert_eq(world.settle(), 1, "a folder event without a name may be any of its files")
		end)
	end)
end)

helpers.describe("file watchers: the cause of a refusal", function()
	helpers.it("is what the program or the file system answered", function()
		local Shell = require(SHELL)
		for cause, answer in pairs({ ["status 2"] = { false, "", "status 2" }, ["no answer"] = {}, EMFILE = "raise" }) do
			local refused = false
			with_personal({ modules = { [SHELL] = { quote = Shell.quote, exec_checked = function(command)
				if not refused then return Shell.exec_checked(command) end
				if answer == "raise" then error("EMFILE") end
				return answer[1], answer[2], answer[3]
			end } } }, function(world)
				refused = true
				world.emit("p", nil, EDIT); world.settle()
				assert_said(world, "warn", { "refused", cause })
			end)
		end
	end)

	helpers.it("is said again once it came back after a repair", function()
		with_personal(nil, function(world)
			world.write("p/c.toml")
			for time = 1, 2 do
				world.on_start = function(path) if path == world.at("p/c.toml") then return "refuse", nil, "ENOSPC" end end
				world.emit("p", nil, EDIT); world.settle()
				helpers.assert_eq(#world.logged("warn"), time)
				world.on_start = nil
				world.pump(500); world.settle()
				world.remove("p/c.toml"); world.emit("p", nil, EDIT); world.settle(); world.write("p/c.toml")
			end
		end)
	end)

	helpers.it("is that the folder is now a file, or that a date cannot be read", function()
		with_personal(nil, function(world)
			world.remove("p"); world.write("p")
			world.emit("", "p", { rename = true }); world.settle()
			assert_said(world, "warn", { "not a directory", world.at("p") })
		end)
		local popen = io.popen
		io.popen = function(command, ...) if command:find("b.toml", 1, true) then return nil end; return popen(command, ...) end
		local ok, err = pcall(with_personal, { backend = "posix", posix = { stat = function(path)
			local stat = luv.fs_lstat(path)
			return stat and { type = stat.type, dev = stat.dev, ino = stat.ino, mtime = not path:find("b.toml", 1, true) and stat.mtime or nil }
		end } }, function(world)
			assert_said(world, "warn", { "timestamp", world.at("p/sub/b.toml") })
			assert_said(world, "success", { "0 handle(s)" })
		end)
		io.popen = popen
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("file watchers: hosts that answer otherwise", function()
	helpers.it("watches nothing it could not ask about, and asks no program beside libuv", function()
		local popen = io.popen
		for host, expected in pairs({ shell = "0 handle(s)", luv = "4 handle(s)" }) do
			Tree.run({ backend = host }, function(world)
				world.mkdir("h"); world.write("h/a.toml"); world.mkdir("p")
				local asked = 0
				io.popen = function() asked = asked + 1; return nil end
				local ok, err = pcall(world.start, { hotstrings_dir = world.at("h") })
				if ok and host == "luv" then
					local Shell = package.loaded[SHELL]
					local exec_checked = Shell.exec_checked
					Shell.exec_checked = function() return true, "" end
					ok, err = pcall(world.start, { personal_dir = world.at("p") })
					Shell.exec_checked = exec_checked
				end
				io.popen = popen
				if not ok then error(err, 0) end
				local records = world.logged("success")
				helpers.assert_contains(records[#records], expected, host)
				helpers.assert_eq(asked > 0, host == "shell", host)
			end)
		end
	end)

	helpers.it("watches a selected file that is empty", function()
		for _, host in ipairs({ "luv", "posix", "shell" }) do
			Tree.run({ backend = host }, function(world)
				assert(assert(io.open(world.at("me.toml"), "w")):close())
				world.start({ personal_dir = world.at("me.toml") })
				helpers.assert_eq(#world.logged("warn"), 0, host)
				assert_said(world, "success", { host == "luv" and "2 handle(s)" or "1 handle(s)" })
			end)
		end
	end)

	helpers.it("can watch another personal folder after one it refused", function()
		Tree.run({ backend = "luv" }, function(world)
			world.write("plain"); world.mkdir("p")
			world.start({ personal_dir = world.at("plain") })
			world.start({ personal_dir = world.at("p") })
			helpers.assert_eq(world.armed(), { ".", "p" })
		end)
	end)

	helpers.it("reads the kinds of files in English and keeps their complaints out of the driver's output", function()
		local Shell, stat = require(SHELL), SystemCommands.path("stat")
		local spoken, noise = {}, ""
		with_personal({ backend = "shell", modules = { [SHELL] = { quote = Shell.quote, exec_checked = function(command)
			local first, last = command:find(stat, 1, true)
			if first then
				local _, language = Shell.exec_checked("LC_ALL=fr; export LC_ALL; " .. command:sub(1, first - 1) .. "/bin/sh -c 'echo $LC_ALL' "
					.. command:sub(last + 1))
				spoken[language or ""] = true
			end
			local _, heard = Shell.exec_checked("{ " .. command .. "; } 2>&1; true")
			if heard and heard:find("No such file", 1, true) then noise = noise .. heard end
			return Shell.exec_checked(command)
		end } } }, function(world)
			world.remove("p")
			world.pump(500); world.pump(500)
			helpers.assert_eq({ spoken, noise }, { { ["C\n"] = true }, "" })
		end)
	end)
end)
