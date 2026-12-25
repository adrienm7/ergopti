--- _shared/tests/lua/apps/program_discovery_mutation_contract.lua

--- ==============================================================================
--- MODULE: Program Discovery Contract
--- DESCRIPTION:
--- Every admission of the private program discovery: interpreters, identities,
--- listings, limits and staleness.
--- ==============================================================================

local Fixture = require("tests.lua.apps.program_providers_fixture")

--- What a discovery lists and offers.
local function listing_cases(helpers, F)
	local ROOT, session, labels = F.ROOT, F.session, F.labels
	helpers.it("asks each script interpreter and lists the runnable files sorted by name", function()
		local f = session()
		f.file("z.SH", true, false)
		f.file("b.px", true, false)
		f.file("a.p2", true, false)
		f.file("m", false, true)
		f.file("c.txt", true, true)
		f.file("unread.sh", false, true)
		f.file("plain.txt", true, false)
		f.file("noext", true, false)
		f.names[#f.names + 1] = "gone.sh"
		f.names[#f.names + 1] = "sub.sh"
		f.identities[ROOT .. "/sub.sh"] = { kind = "directory", token = "sub" }
		local packet = f.packet()
		helpers.assert_eq(f.calls.interpreter, { { "sh", "dash" }, { "px" } })
		helpers.assert_eq(f.calls.list, { { ROOT, 256 } })
		helpers.assert_eq(packet, {
			providers = { { id = "shell", available = true }, { id = "tool_x", available = true },
				{ id = "native", available = true } },
			truncated = false,
			choices = {
				{ key = "1:1", provider = "tool_x", label = "a.p2" },
				{ key = "1:2", provider = "tool_x", label = "b.px" },
				{ key = "1:3", provider = "native", label = "c.txt" },
				{ key = "1:4", provider = "native", label = "m" },
				{ key = "1:5", provider = "shell", label = "z.SH" },
			},
		})
		helpers.assert_eq(f.packet().choices[1].key, "2:1", "each discovery mints fresh keys")
	end)

	helpers.it("reports a missing interpreter and does not run its scripts as programs", function()
		local f = session()
		f.interpreters.px = nil
		f.file("x.px", true, true)
		f.file("y.sh", true, false)
		local packet = f.packet()
		helpers.assert_eq(packet.providers[2], { id = "tool_x", available = false, reason = "interpreter_unavailable" })
		helpers.assert_eq(packet.providers[1], { id = "shell", available = true })
		helpers.assert_eq(labels(packet), { "y.sh:shell" })
	end)

	helpers.it("gives an unmatched program to the executable provider, wherever it is declared", function()
		local list = F.descriptors()
		table.insert(list, 1, table.remove(list, 3))
		local f = session({ providers = list })
		f.file("tool", true, true)
		helpers.assert_eq(labels(f.packet()), { "tool:native" })
	end)

	helpers.it("keeps the listing's own truncation", function()
		local f = session()
		f.file("a.sh", true, false)
		f.truncated = true
		helpers.assert_eq(f.packet().truncated, true)
	end)

	helpers.it("offers at most sixty-four choices and says when more existed", function()
		local f = session()
		for index = 1, 64 do f.file(string.format("%03d.sh", index), true, false) end
		local packet = f.packet()
		helpers.assert_eq({ #packet.choices, packet.truncated }, { 64, false })
		helpers.assert_eq(packet.choices[64].label, "064.sh")
		f.file("065.sh", true, false)
		packet = f.packet()
		helpers.assert_eq({ #packet.choices, packet.truncated }, { 64, true })
		helpers.assert_eq(packet.choices[64].label, "064.sh")
	end)
end

--- The route, interpreter and identity receipts.
local function receipt_cases(helpers, F)
	local ROOT, session, failed = F.ROOT, F.session, F.failed
	helpers.it("refuses an unusable route before asking anything", function()
		for _, root in ipairs({ "relative", "", "/a\0b", "/a\255", 3 }) do
			local f = session()
			f.root = root
			local packet, reason = f.owner.discover()
			failed(packet, reason, "route_unavailable")
			helpers.assert_eq(#f.calls.interpreter, 0)
		end
		local f = session()
		f.on_route = function() error("native") end
		local packet, reason = f.owner.discover()
		failed(packet, reason, "route_unavailable")
	end)

	helpers.it("refuses an interpreter receipt it cannot verify", function()
		local good = { executable = "/bin/sh", token = "int:sh" }
		local cases = {
			function() error("native") end,
			function() return nil end,
			function() return nil, "denied" end,
			function() return "/bin/sh" end,
			function() return { executable = "bin/sh", token = "rel" } end,
			function() return { executable = "/bin/sh" } end,
			function() return { executable = "/bin/sh", token = "" } end,
			function() return { executable = "/bin/sh", token = "other" } end,
			function() return { executable = "/bin/absent", token = "int:sh" } end,
		}
		for index, answer in ipairs(cases) do
			local f = session()
			f.identities["bin/sh"] = { kind = "file", token = "rel", readable = true, executable = true }
			f.answer = answer
			local packet, reason = f.owner.discover()
			helpers.assert_nil(packet, "case " .. index)
			helpers.assert_eq(reason, "interpreter_refused", "case " .. index)
		end
		for _, change in ipairs({ { "executable", false }, { "kind", "other" }, { "readable", "yes" } }) do
			local f = session()
			f.answer = function() return good end
			f.identities["/bin/sh"][change[1]] = change[2]
			local packet, reason = f.owner.discover()
			failed(packet, reason, "interpreter_refused")
		end
	end)

	helpers.it("accepts any clean non-empty interpreter token", function()
		local f = session()
		f.identities["/bin/sh"].token = "Z"
		helpers.assert_eq(f.packet().providers[1], { id = "shell", available = true })
	end)

end

--- What each identity receipt of the script directory admits.
local function identity_cases(helpers, F)
	local ROOT, session, failed = F.ROOT, F.session, F.failed
	helpers.it("accepts only complete identity receipts", function()
		for _, receipt in ipairs({ "dir", { kind = "directory" }, { kind = "directory", token = "" },
			{ kind = "socket", token = "t" }, { kind = "file", token = "t", readable = true },
			{ kind = "file", token = "t", executable = true }, { kind = "directory", token = "a\0" } }) do
			local f = session()
			f.identities[ROOT] = receipt
			local packet, reason = f.owner.discover()
			failed(packet, reason, "identity_refused")
		end
		local f = session()
		f.on_identity = function(path) if path == ROOT then error("native") end end
		local packet, reason = f.owner.discover()
		failed(packet, reason, "identity_refused")
		f = session()
		f.ports.identity = function(path)
			if path == ROOT then return nil, "denied" end
			return f.identities[path]
		end
		packet, reason = f.owner.discover()
		failed(packet, reason, "identity_refused")
	end)

	helpers.it("answers an absent directory as empty and refuses another kind of entry", function()
		local f = session()
		f.identities[ROOT] = nil
		local packet = f.packet()
		helpers.assert_eq({ packet.choices, packet.truncated, #packet.providers }, { {}, false, 3 })
		helpers.assert_eq(#f.calls.list, 0)
		f.identities[ROOT] = { kind = "other", token = "link" }
		local value, reason = f.owner.discover()
		failed(value, reason, "route_unavailable")
		helpers.assert_eq(#f.calls.list, 0)
	end)
end

--- Anything that moved during a discovery.
local function staleness_cases(helpers, F)
	local Json, ROOT, session, failed = F.Json, F.ROOT, F.session, F.failed
	helpers.it("goes stale when the route or the session changes before the listing", function()
		local f = session()
		f.on_interpreter = function() f.root = "/other" end
		local packet, reason = f.owner.discover()
		failed(packet, reason, "stale_discovery")
		helpers.assert_eq(#f.calls.list, 0)
		for _, change in ipairs({ function(s) s.root = "/other" end, function(s) s.owner.invalidate() end }) do
			for _, missing in ipairs({ false, true }) do
				f = session()
				if missing then f.identities[ROOT] = nil end
				f.on_identity = function(path) if path == ROOT then change(f) end end
				packet, reason = f.owner.discover()
				failed(packet, reason, "stale_discovery")
				helpers.assert_eq(#f.calls.list, 0)
			end
		end
	end)

	helpers.it("does not probe a script directory the session has already left", function()
		for _, change in ipairs({ function(s) s.root = "/other" end, function(s) s.owner.invalidate() end }) do
			local f = session()
			f.on_interpreter = function() change(f) end
			local packet, reason = f.owner.discover()
			failed(packet, reason, "stale_discovery")
			helpers.assert_eq(f.calls.identity, { "/bin/sh", "/bin/px" })
		end
	end)

	helpers.it("goes stale when anything moved during the listing", function()
		local changes = {
			function(f) f.root = "/other" end,
			function(f) f.owner.invalidate() end,
			function(f) f.identities[ROOT] = { kind = "directory", token = "replaced" } end,
			function(f) f.identities[ROOT] = { kind = "other", token = "dir" } end,
			function(f) f.identities[ROOT] = nil end,
			function(f)
				local seen = false
				f.on_identity = function(path)
					if path == ROOT and not seen then seen = true; f.root = "/other" end
				end
			end,
			function(f) f.on_identity = function(path) if path == ROOT then f.owner.invalidate() end end end,
		}
		for index, change in ipairs(changes) do
			local f = session()
			f.file("a.sh", true, false)
			f.on_list = function() change(f) end
			local packet, reason = f.owner.discover()
			helpers.assert_nil(packet, "case " .. index)
			helpers.assert_eq(reason, "stale_discovery", "case " .. index)
		end
	end)

	helpers.it("refuses a listing without a bounded dense name list and a truncation flag", function()
		local crowded = {}
		for index = 1, 257 do crowded[index] = "n" .. index end
		for index, listed in ipairs({ false, "names", { truncated = false }, { names = "a", truncated = false },
			{ names = { [2] = "a" }, truncated = false }, { names = { a = "a" }, truncated = false },
			{ names = { [1.5] = "a" }, truncated = false }, { names = { [0] = "a" }, truncated = false },
			{ names = Json.decode_lossless("null"), truncated = false },
			{ names = crowded, truncated = false }, { names = {} }, { names = {}, truncated = 0 } }) do
			local f = session()
			f.listed = listed
			local packet, reason = f.owner.discover()
			helpers.assert_nil(packet, "case " .. index)
			helpers.assert_eq(reason, "discovery_refused", "case " .. index)
		end
		local f = session()
		f.on_list = function() error("native") end
		local packet, reason = f.owner.discover()
		failed(packet, reason, "discovery_refused")
		f = session()
		table.remove(crowded)
		f.listed = { names = crowded, truncated = false }
		helpers.assert_eq(f.packet().choices, {})
	end)
end

--- File names, refused files and reentry.
local function name_cases(helpers, F)
	local ROOT, session, failed = F.ROOT, F.session, F.failed
	helpers.it("accepts only plain, distinct file names", function()
		for _, name in ipairs({ "", ".", "..", "a/b", "/a", "a\0", "a\255", 3, string.rep("n", 4097) }) do
			local f = session()
			f.names = { "ok.sh", name }
			local packet, reason = f.owner.discover()
			failed(packet, reason, "invalid_discovery")
		end
		local f = session()
		f.names = { "a.sh", "a.sh" }
		local packet, reason = f.owner.discover()
		failed(packet, reason, "invalid_discovery")
		f = session()
		f.names = { string.rep("n", 4096), "..." }
		helpers.assert_eq(f.packet().choices, {})
	end)

	helpers.it("refuses a file whose identity is refused", function()
		local f = session()
		f.file("a.sh", true, false)
		f.identities[ROOT .. "/a.sh"] = { kind = "file", token = "t" }
		local packet, reason = f.owner.discover()
		failed(packet, reason, "identity_refused")
	end)

	helpers.it("is busy while it is already discovering, and recovers from a native crash", function()
		local f = session()
		local nested
		f.on_list = function() nested = { f.owner.discover() } end
		f.file("a.sh", true, false)
		f.packet()
		helpers.assert_eq(nested, { [2] = "busy" })
		f.on_list = nil
		f.listed = setmetatable({}, { __index = function() error("native") end })
		local packet, reason = f.owner.discover()
		failed(packet, reason, "native_refused")
		f.listed = nil
		helpers.assert_eq(#f.packet().choices, 1)
	end)
end

--- No session survives a refusal.
local function refused_session_cases(helpers, F)
	local ROOT, session, failed = F.ROOT, F.session, F.failed
	helpers.it("answers any key as stale after each refused discovery", function()
		local breakers = {
			function(f) f.root = "relative" end,
			function(f) f.listed = "names" end,
			function(f) f.names = { ".." } end,
			function(f) f.identities[ROOT .. "/a.sh"] = { kind = "file", token = "t" } end,
			function(f) f.on_list = function() f.identities[ROOT].token = "moved" end end,
			function(f) f.listed = setmetatable({}, { __index = function() error("native") end }) end,
		}
		for index, breaker in ipairs(breakers) do
			local f = session()
			f.file("a.sh", true, false)
			local key = f.key("a.sh")
			breaker(f)
			helpers.assert_nil((f.owner.discover()), "case " .. index)
			local value, reason = f.owner.resolve(key, {})
			helpers.assert_nil(value)
			helpers.assert_eq(reason, "stale_discovery", "case " .. index)
		end
	end)

	helpers.it("keeps no choice of a discovery refused or crashed after its first file", function()
		local hostile = setmetatable({}, { __index = function() error("native") end })
		for reason_expected, second in pairs({ identity_refused = { kind = "file", token = "t" },
			native_refused = hostile }) do
			local f = session()
			f.file("a.sh", true, false)
			f.file("b.sh", true, false)
			f.identities[ROOT .. "/b.sh"] = second
			local packet, reason = f.owner.discover()
			failed(packet, reason, reason_expected)
			local value, why = f.owner.resolve("1:1", {})
			failed(value, why, "stale_discovery")
		end
	end)

	helpers.it("keeps no choice of a stale discovery once its directory is back", function()
		local f = session()
		f.file("a.sh", true, false)
		f.on_list = function() f.identities[ROOT].token = "moved" end
		local packet, reason = f.owner.discover()
		failed(packet, reason, "stale_discovery")
		f.on_list, f.identities[ROOT].token = nil, "dir"
		local value, why = f.owner.resolve("1:1", {})
		failed(value, why, "stale_discovery")
	end)

	helpers.it("never reissues a key after the picker was retired", function()
		local f = session()
		f.file("a.sh", true, false)
		local first = f.key("a.sh")
		f.owner.invalidate()
		local second = f.key("a.sh")
		helpers.assert_true(first ~= second, "a retired key must not name the new discovery")
		local value, reason = f.owner.resolve(first, {})
		failed(value, reason, "stale_discovery")
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local F = Fixture(helpers)
	helpers.describe("program discovery", function()
		listing_cases(helpers, F)
		receipt_cases(helpers, F)
		identity_cases(helpers, F)
		staleness_cases(helpers, F)
		name_cases(helpers, F)
	end)

	helpers.describe("program discovery leaves no session after a refusal", function()
		refused_session_cases(helpers, F)
	end)
end
