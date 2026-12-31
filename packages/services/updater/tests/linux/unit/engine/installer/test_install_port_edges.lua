--- tests/unit/updater/engine/installer/test_install_port_edges.lua

--- ==============================================================================
--- MODULE: Installer Port Edges
--- DESCRIPTION:
--- A source path that climbs to the root's own child, the interpreter the
--- daemon cannot read, and an extraction that restores neither the archive's
--- owner nor its permissions.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs body with os.execute recording its commands and succeeding.
local function recording(body)
	local commands, real = {}, os.execute
	os.execute = function(command) commands[#commands + 1] = command; return true end
	local ok, failure = pcall(body)
	os.execute = real
	assert(ok, failure)
	return commands
end

--- compile_bytecode with a readlink answering the given length.
local function compiled(length)
	local held = package.loaded.ffi
	package.loaded.ffi = {
		cdef = function() end,
		new = function(_, size) return { size = size } end,
		C = { readlink = function() return length end },
		string = function() return "/usr/bin/luajit" end,
	}
	local result
	local commands = recording(function()
		local installer = helpers.load_module("updater.engine.installer")
		result = installer.DEFAULT_OPS.compile_bytecode("/fixture/root")
	end)
	package.loaded.ffi = held
	package.loaded["updater.engine.installer"] = nil
	return result, #commands
end

helpers.describe("installer port edges", function()
	helpers.it("(install-interpreter) compiles only with a whole interpreter path", function()
		for _, length in ipairs({ 1, 4095 }) do
			helpers.assert_eq({ compiled(length) }, { true, 1 }, length)
		end
		for _, length in ipairs({ -1, 0, 4096 }) do
			helpers.assert_eq({ compiled(length) }, { false, 0 }, length)
		end
	end)

	helpers.it("(install-extract) never restores the archive's owner or permissions", function()
		local commands = recording(function()
			local installer = helpers.load_module("updater.engine.installer")
			helpers.assert_eq(installer.DEFAULT_OPS.extract("/fixture/a.tar.gz", "/fixture/work"), true)
		end)
		helpers.assert_eq(#commands, 1)
		helpers.assert_contains(commands[1], " --no-same-owner")
		helpers.assert_contains(commands[1], " --no-same-permissions")
	end)

	helpers.it("(install-origin-top) follows a climb from a top-level folder", function()
		local installer = helpers.load_module("updater.engine.installer")
		local context = installer.resolve("/opt/../usr/share/app/manager.lua",
			function() return false end, function() return nil end)
		helpers.assert_eq(context.kind, "package")
		helpers.assert_eq(context.reason, require("diagnostics._generated.adapter_errors").UPDATER_PACKAGE_OWNED)
	end)
end)
