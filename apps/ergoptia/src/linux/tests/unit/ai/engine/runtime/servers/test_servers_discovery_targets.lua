--- tests/unit/ai/engine/runtime/servers/test_servers_discovery_targets.lua

--- ==============================================================================
--- MODULE: Local Server Target And Menu Receipt Tests
--- DESCRIPTION:
--- Proves which address and key a server is reached with, and which menu receipt may
--- still write a model, an address or a key.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.discovery_world")
local run = World.run
local yes = World.yes
local models = World.models
local entry = World.entry
local ALPHA = World.ALPHA
local BETA = World.BETA
local NEEDS_KEY = World.NEEDS_KEY

--- The fields a request is built from, without where the port was read.
local function wire(target)
	return { id = target.id, entry_id = target.entry_id, provider = target.provider, base_url = target.base_url, token = target.token }
end

helpers.describe("Local server targets", function()
	helpers.it("a server without an entry follows its catalogue address, then the running scan", function()
		run(function(Servers, world)
			helpers.assert_nil(Servers.target("absent"))
			helpers.assert_nil(Servers.port_scan("alpha"), "nothing was scanned yet")
			helpers.assert_eq(Servers.target("alpha"), { id = "alpha", base_url = ALPHA, token = "" })
			world.sweep(Servers, {}, { alpha = { base_url = "http://127.0.0.1:9100/v1", source = "settings", port = 9100 },
				beta = { running = false, base_url = "http://127.0.0.1:9200/v1" } })
			helpers.assert_eq(Servers.target("alpha"),
				{ id = "alpha", base_url = "http://127.0.0.1:9100/v1", token = "", port_source = "settings" })
			helpers.assert_eq(Servers.target("beta"), { id = "beta", base_url = BETA, token = "" })
			helpers.assert_eq(Servers.port_scan("alpha"), { running = true, pids = { 5 },
				base_url = "http://127.0.0.1:9100/v1", port = 9100, source = "settings", detail = "fake" })
			world.sweep(Servers, {}, { alpha = { api_key = "secret" } })
			helpers.assert_nil(Servers.port_scan("alpha").api_key, "a found key never leaves this module")
		end)
	end)

	helpers.it("an entry at the default address follows the scan, another address is the user's", function()
		run(function(Servers, world)
			world.entries = { entry({ token = "k" }) }
			helpers.assert_eq(wire(Servers.target("alpha")),
				{ id = "alpha", entry_id = "e1", provider = "alpha", base_url = ALPHA, token = "k" })
			world.sweep(Servers, {}, { alpha = { base_url = "http://127.0.0.1:9100/v1", source = "listening" } })
			for _, stored in ipairs({ ALPHA, "" }) do
				world.entries[1].base_url = stored
				local target = Servers.target("alpha")
				helpers.assert_eq(target.base_url, "http://127.0.0.1:9100/v1")
				helpers.assert_eq(target.port_source, "listening")
			end
			world.entries[1].base_url = "http://10.0.0.2:7000/v1"
			local target = Servers.target("alpha")
			helpers.assert_eq(target.base_url, "http://10.0.0.2:7000/v1")
			helpers.assert_eq(target.port_source, "user")
			world.sweep(Servers, {}, { alpha = { running = false, base_url = "http://127.0.0.1:9100/v1" } })
			world.entries[1].base_url = ""
			helpers.assert_eq(Servers.target("alpha").base_url, ALPHA, "a stopped server gives no address")
		end)
	end)

	helpers.it("the active matching entry wins, and an exact provider before a generic one", function()
		run(function(Servers, world)
			local generic = entry({ id = "generic", provider = "openai", token = "g" })
			local first, second = entry({ id = "first" }), entry({ id = "second" })
			world.entries = { generic, first, second }
			helpers.assert_eq(Servers.target("alpha").entry_id, "first")
			world.active = second
			helpers.assert_eq(Servers.target("alpha").entry_id, "second")
			world.active = generic
			helpers.assert_eq(Servers.target("alpha").entry_id, "first", "an exact entry beats the active generic one")
			world.entries = { generic }
			helpers.assert_eq(wire(Servers.target("alpha")),
				{ id = "alpha", entry_id = "generic", provider = "openai", base_url = ALPHA, token = "g" })
			world.active = entry({ id = "elsewhere", provider = "beta" })
			helpers.assert_eq(Servers.target("alpha").entry_id, "generic")
		end)
	end)
end)

helpers.describe("Local server targets (2)", function()
	helpers.it("a configured view answers only for its own unchanged entry", function()
		run(function(Servers, world)
			world.entries = { entry({ id = "own", provider = "openai", base_url = "http://127.0.0.1:7777/v1", token = "t" }) }
			helpers.assert_eq(Servers.order(), { "alpha", "beta", "configured:own" })
			helpers.assert_eq(Servers.servers()["configured:own"].label, "OpenAI-like")
			helpers.assert_eq(Servers.target("configured:own"), { id = "configured:own", entry_id = "own", provider = "openai",
				base_url = "http://127.0.0.1:7777/v1", token = "t" })
			local entries = package.loaded["ai.engine.settings.api_entries"]
			local original = entries.get
			for _, changed in ipairs({ false, { provider = "openai_compat" }, { base_url = "http://127.0.0.1:7778/v1" } }) do
				entries.get = function(id)
					local found = original(id)
					if changed == false then return nil end
					local copy = {}
					for key, value in pairs(found) do copy[key] = changed[key] or value end
					return copy
				end
				helpers.assert_nil(Servers.target("configured:own"))
			end
			entries.get = original
			world.entries = {}
			helpers.assert_eq(Servers.order(), { "alpha", "beta" })
			helpers.assert_nil(Servers.target("configured:own"))
		end)
	end)

	helpers.it("each reader sees an entry added since the last one", function()
		for _, provider in ipairs({ "openai", "openai_compat" }) do
			local added = { entry({ id = "own", provider = provider, base_url = "http://127.0.0.1:7777/v1" }) }
			run(function(Servers, world)
				Servers.order()
				world.entries = added
				helpers.assert_eq(Servers.target("configured:own").provider, provider)
			end)
			run(function(Servers, world)
				Servers.order()
				world.entries = added
				helpers.assert_eq(#Servers.views(), 3)
				helpers.assert_eq(Servers.views()[3].id, "configured:own")
				package.loaded["ai.engine.settings.api_entries"].get = function() return nil end
				helpers.assert_eq(#Servers.views(), 2, "a row whose entry is gone is not shown")
			end)
		end
	end)

	helpers.it("the returned order is the caller's own copy", function()
		run(function(Servers)
			local order = Servers.order()
			order[1] = "changed"
			helpers.assert_eq(Servers.order(), { "alpha", "beta" })
		end)
	end)
end)

helpers.describe("Local server menu receipts and writes", function()
	helpers.it("a receipt holds until the source, the target, the configuration or the verdict changes", function()
		local changes = {
			source = function(_, world) world.source = {} end,
			token = function(_, world) world.entries[1].token = "other" end,
			address = function(_, world) world.entries[1].base_url = "http://10.0.0.3:1/v1" end,
			entry = function(_, world) world.entries[1].id = "e2" end,
			provider = function(_, world) world.entries[1].provider = "openai" end,
			cancel = function(Servers) Servers.cancel() end,
			shutdown = function(Servers) Servers.shutdown() end,
			sweep = function(Servers, world) world.sweep(Servers, { ["9001"] = models("m1", "m3") }) end,
			configuration = function(Servers) Servers.apply(Servers.capture("beta"), { base_url = "http://127.0.0.1:5/v1" }, yes) end,
		}
		for name, change in pairs(changes) do
			run(function(Servers, world)
				world.entries = { entry() }
				world.sweep(Servers, { ["9001"] = models("m1", "m2") })
				local receipt = Servers.capture("alpha")
				helpers.assert_eq(Servers.is_current(receipt), true, name)
				helpers.assert_eq(Servers.is_current(receipt, "m2"), true, name)
				world.sweep(Servers, { ["9001"] = models("m1", "m2") })
				helpers.assert_eq(Servers.is_current(receipt, "m1"), true, "an identical sweep changes nothing")
				change(Servers, world)
				helpers.assert_eq(Servers.is_current(receipt), false, name)
			end)
		end
	end)

	helpers.it("a model is current only while the answering server still lists it", function()
		run(function(Servers, world)
			helpers.assert_eq(Servers.is_current({}), false, "an unknown receipt")
			helpers.assert_eq(Servers.is_current(nil), false)
			world.sweep(Servers, { ["9001"] = models("m1"), ["9002"] = NEEDS_KEY })
			helpers.assert_eq(Servers.is_current(Servers.capture("alpha"), "m2"), false)
			helpers.assert_eq(Servers.is_current(Servers.capture("alpha"), "m1"), true)
			helpers.assert_eq(Servers.is_current(Servers.capture("beta"), "m1"), false, "a server asking for a key lists nothing")
			local receipt = Servers.capture("alpha")
			Servers.result("alpha").models[2] = "m2"
			helpers.assert_eq(Servers.is_current(receipt, "m1"), false, "the list grew")
			Servers.result("alpha").models[2] = nil
			Servers.result("alpha").models[1] = "m9"
			helpers.assert_eq(Servers.is_current(receipt, "m9"), false, "the list was replaced")
			Servers.result("alpha").models[1] = "m1"
			helpers.assert_eq(Servers.is_current(receipt, "m1"), true)
			Servers.result("alpha").base_url = "http://127.0.0.1:1/v1"
			helpers.assert_eq(Servers.is_current(receipt, "m1"), false, "another address answered")
		end)
	end)

	helpers.it("no receipt is given without a source, a target or an open owner", function()
		run(function(Servers, world)
			helpers.assert_type(Servers.capture("alpha"), "table")
			helpers.assert_eq(Servers.is_current(Servers.capture("alpha"), "m"), false, "nothing was swept")
			helpers.assert_nil(Servers.capture("absent"))
			world.source = nil
			helpers.assert_nil(Servers.capture("alpha"))
			world.source = {}
			Servers.shutdown()
			helpers.assert_nil(Servers.capture("alpha"))
		end)
	end)
end)

helpers.describe("Local server menu receipts and writes (2)", function()
	helpers.it("an address or a key without a model stays pending, per field, and outdates the verdicts", function()
		run(function(Servers, world)
			world.sweep(Servers, {})
			helpers.assert_eq(Servers.is_stale(), false)
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { base_url = "http://127.0.0.1:77/v1" }, yes),
				{ saved = false, pending = true })
			helpers.assert_eq(Servers.is_stale(), true)
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { token = "k" }, yes), { saved = false, pending = true })
			helpers.assert_eq(Servers.target("alpha"),
				{ id = "alpha", base_url = "http://127.0.0.1:77/v1", token = "k", port_source = "user" })
			helpers.assert_eq(Servers.apply(Servers.capture("beta"), { token = "b" }, yes).pending, true)
			helpers.assert_eq(Servers.target("beta"), { id = "beta", base_url = BETA, token = "b", port_source = "default" })
			helpers.assert_eq(#world.upserts, 0)
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { token = "" }, yes).pending, true)
			helpers.assert_eq(Servers.target("alpha").token, "", "a local server needs no key")
		end)
	end)

	helpers.it("an invalid pending field, a refused consent or a stale receipt writes nothing", function()
		run(function(Servers, world)
			local receipt = Servers.capture("alpha")
			for index, fields in ipairs({ { base_url = 5 }, { token = 5 }, { label = "x" }, { base_url = "ftp://x" }, { base_url = "" } }) do
				helpers.assert_nil(Servers.apply(receipt, fields, yes), "case " .. index)
			end
			for _, admit in ipairs({ function() return false end, function() error("gone") end, function() return 1 end, "yes" }) do
				helpers.assert_nil(Servers.apply(receipt, { token = "k" }, admit))
			end
			helpers.assert_nil(Servers.apply({}, { token = "k" }, yes))
			helpers.assert_eq(Servers.is_current(receipt), true, "no refusal changed the configuration")
			helpers.assert_eq(Servers.target("alpha").token, "")
			helpers.assert_eq(Servers.apply(receipt, { token = "k" }, yes).pending, true)
			helpers.assert_nil(Servers.apply(receipt, { token = "k2" }, yes), "the first write spent the receipt")
		end)
	end)

	helpers.it("a key a server requires cannot be emptied", function()
		run(function(Servers)
			helpers.assert_nil(Servers.apply(Servers.capture("alpha"), { token = "" }, yes))
			helpers.assert_eq(Servers.apply(Servers.capture("alpha"), { token = "k" }, yes).pending, true)
		end, { order = { "alpha" },
			servers = { alpha = { id = "alpha", label = "Alpha", base_url = ALPHA, auth = "required" } } })
	end)

	helpers.it("a model choice saves the pending address and key, then forgets them", function()
		run(function(Servers, world)
			world.upsert = function(_, _, _, admit)
				world.admitted = admit()
				return { id = "saved" }
			end
			Servers.apply(Servers.capture("alpha"), { base_url = "http://127.0.0.1:9001/v1", token = "k" }, yes)
			world.sweep(Servers, { ["9001"] = models("m1") })
			local receipt = Servers.capture("alpha")
			helpers.assert_nil(Servers.apply(receipt, { model = "other" }, yes), "a model the server does not list")
			helpers.assert_eq(#world.upserts, 0)
			local saved = Servers.apply(receipt, { model = "m1" }, yes)
			helpers.assert_eq(saved, { saved = true, entry = { id = "saved" } })
			local call = world.upserts[1]
			helpers.assert_eq(call[1], "alpha")
			helpers.assert_eq(call[2], { base_url = ALPHA, token = "k", model = "m1" })
			helpers.assert_true(call[3] == world.source)
			helpers.assert_eq(world.admitted, true)
			helpers.assert_eq(call[5], true, "a model choice selects its entry")
			helpers.assert_nil(call[6])
			helpers.assert_eq(Servers.target("alpha").token, "", "the pending key moved to the entry")
			helpers.assert_eq(Servers.is_current(receipt), false)
			helpers.assert_eq(Servers.is_stale(), true)
		end)
	end)
end)

helpers.describe("Local server menu receipts and writes (3)", function()
	helpers.it("an entry's own fields are saved over its stored ones without selecting it", function()
		run(function(Servers, world)
			world.entries = { entry({ token = "old", base_url = "http://10.0.0.2:7000/v1" }) }
			local receipt = Servers.capture("alpha")
			world.upsert = function() return nil end
			helpers.assert_nil(Servers.apply(receipt, { token = "new" }, yes))
			helpers.assert_eq(Servers.is_current(receipt), true, "a refused save spends nothing")
			world.upsert = nil
			helpers.assert_eq(Servers.apply(receipt, { token = "new" }, yes).saved, true)
			helpers.assert_eq(world.upserts[2][2], { base_url = "http://10.0.0.2:7000/v1", token = "new", model = "m" })
			helpers.assert_eq(Servers.is_current(receipt), false, "a save spends its receipt")
			helpers.assert_eq(world.upserts[2][5], false)
			helpers.assert_eq(world.upserts[2][6], "e1")
			Servers.apply(Servers.capture("alpha"), { base_url = "http://10.0.0.3:7000/v1" }, yes)
			helpers.assert_eq(world.upserts[3][2], { base_url = "http://10.0.0.3:7000/v1", token = "old", model = "m" })
		end)
	end)
end)
