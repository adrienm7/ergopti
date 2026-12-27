--- tests/unit/shortcuts/lifecycle/test_personal_source_creation.lua

--- ==============================================================================
--- MODULE: How the personal source is created and reported (Linux)
--- DESCRIPTION:
--- An existing file costs no command, a created template and a run file are
--- logged once under the module's tag, a file another writer created first is
--- kept, a refused folder stays quiet on the daemon's error output, and a
--- second load says why it is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

--- A fresh module over a scratch folder, removed afterwards.
--- @param body function Receives the module and the context { dir, path, logs }.
local function with_folder(body)
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute("mkdir -p '" .. dir .. "'"))
	local context = { dir = dir, path = dir .. "/personal_shortcuts.lua", logs = {} }
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			context.logs[#context.logs + 1] = tag .. " " .. level .. ": " .. string.format(message, ...)
		end
	end }))
	replace("settings.engine.paths", { config = function() return context.path end })
	local previous = package.loaded["shortcuts.engine.personal_shortcuts"]
	package.loaded["shortcuts.engine.personal_shortcuts"] = nil
	local ok, err = pcall(function()
		body(require("shortcuts.engine.personal_shortcuts"), context)
	end)
	package.loaded["shortcuts.engine.personal_shortcuts"] = previous
	put_back()
	os.execute("rm -rf '" .. dir .. "'")
	if not ok then error(err, 0) end
end

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local content = handle:read("*a")
	handle:close()
	return content
end

local function write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

--- Runs body while the shell port hands every command to answer.
local function with_shell(answer, body)
	local Shell = require("core.process.adapters.shell_runner")
	Shell._set_runner(answer)
	local ok, err = pcall(body)
	Shell._set_runner(nil)
	if not ok then error(err, 0) end
end

local TAG = "shortcuts.engine.personal_shortcuts "

helpers.describe("Linux personal shortcuts: creation and reports", function()
	helpers.it("(mutation-personal) an existing file is ready without any command", function()
		with_folder(function(Personal, context)
			write(context.path, "-- mine\n")
			local commands = 0
			with_shell(function() commands = commands + 1 return true end, function()
				helpers.assert_eq(Personal.ensure(context.path), true)
			end)
			helpers.assert_eq(commands, 0)
			helpers.assert_eq(context.logs, {})
		end)
	end)

	helpers.it("(mutation-personal) a created template and its run are each logged", function()
		with_folder(function(Personal, context)
			helpers.assert_eq(Personal.load(), true)
			helpers.assert_eq(context.logs, {
				TAG .. "info: Personal shortcuts template created at '" .. context.path .. "'.",
				TAG .. "start: Running '" .. context.path .. "'…",
				TAG .. "success: Ran '" .. context.path .. "'.",
			})
		end)
	end)

	helpers.it("(mutation-personal) a file another writer created first is kept and ready", function()
		with_folder(function(_, context)
			local Real = require("core.fs.adapters.file_system")
			replace("core.fs.adapters.file_system", setmetatable({
				write_new = function(path, content)
					write(path, "-- theirs\n")
					return Real.write_new(path, content)
				end,
			}, { __index = Real }))
			package.loaded["shortcuts.engine.personal_shortcuts"] = nil
			local Personal = require("shortcuts.engine.personal_shortcuts")
			helpers.assert_eq(Personal.ensure(context.path), true)
			helpers.assert_eq(read(context.path), "-- theirs\n")
			helpers.assert_eq(context.logs, {})
		end)
	end)

end)

helpers.describe("Linux personal shortcuts: folders and reloads", function()
	helpers.it("(mutation-personal) a file at the root needs no folder", function()
		with_folder(function()
			local written = {}
			replace("core.fs.adapters.file_system", {
				exists = function() return false end,
				write_new = function(path) written[#written + 1] = path return true end,
			})
			package.loaded["shortcuts.engine.personal_shortcuts"] = nil
			local Personal = require("shortcuts.engine.personal_shortcuts")
			with_shell(function() return false end, function()
				helpers.assert_eq(Personal.ensure("/personal_shortcuts.lua"), true)
			end)
			helpers.assert_eq(written, { "/personal_shortcuts.lua" })
		end)
	end)

	helpers.it("(mutation-personal) a refused folder prints nothing on the daemon's error output", function()
		with_folder(function(Personal, context)
			write(context.dir .. "/blocker", "")
			local errors = context.dir .. "/errors"
			with_shell(function(command)
				local status = os.execute("{ " .. command .. " ; } 2>'" .. errors .. "'")
				return status == true or status == 0
			end, function()
				helpers.assert_eq(Personal.ensure(context.dir .. "/blocker/inner/personal_shortcuts.lua"), false)
			end)
			helpers.assert_eq(read(errors), "")
		end)
	end)

	helpers.it("(mutation-personal) a second load says it was already done", function()
		with_folder(function(Personal)
			Personal.load()
			local ok, err = pcall(Personal.load)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("personal shortcuts already loaded in this process", 1, true) ~= nil,
				tostring(err))
		end)
	end)
end)
