--- _shared/tests/lua/settings_scope/scope_projection_mutation_contract.lua

--- ==============================================================================
--- MODULE: Scope Projection Boundary Contract
--- DESCRIPTION:
--- Pins three small readers of the configuration scopes: the persisted program
--- value of a binding, the `[script]` override candidates and the reload of a
--- started layout emulation, each with every refusal it can answer.
--- ==============================================================================

local LayoutReload = require("settings.engine.scope.layout_emulation_reload")
local Program = require("settings.engine.program_parameter")
local Projection = require("settings.engine.scope.script_override_projection")

local EMULATION = "layouts.engine.registry.emulation"

local helpers

--- The driver's equality assertion, bound once the contract is registered.
local function eq(...)
	return helpers.assert_eq(...)
end

local function encoded(executable, arguments, version)
	return '{"version":' .. (version or "1") .. ',"executable":' .. executable .. ',"arguments":' .. (arguments or "[]") .. "}"
end

--- Registers the cases of "program parameter (boundaries)".
local function cases_program_parameter()
	helpers.it("decodes a program into a detached executable and literal arguments", function()
		eq(Program.parse(encoded('"/usr/bin/env"'), "posix"), { executable = "/usr/bin/env", arguments = {} })
		eq(Program.parse(encoded('"/bin/echo"', '["a b","$HOME",""]'), "posix"),
			{ executable = "/bin/echo", arguments = { "a b", "$HOME", "" } })
		eq(Program.parse(encoded('"/bin/\\u00e9"', '["\\u00e9"]'), "posix"),
			{ executable = "/bin/\195\169", arguments = { "\195\169" } })
	end)

	helpers.it("accepts only the absolute paths of the caller's syntax", function()
		local cases = {
			{ "posix", "/", true }, { "posix", "bin/sh", false }, { "posix", "~/sh", false }, { "posix", "a/b", false },
			{ "posix", "C:\\a.exe", false }, { "posix", "", false },
			{ "windows", "C:\\a.exe", true }, { "windows", "c:/a.exe", true }, { "windows", "C:a.exe", false },
			{ "windows", "1:\\a.exe", false }, { "windows", "/bin/sh", false }, { "windows", "xC:\\a.exe", false },
			{ "windows", "\\\\server\\share\\a.exe", true }, { "windows", "\\\\server\\share", false },
			{ "windows", "\\\\server", false }, { "windows", "\\server\\share\\a.exe", false },
			{ "windows", "\\\\?\\C:\\a.exe", false }, { "windows", "\\\\.\\C:\\a.exe", false },
			{ "windows", "a.exe", false }, { "windows", "", false },
		}
		for _, case in ipairs(cases) do
			local syntax, path, accepted = case[1], case[2], case[3]
			local parsed = Program.parse(encoded('"' .. path:gsub("\\", "\\\\") .. '"'), syntax)
			eq(parsed, accepted and { executable = path, arguments = {} } or nil, syntax .. " " .. path)
		end
	end)

	helpers.it("answers nil, never an error, for every other value", function()
		local valid = encoded('"/bin/sh"')
		eq(Program.parse(valid, "posix") ~= nil, true)
		local refused = {
			number = 1, blank = "", malformed = "{", scalar = "3", text = '"/bin/sh"', null = "null", array = "[]",
			filled_array = '["/bin/sh"]', empty = "{}", versionless = '{"executable":"/bin/sh","arguments":[]}',
			argumentless = '{"version":1,"executable":"/bin/sh"}', programless = '{"version":1,"arguments":[]}',
			extra = '{"version":1,"executable":"/bin/sh","arguments":[],"cwd":"/"}',
			swapped = '{"version":1,"executable":"/bin/sh","argument":[]}',
			later = encoded('"/bin/sh"', "[]", "2"), earlier = encoded('"/bin/sh"', "[]", "0"),
			quoted_version = encoded('"/bin/sh"', "[]", '"1"'), null_version = encoded('"/bin/sh"', "[]", "null"),
			number_program = encoded("1"), null_program = encoded("null"), zero_program = encoded('"/bin/\\u0000sh"'),
			invalid_program = encoded('"/bin/\255"'), object_arguments = encoded('"/bin/sh"', "{}"),
			text_arguments = encoded('"/bin/sh"', '"-c"'), null_arguments = encoded('"/bin/sh"', "null"),
			number_argument = encoded('"/bin/sh"', '["-c",1]'), zero_argument = encoded('"/bin/sh"', '["a\\u0000b"]'),
			invalid_argument = encoded('"/bin/sh"', '["\255"]'), null_argument = encoded('"/bin/sh"', "[null]"),
		}
		for label, value in pairs(refused) do eq(Program.parse(value, "posix"), nil, label) end
		eq(Program.parse(nil, "posix"), nil)
		eq(Program.parse(valid, "macos"), nil, "a driver name is no path syntax")
		eq(Program.parse(valid, false), nil)
	end)
end


--- Registers the cases of "script override projection (boundaries)".
local function cases_script_override_projection()
	helpers.it("lists every candidate of [script] in key order with its exact source", function()
		local nested = { deep = 1 }
		local rows, detail = Projection.prepare({ script = {
			locale = "fr", reading_font = nested, [""] = "blank", [3] = "listed", log = false, spacing = 2,
		}, features = { ignored = true } })
		eq(detail, nil)
		eq(rows, {
			{ section = "script", key = "", path = { "" }, value = "blank", accepted = false },
			{ section = "script", key = 3, path = { 3 }, value = "listed", accepted = false },
			{ section = "script", key = "locale", path = { "locale" }, value = "fr", accepted = true },
			{ section = "script", key = "log", path = { "log" }, value = false, accepted = true },
			{ section = "script", key = "reading_font", path = { "reading_font" }, value = nested, accepted = false },
			{ section = "script", key = "spacing", path = { "spacing" }, value = 2, accepted = true },
		})
	end)

	helpers.it("projects no row without a [script] table and refuses a document that is none", function()
		eq(Projection.prepare({}), {})
		eq(Projection.prepare({ script = "fr" }), {})
		local rows, detail = Projection.prepare("script")
		eq({ rows == nil, detail }, { true, "Override document is not a table" })
	end)
end


--- Reloads and returns the log lines and the number of reload calls.
local function reload(answer, through_module)
	local lines, calls = {}, 0
	local function sink(level)
		return function(log, format, ...) lines[#lines + 1] = level .. "|" .. log .. "|" .. string.format(format, ...) end
	end
	local emulation = { reload_if_started = function()
		calls = calls + 1
		if answer == "raise" then error("session lost", 0) end
		return answer
	end }
	local previous = package.loaded[EMULATION]
	if through_module then package.loaded[EMULATION] = emulation end
	local called, failure = pcall(LayoutReload.reload, not through_module and emulation or nil,
		{ error = sink("error"), warn = sink("warn") }, "layout_scope")
	package.loaded[EMULATION] = previous
	assert(called, failure)
	return { calls, lines }
end

--- Registers the cases of "layout emulation reload (boundaries)".
local function cases_layout_emulation_reload()
	helpers.it("reloads the given owner, else the registered one, and logs only a refusal", function()
		for _, through_module in ipairs({ false, true }) do
			eq(reload(true, through_module), { 1, {} })
			eq(reload(nil, through_module), { 1, {} }, "a stopped emulation is no refusal")
			eq(reload(false, through_module),
				{ 1, { "warn|layout_scope|The layout emulation did not reload the rows of the layout scope." } })
			eq(reload("raise", through_module),
				{ 1, { "error|layout_scope|The layout emulation reload raised after the layout scope: session lost." } })
		end
	end)
end




--- Registers the contract on a driver's test helpers.
--- @param test_helpers table The driver's helpers module.
return function(test_helpers)
	helpers = test_helpers
	helpers.describe("program parameter (boundaries)", function()
		cases_program_parameter()
	end)
	helpers.describe("script override projection (boundaries)", function()
		cases_script_override_projection()
	end)
	helpers.describe("layout emulation reload (boundaries)", function()
		cases_layout_emulation_reload()
	end)
end
