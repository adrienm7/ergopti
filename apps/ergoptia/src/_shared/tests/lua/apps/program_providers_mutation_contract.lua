--- _shared/tests/lua/apps/program_providers_mutation_contract.lua

--- ==============================================================================
--- MODULE: Program Provider Boundary Contract
--- DESCRIPTION:
--- Every admission of the private program discovery: the descriptor catalogue,
--- the native port receipts, the limits and the staleness checks, over
--- recording ports with exact call counts.
--- ==============================================================================

local Fixture = require("tests.lua.apps.program_providers_fixture")

--- Documents and providers the catalogue admits.
local function catalogue_shape_cases(helpers, F)
	local Shared, Json, descriptors, raw = F.Shared, F.Json, F.descriptors, F.raw
	local failed = F.failed
	local function invalid(text)
		local providers, reason = Shared.catalogue(text, "linux")
		failed(providers, reason, "invalid_catalogue")
	end

	local function invalid_with(mutate)
		local list = descriptors()
		mutate(list)
		invalid(raw(list))
	end

	helpers.it("keeps the described providers of the platform, in order", function()
		local function ids(platform)
			local found = {}
			for _, value in ipairs(assert(Shared.catalogue(raw(), platform))) do found[#found + 1] = value.id end
			return found
		end
		helpers.assert_eq(ids("linux"), { "shell", "tool_x", "native" })
		helpers.assert_eq(ids("hs"), { "shell", "native" })
		for _, platform in ipairs({ "ahk", "windows" }) do
			failed(Shared.catalogue(raw(), platform), select(2, Shared.catalogue(raw(), platform)),
				"unsupported_platform")
		end
	end)

	helpers.it("refuses a document of another shape", function()
		for _, text in ipairs({ "{", "7", "null", "[]", '{"version":1}',
			raw(nil, { version = 2 }), raw(nil, { version = "1" }), raw(nil, { extra = 1 }),
			raw(nil, { providers = { a = 1 } }), raw({}) }) do
			invalid(text)
		end
	end)

	helpers.it("refuses a provider with a missing, extra or repeated field", function()
		invalid_with(function(list) list[1] = "shell" end)
		invalid_with(function(list) list[1].extra = true end)
		invalid_with(function(list) list[1].prefix = nil end)
		invalid_with(function(list) list[1].id = 3 end)
		invalid_with(function(list) list[1].id = "" end)
		invalid_with(function(list) list[1].id = "Shell" end)
		invalid_with(function(list) list[1].id = "sh2" end)
		invalid_with(function(list) list[2].id = "shell" end)
		invalid_with(function(list) list[1].mode = "binary" end)
		invalid_with(function(list) list[1].extensions = { a = "sh" } end)
		invalid_with(function(list) list[1].prefix = { a = "x" } end)
	end)

	helpers.it("refuses unknown platforms, command shapes and command names", function()
		invalid_with(function(list) list[1].commands = "sh" end)
		invalid_with(function(list) list[1].commands = Json.array({ "sh" }) end)
		invalid_with(function(list) list[1].commands.bsd = Json.array({ "sh" }) end)
		invalid_with(function(list) list[1].commands.ahk = "sh" end)
		invalid_with(function(list) list[1].commands.linux = Json.array({}) end)
		for _, command in ipairs({ "", "/bin/sh", "sh -c", "sh\0", 4 }) do
			invalid_with(function(list) list[1].commands.linux = Json.array({ "sh", command }) end)
		end
		local list = descriptors()
		list[1].commands.linux = Json.array({ "A_b.c-9" })
		helpers.assert_eq(#assert(Shared.catalogue(raw(list), "linux")), 3)
	end)

	helpers.it("refuses an unclean prefix and a malformed or repeated extension", function()
		for _, argument in ipairs({ "a\0", 5 }) do
			invalid_with(function(list) list[2].prefix = Json.array({ "-a", argument }) end)
		end
		for _, extension in ipairs({ "", "1sh", "SH", "s.h", "s_h", 6 }) do
			invalid_with(function(list) list[1].extensions = Json.array({ "sh", extension }) end)
		end
		invalid_with(function(list) list[2].extensions = Json.array({ "sh" }) end)
		local list = descriptors()
		list[1].extensions = Json.array({ "a9", "z0" })
		helpers.assert_eq(#assert(Shared.catalogue(raw(list), "linux")), 3)
	end)
end

--- The ports a session needs and its retirement.
local function session_cases(helpers, F)
	local Shared, raw, session, failed = F.Shared, F.raw, F.session, F.failed
	helpers.it("requires its ports before it owns a session", function()
		local good = session().ports
		local function refused(ports, reason, text)
			local owner, why = Shared.new("linux", text or raw(), ports)
			failed(owner, why, reason)
		end
		refused(nil, "ports_unavailable")
		refused("ports", "ports_unavailable")
		for _, name in ipairs({ "route", "list", "identity", "interpreter" }) do
			local ports = {}
			for key, value in pairs(good) do ports[key] = value end
			ports[name] = nil
			refused(ports, "ports_unavailable")
		end
		local ports = {}
		for key, value in pairs(good) do ports[key] = value end
		ports.retire = "no"
		refused(ports, "ports_unavailable")
		local retiring = {}
		for key, value in pairs(good) do retiring[key] = value end
		retiring.retire = function() return true end
		helpers.assert_eq(assert(Shared.new("linux", raw(), retiring)).invalidate(), true)
		refused(good, "invalid_catalogue", "{}")
		local owner, why = Shared.new("win", raw(), good)
		failed(owner, why, "unsupported_platform")
	end)

	helpers.it("settles retirement only on a literal receipt", function()
		local f = session()
		helpers.assert_eq(f.owner.invalidate(), true, "no retire port owes nothing")
		local answer
		f.ports.retire = function() if answer == "throw" then error("private") end return answer end
		for _, case in ipairs({ { true, true }, { "yes", false }, { false, false }, { "throw", false } }) do
			answer = case[1]
			helpers.assert_eq(f.owner.invalidate(), case[2])
		end
	end)
end

--- The declared bounds.
local function limit_cases(helpers, F)
	local Shared = F.Shared
	helpers.it("keeps the declared bounds", function()
		helpers.assert_eq({ Shared.MAX_SCAN, Shared.MAX_CHOICES, Shared.MAX_NAME_BYTES, Shared.MAX_ARGUMENT_BYTES,
			Shared.MAX_CATALOGUE_BYTES, Shared.MAX_PATH_BYTES, Shared.MAX_PATH_DIRECTORIES, Shared.MAX_SAFE_INTEGER },
			{ 256, 64, 4096, 1048576, 65536, 16384, 128, 9007199254740991 })
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local F = Fixture(helpers)
	helpers.describe("program provider limits", function()
		limit_cases(helpers, F)
	end)

	helpers.describe("program provider catalogue", function()
		catalogue_shape_cases(helpers, F)
		session_cases(helpers, F)
	end)

	require("tests.lua.apps.program_discovery_mutation_contract")(helpers)
	require("tests.lua.apps.program_confirmation_mutation_contract")(helpers)
end
