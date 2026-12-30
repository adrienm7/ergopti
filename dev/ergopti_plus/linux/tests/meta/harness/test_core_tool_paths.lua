--- tests/meta/harness/test_core_tool_paths.lua

--- ==============================================================================
--- MODULE: Core Tools Are Named Through the Resolver in Tests
--- DESCRIPTION:
--- Production names every program by the path the trusted resolver answers
--- (decision-absolute-command-paths). Alpine keeps the core tools in /bin and
--- has no /usr/bin copy, so a test that ran `/usr/bin/mkdir`, or expected
--- production to have named it, failed there and only there: about 180 cases of
--- the Alpine row on 2026-12-21, while every merged-/usr distribution passed.
--- A test names such a tool with helpers.program(name).
--- ==============================================================================

local helpers = require("tests.helpers")
local Manifest = require("tests.test_manifest")
local DriverTests = require("tests.lua.core_lifecycle.driver_tests")

-- The core tools Alpine (busybox and its coreutils package) installs in /bin.
local BIN_TOOLS = {}
for _, name in ipairs({ "bash", "cat", "chmod", "chown", "cp", "date", "dd", "df", "echo", "grep", "kill", "ln",
	"ls", "mkdir", "mknod", "mktemp", "mv", "ps", "pwd", "rm", "rmdir", "sed", "sleep", "stat", "stty", "sync",
	"tar", "touch", "uname" }) do BIN_TOOLS[name] = true end

-- Modules whose /usr/bin text is data no host ever runs, each with its reason.
local INERT = {
	["tests.unit.core.process.test_system_commands"] = "keys of the in-memory file system the resolver is tested over",
	["tests.unit.core.process.test_shell_runner_adapter"] = "injection payloads the quoting must keep inert",
	["tests.unit.updater.ui.update_check.test_bridge"] = "an injection payload the bridge must refuse",
	["tests.unit.core.lifecycle.test_xkb_rmlvo"] = "an injection payload the parser must refuse",
}

--- The first core tool a source names by a literal /usr/bin path, comments aside.
--- @param source string Lua source.
--- @return string|nil name
local function literal_tool(source)
	for line in source:gmatch("[^\n]+") do
		if not line:match("^%s*%-%-") then
			for name in line:gmatch("/usr/bin/([%w_-]+)") do
				if BIN_TOOLS[name] then return name end
			end
		end
	end
	return nil
end

helpers.describe("tests name the core tools through the resolver", function()
	helpers.it("no test module spells a core tool's /usr/bin path", function()
		helpers.assert_true(#Manifest > 400, "the scan must see the whole suite, saw " .. #Manifest)
		local offenders, inert = {}, {}
		for _, module_name in ipairs(Manifest) do
			if module_name ~= "tests.meta.harness.test_core_tool_paths" then
				local path = DriverTests.path(helpers.driver_root(), module_name)
				local file = assert(io.open(path, "rb"))
				local source = assert(file:read("*a"))
				assert(file:close())
				local name = literal_tool(source)
				if name and INERT[module_name] then inert[module_name] = true
				elseif name then offenders[#offenders + 1] = module_name .. ": " .. name end
			end
		end
		helpers.assert_eq(offenders, {}, "use helpers.program(name): Alpine has these tools in /bin only")
		for module_name in pairs(INERT) do
			helpers.assert_true(inert[module_name] == true, "stale exemption: " .. module_name)
		end
	end)

	helpers.it("the scan sees a literal command and skips a comment", function()
		helpers.assert_eq(literal_tool('os.execute("/usr/bin/mkdir -p x")'), "mkdir")
		helpers.assert_nil(literal_tool('-- "/usr/bin/mkdir"\nos.execute("/usr/bin/env true")'))
	end)

	helpers.it("helpers.program answers a file this host can run", function()
		for _, name in ipairs({ "mkdir", "rm", "sleep" }) do
			local path = helpers.program(name)
			local file = io.open(path, "rb")
			helpers.assert_true(file ~= nil, name .. " is named by a path this host has: " .. path)
			file:close()
		end
	end)
end)
