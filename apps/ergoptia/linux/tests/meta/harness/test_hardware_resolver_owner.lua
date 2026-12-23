--- tests/meta/harness/test_hardware_resolver_owner.lua

--- ==============================================================================
--- MODULE: Hardware Scripts Own the Trusted Resolver
--- DESCRIPTION:
--- Production modules run every program by its trusted path, and the resolver
--- raises until its process initialised it. A hardware script is a process of
--- its own, started without the test runner, so it must own that init: with the
--- fixture module, the engine itself, or tests.helpers. The unit suite never
--- starts these scripts, so one that forgets it fails only on the E2E runners,
--- which is how forty steps turned red at once.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Scripts that run no program, with why they must not load the resolver either.
local WITHOUT_RESOLVER = {
	["run_fd_sha256_native.lua"] = "its gate runs it in a tree holding only the digest's own modules",
}

--- Whether a module name is a production one, of this driver or shared.
--- @param name string
--- @return boolean
local function is_production(name)
	if name:sub(1, 6) == "tests." then return false end
	local file = name:find(".", 1, true) and package.searchpath(name, package.path)
	return file ~= nil and file ~= false
end

--- The first production module a script loads without owning the resolver.
--- @param source string The script's text.
--- @return string|nil module Nil when the script needs or lacks nothing.
local function unowned_module(source)
	local code = ("\n" .. source):gsub("\n[ \t]*%-%-[^\n]*", "\n")
	if code:find("system_commands", 1, true) or code:find("tests.helpers", 1, true) then return nil end
	for name in code:gmatch("require%(?%s*[\"']([%w_.]+)[\"']") do
		if is_production(name) then return name end
	end
	return nil
end

--- The first test module a script loads although its modules are those of an
--- installed tree, which ships no tests/.
--- @param source string The script's text.
--- @return string|nil module
local function missing_when_installed(source)
	local code = ("\n" .. source):gsub("\n[ \t]*%-%-[^\n]*", "\n")
	if not code:find("/lib/ergopti", 1, true) then return nil end
	return code:match("require%(?%s*[\"'](tests%.[%w_.]+)[\"']")
end

helpers.describe("hardware scripts own the trusted resolver (hardware-resolver-owner)", function()
	helpers.it("every hardware script that loads production modules initialises the resolver", function()
		local root = helpers.driver_root():gsub("[/\\]$", "") .. "/tests/hardware"
		local paths = assert(require("tests.lua.core.runner_discovery").files(root, function(file)
			return file:match("%.lua$") ~= nil
		end, {}))
		helpers.assert_true(#paths > 100, "hardware inventory too small: " .. #paths)
		local offenders, excepted = {}, {}
		local absent = {}
		for _, path in ipairs(paths) do
			local file = assert(io.open(path, "rb"))
			local source = file:read("*a")
			file:close()
			local name = unowned_module(source)
			local relative = path:sub(#root + 2)
			local lost = missing_when_installed(source)
			if lost then absent[#absent + 1] = relative .. " loads " .. lost end
			if name and WITHOUT_RESOLVER[relative] then excepted[relative] = true
			elseif name then offenders[#offenders + 1] = relative .. " loads " .. name end
		end
		for relative in pairs(WITHOUT_RESOLVER) do
			helpers.assert_true(excepted[relative], relative .. " no longer needs its exception")
		end
		helpers.assert_eq(table.concat(offenders, "\n"), "",
			"add require(\"tests.support.core.system_commands_init\") after the script's package.path")
		helpers.assert_eq(table.concat(absent, "\n"), "", "start the resolver from the engine itself: SystemCommands.init")
	end)

	helpers.it("a script of the installed tree loads no test module", function()
		local installed = "local root = prefix .. \"/lib/ergopti\"\npackage.path = root .. \"/?.lua\"\n"
		helpers.assert_eq(missing_when_installed(installed .. "require(\"tests.support.core.system_commands_init\")\n"),
			"tests.support.core.system_commands_init")
		helpers.assert_eq(missing_when_installed(installed .. "require(\"core.process.engine.system_commands\")\n"), nil)
		helpers.assert_eq(missing_when_installed("require(\"tests.support.core.system_commands_init\")\n"), nil)
	end)

	helpers.it("the rule names a script without the init, and accepts each way to own it", function()
		local bare = "local Shell = require(\"core.process.adapters.shell_runner\")\n"
		helpers.assert_eq(unowned_module(bare), "core.process.adapters.shell_runner")
		helpers.assert_eq(unowned_module("-- system_commands is only named in a comment\n" .. bare),
			"core.process.adapters.shell_runner")
		helpers.assert_eq(unowned_module("require(\"tests.support.core.system_commands_init\")\n" .. bare), nil)
		helpers.assert_eq(unowned_module("local helpers = require(\"tests.helpers\")\n" .. bare), nil)
		helpers.assert_eq(unowned_module("local uv = require(\"luv\")\nlocal ffi = require(\"ffi\")\n"), nil)
	end)
end)
