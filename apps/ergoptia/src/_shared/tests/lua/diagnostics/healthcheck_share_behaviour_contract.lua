--- _shared/tests/lua/diagnostics/healthcheck_share_behaviour_contract.lua

--- ==============================================================================
--- TEST: Closed diagnostic sharing, rule by rule
--- DESCRIPTION:
--- Each projection rule at its limits, the error facts classifier, the page
--- check admission and the exact readable report and form fields built from a
--- small schema whose English labels are the keys themselves.
--- ==============================================================================

local Share = require("diagnostics.engine.healthcheck.share")
local Json = require("core.text.engine.json")

-- Set by the entry point below, before any case is registered.
local helpers, FACTS

--- Projects one value through one rule, as the only leaf of a snapshot.
local function project(value, rule)
	local schema = { share_policy = { version = 1, projection = { kind = "object", fields = {
		driver = { kind = "enum", values = { "linux" } }, v = rule } } } }
	return Share.snapshot({ driver = "linux", v = value }, schema).v
end

local function keeps(rule, values)
	for _, value in ipairs(values) do
		helpers.assert_eq(project(value, rule), value, rule.kind .. " keeps " .. tostring(value))
	end
end

local function drops(rule, values)
	for _, value in ipairs(values) do
		helpers.assert_eq(project(value, rule), nil, rule.kind .. " drops " .. tostring(value))
	end
end

--- Registers the "diagnostic sharing: scalar rules" cases.
local function describe_scalar_rules()
	helpers.describe("diagnostic sharing: scalar rules", function()
		helpers.it("keeps numbers within the bounds and safe magnitude", function()
			keeps({ kind = "number" }, { 0, -2.5, 9007199254740991, -9007199254740991 })
			drops({ kind = "number" }, { 9007199254740992, -9007199254740992, 0 / 0, math.huge, "1", true })
			keeps({ kind = "number", minimum = 2, maximum = 4 }, { 2, 2.5, 4 })
			drops({ kind = "number", minimum = 2, maximum = 4 }, { 1.9, 4.1 })
			keeps({ kind = "integer" }, { -1, 3 })
			drops({ kind = "integer" }, { 1.5 })
		end)

		helpers.it("maps booleans from true, false, 1 and 0 only", function()
			local rule = { kind = "boolean" }
			helpers.assert_eq(project(true, rule), true)
			helpers.assert_eq(project(1, rule), true)
			helpers.assert_eq(project(false, rule), false)
			helpers.assert_eq(project(0, rule), false)
			drops(rule, { 2, "true" })
		end)

		helpers.it("answers an enum's default for anything unlisted", function()
			local rule = { kind = "enum", values = { "a", "b" }, default = "unknown" }
			keeps(rule, { "a", "b" })
			for _, value in ipairs({ "c", "A", 1 }) do helpers.assert_eq(project(value, rule), "unknown") end
			helpers.assert_eq(project(nil, rule), "unknown")
			drops({ kind = "enum", values = { "a" } }, { "z" })
		end)

		helpers.it("keeps a hash of 7 to 64 hex digits", function()
			local rule = { kind = "hash" }
			keeps(rule, { "abcdef0", string.rep("F", 64) })
			drops(rule, { "abcdef", string.rep("a", 65), "abcdefg", 1234567 })
		end)

		helpers.it("reduces a commit with its origin to the hash", function()
			local rule = { kind = "commit" }
			helpers.assert_eq(project("abcdef012 (git)", rule), "abcdef012")
			helpers.assert_eq(project("abcdef012 (build)", rule), "abcdef012")
			helpers.assert_eq(project("abcdef012", rule), "abcdef012")
			drops(rule, { "abcdef012 (other)", "abc (git)", "abcdef012 git" })
		end)

		helpers.it("keeps an ISO UTC instant only", function()
			local rule = { kind = "utc" }
			keeps(rule, { "2026-01-02T03:04:05Z", "2026-01-02T03:04:05.123456789Z" })
			drops(rule, { "2026-01-02T03:04:05", "2026-01-02 03:04:05Z", "2026-01-02T03:04:05+01:00",
				"2026-01-02T03:04:05." .. string.rep("1", 10) .. "Z", "x2026-01-02T03:04:05Z" })
		end)

		helpers.it("keeps a version of two to four number groups", function()
			local rule = { kind = "version" }
			keeps(rule, { "1.2", "1.2.3", "1.2.3.4", "0.0.0-dev.156", "3.0.0-beta2" })
			drops(rule, { "1", "1.2.3.4.5", "1..2", "1.2.", ".1.2", "v1.2", "1.2-rc1", "1.2 ", "1.2.x", "12" })
		end)

		helpers.it("extracts a runtime version between a known prefix and suffix", function()
			local rule = { kind = "runtime", prefixes = { "Lua ", "" }, suffixes = { " 64-bit", "" } }
			helpers.assert_eq(project("Lua 5.4.1 64-bit", rule), "5.4.1")
			helpers.assert_eq(project("Lua 5.4", rule), "5.4")
			helpers.assert_eq(project("2.1", rule), "2.1")
			drops(rule, { "Ruby 3.1", "Lua x", "Lua 5.4 32-bit" })
		end)

		helpers.it("keeps an operating system name of a known family only", function()
			local rule = { kind = "platform_name", families = { "macOS", "Arch Linux" } }
			keeps(rule, { "macOS", "macOS Sequoia", "macos 15.1 (24B83)", "Arch Linux + kde/plasma, rolling: x-y!", "macOS " .. string.rep("1", 58) })
			drops(rule, { "macOSX", "Windows 11", "macOS\n", "macOS _", "macOS @host", "macOS " .. string.rep("1", 59), "my macOS" })
		end)

		helpers.it("fails on an unknown rule kind", function()
			local err = helpers.assert_throws(function() project("x", { kind = "path" }) end)
			helpers.assert_eq(tostring(err):match("Unknown diagnostic.*"), "Unknown diagnostic sharing rule")
		end)
	end)
end

--- Registers the "diagnostic sharing: setting rows, objects and arrays" cases.
local function describe_structures()
	helpers.describe("diagnostic sharing: setting rows, objects and arrays", function()
		local rule = { kind = "setting_row" }
		local function row(setting, kind, value)
			return project({ setting = setting, type = kind, value = value, extra = "x" }, rule)
		end

		helpers.it("keeps a row whose value matches its type's grammar", function()
			for _, case in ipairs({
				{ "enum", "e" }, { "boolean", "true" }, { "boolean", "false" }, { "number", "-12.5" }, { "number", "1e+15" },
				{ "number", string.rep("1", 24) }, { "enum", "a_b+c-1" }, { "enum", string.rep("e", 40) },
				{ "text", "123456" }, { "list", "0" },
			}) do
				helpers.assert_eq(row("a.b-c_1", case[1], case[2]), { setting = "a.b-c_1", type = case[1], value = case[2] })
			end
			helpers.assert_eq(row(string.rep("s", 96), "list", "1").value, "1")
		end)

		helpers.it("drops the whole row when any part is outside its grammar", function()
			for _, case in ipairs({
				{ "boolean", "yes" }, { "number", string.rep("1", 25) }, { "number", "abc" }, { "number", "1e999" },
				{ "number", "0x10" }, { "number", "+1" }, { "number", "1.2.3" }, { "enum", "" }, { "enum", "a b" },
				{ "enum", "a/b" }, { "enum", string.rep("e", 41) }, { "text", "" }, { "text", "1234567" },
				{ "list", "a" }, { "path", "1" },
			}) do
				helpers.assert_eq(row("a", case[1], case[2]), nil, case[1] .. " " .. case[2])
			end
			for _, setting in ipairs({ "", string.rep("s", 97), "a..b", ".a", "a.", "a b", "a/b", 1 }) do
				helpers.assert_eq(row(setting, "list", "1"), nil, tostring(setting))
			end
			helpers.assert_eq(row("a", 1, "1"), nil)
			helpers.assert_eq(row("a", "list", 1), nil)
			drops(rule, { "row" })
		end)

		helpers.it("projects only declared object fields, filling enum defaults", function()
			local object = { kind = "object", fields = {
				a = { kind = "integer" }, b = { kind = "enum", values = { "x" }, default = "unknown" }, c = { kind = "integer" },
			} }
			helpers.assert_eq(project({ a = 1, secret = "s", c = "no" }, object), { a = 1, b = "unknown" })
			helpers.assert_eq(project("text", object), {})
		end)

		helpers.it("projects an array up to its cap, skipping rejected items", function()
			local array = { kind = "array", item = { kind = "integer" }, max_items = 2 }
			local out = project({ 1, "x", 2, 3 }, array)
			helpers.assert_eq({ out[1], out[2], out[3] }, { 1, 2 })
			helpers.assert_eq(Json.encode(out), "[1,2]")
			helpers.assert_eq(Json.encode(project("no", array)), "[]")
			helpers.assert_eq(#project({ 1, 2, 3 }, { kind = "array", item = { kind = "integer" } }), 3)
		end)
	end)
end

local function facts(entries, source)
	return Share.error_facts(entries, source or "ring", FACTS)
end

local function events(entry)
	local out = facts({ entry }).events
	local list = {}
	for index = 1, #out do list[index] = out[index] end
	return list
end

--- Registers the "diagnostic sharing: recent error facts" cases.
local function describe_error_facts()
	helpers.describe("diagnostic sharing: recent error facts", function()
		helpers.it("extracts only bounded numbers and listed codes", function()
			helpers.assert_eq(events("x Own w failed: exit (-5) tail"), { { entry_index = 1, code = "exit", exit_code = -5 } })
			helpers.assert_eq(events("Own  failed: exit (10)"), { { entry_index = 1, code = "exit", exit_code = 10 } })
			helpers.assert_eq(events("Own w failed: pong 9"), { { entry_index = 1, code = "pong", sequence = 9 } })
			helpers.assert_eq(events("Own w failed: no ready"), { { entry_index = 1, code = "ready" } })
			helpers.assert_eq(events("Import broke at (x) (exit=7, cause=private"),
				{ { entry_index = 1, code = "import", exit_code = 7 } })
			helpers.assert_eq(events("[diag] code=webkit private words"), { { entry_index = 1, code = "webkit" } })
			for _, entry in ipairs({
				"Own w failed: exit (11)", "Own w failed: exit (-6)", "Own w failed: exit (007)", "Own w failed: exit (1.5)",
				"Own w failed: exit (3", "Own w failed: pong 0", "Own w failed: pong 9 extra", "Own w failed: no ready yet",
				"Other w failed: no ready", "w failed: Own no ready", "Own failed: no ready", "Own w no ready",
				"Import broke (exit=100,", "Import broke (code=7,", "[diag] code=lgix", "[diag] code=",
				"first\nOwn w failed: no ready",
			}) do
				helpers.assert_eq(events(entry), {}, entry)
			end
		end)

		helpers.it("counts entries and excluded entries, keeping each entry's index", function()
			local got = facts({ "noise", 42, "Own w failed: no ready" }, "errors_file")
			helpers.assert_eq(got.observed, true)
			helpers.assert_eq(got.source, "errors_file")
			helpers.assert_eq(got.qualification, "log_observation_only")
			helpers.assert_eq(got.examined_entries, 3)
			helpers.assert_eq(got.excluded_entries, 2)
			helpers.assert_eq(got.events[1], { entry_index = 3, code = "ready" })
		end)

		helpers.it("observes only a dense list, and names only the two real sources", function()
			for _, entries in ipairs({ "text", { x = "a" }, { [0] = "a" }, { [1.5] = "a" }, { [1] = "a", [3] = "b" } }) do
				local got = facts(entries)
				helpers.assert_eq(got.observed, false)
				helpers.assert_eq(got.examined_entries, 0)
			end
			helpers.assert_eq(facts({}).observed, true)
			helpers.assert_eq(facts({}, "ring").source, "ring")
			helpers.assert_eq(facts({}, "secret").source, "unavailable")
			helpers.assert_eq(facts(nil).observed, false)
			helpers.assert_eq(Json.encode(facts({}).events), "[]")
		end)
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	local fixture = require("tests.lua.diagnostics.healthcheck_share.fixture")
	FACTS = fixture.FACTS
	describe_scalar_rules()
	describe_structures()
	describe_error_facts()
	require("tests.lua.diagnostics.healthcheck_share.document_behaviour_contract")(helpers, fixture)
	require("tests.lua.diagnostics.healthcheck_share.page_checks_behaviour_contract")(helpers, fixture)
end
