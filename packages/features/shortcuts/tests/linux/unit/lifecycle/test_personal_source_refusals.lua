--- tests/unit/shortcuts/lifecycle/test_personal_source_refusals.lua

--- ==============================================================================
--- MODULE: The personal source when it cannot be made (Linux)
--- DESCRIPTION:
--- A missing configuration folder is created for the template; a folder or a
--- file that cannot be made is reported by name, nothing is opened and nothing
--- is run.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

--- A fresh module over a scratch folder, removed afterwards.
--- @param body function Receives the module, the folder and the log lines.
local function with_folder(body)
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute("mkdir -p '" .. dir .. "'"))
	local logs, target = {}, { path = dir .. "/personal_shortcuts.lua" }
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(_, message, ...) logs[#logs + 1] = level .. ": " .. string.format(message, ...) end
	end }))
	replace("settings.engine.paths", { config = function()
		if target.path == nil then error("no configuration folder") end
		return target.path
	end })
	local previous = package.loaded["shortcuts.engine.personal_shortcuts"]
	package.loaded["shortcuts.engine.personal_shortcuts"] = nil
	local ok, err = pcall(body, require("shortcuts.engine.personal_shortcuts"), dir, logs, target)
	package.loaded["shortcuts.engine.personal_shortcuts"] = previous
	put_back()
	os.execute("chmod -R u+w '" .. dir .. "' && rm -rf '" .. dir .. "'")
	if not ok then error(err, 0) end
end

local function write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

helpers.describe("Linux personal shortcuts: what cannot be made", function()
	helpers.it("(mutation-personal) a missing folder is created, private to the user", function()
		with_folder(function(Personal, dir, _, target)
			target.path = dir .. "/new/inner/personal_shortcuts.lua"
			helpers.assert_eq(Personal.path_for_editing(), target.path)
			local handle = assert(io.open(target.path, "rb"))
			helpers.assert_eq(handle:read("*a"), Personal.TEMPLATE)
			handle:close()
		end)
	end)

	helpers.it("(mutation-personal) a folder a file stands in the way of is reported", function()
		with_folder(function(Personal, dir, logs)
			write(dir .. "/blocker", "")
			helpers.assert_eq(Personal.ensure(dir .. "/blocker/inner/personal_shortcuts.lua"), false)
			helpers.assert_eq(logs, { "error: The configuration folder '" .. dir .. "/blocker/inner' could not be created." })
		end)
	end)

	helpers.it("(mutation-personal) a template that cannot be written opens and runs nothing", function()
		with_folder(function(Personal, dir, logs, target)
			assert(os.execute("chmod 500 '" .. dir .. "'"))
			helpers.assert_eq(Personal.ensure(target.path), false)
			helpers.assert_true(logs[1]:find("error: The personal shortcuts template could not be created at '"
				.. target.path .. "': ", 1, true) == 1, logs[1])
			helpers.assert_eq(Personal.path_for_editing(), nil)
			while #logs > 0 do table.remove(logs) end
			helpers.assert_eq(Personal.load(), false)
			helpers.assert_eq(#logs, 1, "only the creation refusal: nothing was run")
		end)
	end)

	helpers.it("(mutation-personal) an unresolvable configuration folder has no personal path", function()
		with_folder(function(Personal, _, logs, target)
			for _, value in ipairs({ false, "" }) do
				target.path = value or nil
				helpers.assert_eq(Personal.path(), nil)
				helpers.assert_eq(Personal.ensure(value or nil), false)
				helpers.assert_eq(logs[#logs], "error: The personal shortcuts path is not resolvable.")
			end
		end)
	end)

	helpers.it("(mutation-personal) a file that runs is logged with its path, an error with its line", function()
		with_folder(function(Personal, _, logs, target)
			write(target.path, "local x = 1\nerror('boom')\n")
			helpers.assert_eq(Personal.load(), false)
			helpers.assert_eq(logs[1], "start: Running '" .. target.path .. "'…")
			helpers.assert_true(logs[2]:find(":2: boom", 1, true) ~= nil, logs[2])
		end)
	end)
end)
