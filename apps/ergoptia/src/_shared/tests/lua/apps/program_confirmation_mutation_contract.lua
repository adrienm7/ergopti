--- _shared/tests/lua/apps/program_confirmation_mutation_contract.lua

--- ==============================================================================
--- MODULE: Program Confirmation Contract
--- DESCRIPTION:
--- What a confirmed choice builds, and every change that makes it stale.
--- ==============================================================================

local Fixture = require("tests.lua.apps.program_providers_fixture")

--- The three steps a confirmation case takes on one discovered file.
local function confirmation_steps(helpers, F)
	local Parameter, session, failed = F.Parameter, F.session, F.failed

	local function discovered(name, readable, executable)
		local f = session()
		f.file(name, readable, executable)
		return f, f.key(name)
	end

	local function program(f, key, arguments)
		local scalar, reason = f.owner.resolve(key, arguments)
		helpers.assert_nil(reason)
		return assert(Parameter.parse(scalar, "posix"))
	end

	local function stale(f, key)
		local value, reason = f.owner.resolve(key, {})
		failed(value, reason, "stale_discovery")
	end
	return discovered, program, stale
end

--- The argv and the keys of a discovery.
local function argument_cases(helpers, F)
	local ROOT, session, failed = F.ROOT, F.session, F.failed
	local discovered, program, stale = confirmation_steps(helpers, F)
	helpers.it("builds the interpreter argv: prefix, script, then the arguments", function()
		local f, key = discovered("a.px", true, false)
		helpers.assert_eq(program(f, key, { "one", "" }),
			{ executable = "/bin/px", arguments = { "-a", "-b", ROOT .. "/a.px", "one", "" } })
		helpers.assert_eq(f.calls.interpreter[#f.calls.interpreter], { "px" })
		f, key = discovered("run", false, true)
		helpers.assert_eq(program(f, key, { "x" }), { executable = ROOT .. "/run", arguments = { "x" } })
	end)

	helpers.it("knows only the keys of the current discovery", function()
		local f, key = discovered("a.sh", true, false)
		for _, bad in ipairs({ "1:2", "", 7 }) do
			local value, reason = f.owner.resolve(bad, {})
			failed(value, reason, "stale_discovery")
		end
		f.packet()
		stale(f, key)
		f.owner.invalidate()
		stale(f, "2:1")
		stale(session(), "1:1")
	end)

	helpers.it("builds a program the saved-action parser reads from any accepted bytes", function()
		local f, key = discovered("é \"\\\n.sh", true, false)
		local bytes = {}
		for code = 1, 127 do bytes[#bytes + 1] = string.char(code) end
		local arguments = { table.concat(bytes), "é \226\128\168 \240\159\153\130 \239\191\191", "" }
		helpers.assert_eq(program(f, key, arguments),
			{ executable = "/bin/sh", arguments = { ROOT .. "/é \"\\\n.sh", arguments[1], arguments[2], "" } })
	end)

	helpers.it("counts argument bytes across the whole list", function()
		local f, key = discovered("a.sh", true, false)
		local half = string.rep("x", 524288)
		helpers.assert_eq(#program(f, key, { half, half }).arguments, 3)
		for _, arguments in ipairs({ { half, half, "x" }, { "a", 2 }, { "a\0" }, { "\255" }, { [2] = "a" },
			{ name = "a" }, "arguments" }) do
			local value, reason = f.owner.resolve(key, arguments)
			failed(value, reason, "invalid_arguments")
		end
		local value, reason = f.owner.resolve(key, nil)
		failed(value, reason, "invalid_arguments")
	end)
end

--- Files and sessions that changed since.
local function changed_target_cases(helpers, F)
	local ROOT, failed = F.ROOT, F.failed
	local discovered, _, stale = confirmation_steps(helpers, F)
	helpers.it("refuses a changed script", function()
		for _, change in ipairs({ { "token", "new" }, { "kind", "other" }, { "readable", false } }) do
			local f, key = discovered("a.sh", true, false)
			f.identities[ROOT .. "/a.sh"][change[1]] = change[2]
			stale(f, key)
		end
		local f, key = discovered("a.sh", true, false)
		f.identities[ROOT .. "/a.sh"] = nil
		stale(f, key)
	end)

	helpers.it("refuses a program that lost its executable bit", function()
		local f, key = discovered("run", true, true)
		f.identities[ROOT .. "/run"].executable = false
		stale(f, key)
	end)

	helpers.it("refuses a changed interpreter file or selection", function()
		for _, change in ipairs({ { "token", "new" }, { "kind", "other" }, { "executable", false } }) do
			local f, key = discovered("a.sh", true, false)
			f.identities["/bin/sh"][change[1]] = change[2]
			f.answer = function() return { executable = "/bin/sh", token = "int:sh" } end
			stale(f, key)
		end
		for _, answer in ipairs({
			function() error("native") end,
			function() return "/bin/sh" end,
			function() return nil, "unavailable" end,
			function() return { executable = "/bin/px", token = "int:sh" } end,
			function() return { executable = "/bin/sh", token = "new" } end,
		}) do
			local f, key = discovered("a.sh", true, false)
			f.answer = answer
			stale(f, key)
		end
		local f, key = discovered("a.sh", true, false)
		f.identities["/bin/sh"] = nil
		stale(f, key)
	end)

	helpers.it("refuses a moved route without probing the filesystem", function()
		local f, key = discovered("a.sh", true, false)
		f.root, f.calls.identity = "/other", {}
		stale(f, key)
		helpers.assert_eq(f.calls.identity, {})
	end)

	helpers.it("forgets the discovery after a native crash while resolving", function()
		local f, key = discovered("a.sh", true, false)
		local script = f.identities[ROOT .. "/a.sh"]
		f.identities[ROOT .. "/a.sh"] = setmetatable({}, { __index = function() error("native") end })
		local value, reason = f.owner.resolve(key, {})
		failed(value, reason, "native_refused")
		f.identities[ROOT .. "/a.sh"] = script
		stale(f, key)
	end)

	helpers.it("refuses a session that moved while the interpreter was asked", function()
		for _, change in ipairs({ function(f) f.root = "/other" end, function(f) f.owner.invalidate() end,
			function(f) f.identities[ROOT].token = "new" end }) do
			local f, key = discovered("a.sh", true, false)
			f.on_interpreter = function() change(f) end
			stale(f, key)
		end
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local F = Fixture(helpers)
	helpers.describe("program confirmation", function()
		argument_cases(helpers, F)
		changed_target_cases(helpers, F)
	end)
end
