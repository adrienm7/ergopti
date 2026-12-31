--- common/tests/lua/apps/program_providers_mutation_contract.lua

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
		helpers.assert_eq({ Shared.MAX_SCAN, Shared.MAX_CHOICES, Shared.MAX_SCRIPT_NAME_BYTES, Shared.MAX_ARGUMENT_BYTES,
			Shared.MAX_CATALOGUE_BYTES, Shared.MAX_PATH_BYTES, Shared.MAX_PATH_DIRECTORIES, Shared.MAX_SAFE_INTEGER },
			{ 256, 64, 4096, 1048576, 65536, 16384, 128, 9007199254740991 })
	end)
end

--- The cases both readers of the catalogue replay (the Windows one too).
local function shared_cases(helpers, F)
	local Shared, Json = F.Shared, F.Json
	local path = helpers.driver_root() .. "/../common/tests/corpus/shortcuts/program_provider_vectors.json"
	local handle = assert(io.open(path, "r"), "cannot open " .. path)
	local vectors = assert(Json.decode(handle:read("*a")), "the program provider vectors are not valid JSON")
	handle:close()

	helpers.it("admits the texts of the shared cases and no other", function()
		local accepted, refused = 0, 0
		for _, vector in ipairs(vectors.texts) do
			local texts = { provider_id = "tool", command = "tool", extension = "tl" }
			texts[vector.text] = vector.value
			local found = Shared.catalogue(F.raw({ F.provider(texts.provider_id, "script", { texts.extension },
				{ linux = { texts.command } }) }), "linux")
			helpers.assert_eq(found ~= nil, vector.accepted, vector.text .. " " .. Json.encode(vector.value))
			if vector.accepted then accepted = accepted + 1 else refused = refused + 1 end
		end
		helpers.assert_eq({ accepted >= 8, refused >= 15 }, { true, true }, "both answers are exercised")
	end)

	--- Scripts whose names have the lengths a limit asks for.
	local function folder(count, longest)
		local f = F.session()
		for index = 1, count do
			local name = string.format("%05d.sh", index)
			if longest then name = string.rep("a", longest - #name) .. name end
			f.file(name, true, false)
		end
		return f
	end
	local FIELDS = { folder_entries = "MAX_SCAN", choices = "MAX_CHOICES", name_bytes = "MAX_SCRIPT_NAME_BYTES",
		arguments_bytes = "MAX_ARGUMENT_BYTES", path_bytes = "MAX_PATH_BYTES", path_folders = "MAX_PATH_DIRECTORIES",
		catalogue_bytes = "MAX_CATALOGUE_BYTES" }
	local reached = {
		folder_entries = function(count) return folder(count).owner.discover() end,
		choices = function(count) return folder(count).owner.discover() end,
		name_bytes = function(bytes) return folder(1, bytes).owner.discover() end,
		arguments_bytes = function(bytes)
			local f = folder(1)
			return f.owner.resolve(f.key("00001.sh"), Json.array({ string.rep("a", bytes) }))
		end,
	}

	helpers.it("stops at the limits of the shared cases", function()
		for _, vector in ipairs(vectors.limits) do
			helpers.assert_eq(Shared[FIELDS[vector.limit]], vector.value, vector.limit)
			if type(vector.past) == "string" then
				local at, past = reached[vector.limit](vector.value), reached[vector.limit](vector.value + 1)
				helpers.assert_eq(at ~= nil, true, vector.limit .. ": the limit itself is admitted")
				if vector.past == "refused" then
					helpers.assert_nil(past, vector.limit .. ": one more is refused")
				else
					helpers.assert_eq({ #at.choices, at.truncated, #past.choices, past.truncated },
						{ vector.value, false, vector.value, true }, vector.limit)
				end
			end
		end
		helpers.assert_eq(#vectors.limits, 7)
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

	helpers.describe("program provider shared cases", function()
		shared_cases(helpers, F)
	end)

	require("tests.lua.apps.program_discovery_mutation_contract")(helpers)
	require("tests.lua.apps.program_confirmation_mutation_contract")(helpers)
end
