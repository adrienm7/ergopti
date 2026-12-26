--- tests/unit/ai/engine/remote/late/test_remote_late_local_entries.lua

--- ==============================================================================
--- MODULE: Remote API Local Server Entries
--- DESCRIPTION:
--- Which entry, address and key each local server is reached with, and the
--- HTTP client the engine hands in for inference.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local lmstudio, compat = Fixture.lmstudio, Fixture.compat
local world_of = Fixture.configured

helpers.describe("local server entry", function()

	helpers.it("prefers the server's own entry, active first, over a generic one at its address", function()
		local at_default = compat({ base_url = "http://localhost:1234/v1" })
		local own, second = lmstudio(), lmstudio({ id = "l2" })
		local w = world_of(at_default, own, second)
		w.api.set_active_entry_id("g1")
		helpers.assert_eq(w.api.local_server_entry("lmstudio"), own, "an exact entry wins over the active generic one")
		w.api.set_active_entry_id("l2")
		helpers.assert_eq(w.api.local_server_entry("lmstudio"), second)
		w.api.set_active_entry_id("")
		helpers.assert_eq(w.api.local_server_entry("lmstudio"), own)
	end)

	helpers.it("falls back to a generic entry at the server's address, active first", function()
		local first = compat({ base_url = "http://localhost:1234/v1" })
		local second = compat({ id = "g2", base_url = "http://127.0.0.1:1234/v1" })
		local w = world_of(Fixture.entry(), first, second)
		helpers.assert_eq(w.api.local_server_entry("lmstudio"), first)
		w.api.set_active_entry_id("g2")
		helpers.assert_eq(w.api.local_server_entry("lmstudio"), second)
		helpers.assert_nil(w.api.local_server_entry("jan"))
	end)

	helpers.it("keeps an own entry stored without an address", function()
		local own = lmstudio()
		own.base_url = nil
		helpers.assert_eq(world_of(own).api.local_server_entry("lmstudio"), own)
	end)

	helpers.it("finds a configured view's entry by its id, only on loopback and with a known provider", function()
		local entry = compat()
		local w = world_of(compat({ id = "far", base_url = "https://far.test/v1" }), compat({ id = "lost", provider = "ghost" }), entry)
		helpers.assert_eq(w.api.local_server_entry("configured:g1"), entry)
		helpers.assert_nil(w.api.local_server_entry("configured:far"))
		helpers.assert_nil(w.api.local_server_entry("configured:lost"))
		helpers.assert_nil(w.api.local_server_entry("configured:none"))
		helpers.assert_nil(w.api.local_server_entry("openai"))
		helpers.assert_nil(w.api.local_server_entry(nil))
	end)

	helpers.it("tells a view from anything else", function()
		local w = world_of(compat())
		helpers.assert_eq(w.api.is_local_server_view("lmstudio"), true)
		helpers.assert_eq(w.api.is_local_server_view("configured:g1"), true)
		helpers.assert_eq(w.api.is_local_server_view("configured:none"), false)
		helpers.assert_eq(w.api.is_local_server_view("openai"), false)
		helpers.assert_eq(w.api.is_local_server_view(nil), false)
		-- An entry's own id is no view, whatever local_server_entry finds
		w.api.local_server_entry = function() return compat() end
		helpers.assert_eq(w.api.is_local_server_view("g1"), false)
	end)

	helpers.it("describes a catalogue server and a configured view", function()
		local w = world_of(compat())
		helpers.assert_eq(w.api.local_server_descriptor("lmstudio"), w.api.PROVIDERS.lmstudio)
		local view = w.api.local_server_descriptor("configured:g1")
		helpers.assert_eq(view.id, "configured:g1")
		helpers.assert_eq(view.entry_id, "g1")
		helpers.assert_eq(view.provider, "openai_compat")
		helpers.assert_eq(view.label, w.api.PROVIDERS.openai_compat.label)
		helpers.assert_eq(view.base_url, "http://127.0.0.1:5555/v1")
		helpers.assert_nil(view.token, "a public descriptor holds no key")
		helpers.assert_nil(w.api.local_server_descriptor("configured:none"))
	end)
end)

helpers.describe("local server entry (part 2)", function()

	helpers.it("normalizes a typed address with the rules of every base URL", function()
		local w = Fixture.new()
		helpers.assert_eq((w.api.normalize_base_url("http://127.0.0.1:9999/v1//")), "http://127.0.0.1:9999/v1")
		local base, reason = w.api.normalize_base_url("ftp://x.test")
		helpers.assert_nil(base)
		helpers.assert_eq(type(reason), "string")
	end)
end)

local function assert_target(w, id, base_url, token, source)
	local target = w.api.local_server_target(id)
	helpers.assert_eq(target.id, id)
	helpers.assert_eq(target.base_url, base_url)
	helpers.assert_eq(target.token, token)
	helpers.assert_eq(target.port_source, source)
	return target
end

helpers.describe("local server target", function()

	helpers.it("takes the entry's address and key before the typed ones", function()
		local w = world_of(lmstudio({ token = "own" }))
		w.servers.set_pending("lmstudio", { base_url = "http://127.0.0.1:7777/v1", token = "typed" })
		local target = assert_target(w, "lmstudio", "http://127.0.0.1:9999/v1", "own", "user")
		helpers.assert_eq(target.entry_id, "l1")
		helpers.assert_eq(target.provider, "lmstudio")
	end)

	helpers.it("takes the typed address when the entry has none, and the typed key without an entry", function()
		local w = world_of(lmstudio({ base_url = "" }))
		w.servers.set_pending("lmstudio", { base_url = "http://127.0.0.1:7777/v1", token = "typed" })
		assert_target(w, "lmstudio", "http://127.0.0.1:7777/v1", "", "user")
		w.api.set_entries({})
		local target = assert_target(w, "lmstudio", "http://127.0.0.1:7777/v1", "typed", "user")
		helpers.assert_nil(target.entry_id)
		helpers.assert_nil(target.provider)
	end)

	helpers.it("follows the scanned address of a running server, else the catalogue's", function()
		local w = world_of()
		assert_target(w, "lmstudio", "http://127.0.0.1:1234/v1", "", nil)
		w.servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:4242/v1", source = "cli", pids = { 1 } } })
		assert_target(w, "lmstudio", "http://127.0.0.1:4242/v1", "", "cli")
		w.servers.set_port_scans({ lmstudio = { running = false, base_url = "http://127.0.0.1:4242/v1", source = "config", pids = {} } })
		assert_target(w, "lmstudio", "http://127.0.0.1:1234/v1", "", "config")
	end)

	helpers.it("reads a configured view from its entry, and nothing for an unknown one", function()
		local w = world_of(compat({ token = "key" }))
		local target = assert_target(w, "configured:g1", "http://127.0.0.1:5555/v1", "key", "user")
		helpers.assert_eq(target.entry_id, "g1")
		helpers.assert_eq(target.provider, "openai_compat")
		helpers.assert_nil(w.api.local_server_target("configured:none"))
		helpers.assert_nil(w.api.local_server_target("openai"))
	end)
end)

helpers.describe("remote inference client port", function()

	helpers.it("sends and cancels through the client handed in", function()
		local w = Fixture.new()
		w.use(Fixture.entry())
		local posts, cancels = 0, 0
		w.api.set_inference_client({
			post = function() posts = posts + 1; return true end,
			cancel = function() cancels = cancels + 1; return true end,
		})
		w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, function() end)
		helpers.assert_eq(posts, 1)
		helpers.assert_eq(#w.sent, 0)
		helpers.assert_eq(w.api.cancel_streaming(), true)
		helpers.assert_eq(cancels, 1)
	end)

	helpers.it("refuses a client without the port's methods, and keeps the previous one", function()
		local w = Fixture.new()
		w.use(Fixture.entry())
		Fixture.assert_raises(function() w.api.set_inference_client({}) end, "HttpClient")
		w.api.request_raw(nil, "s", "f", "t", 0, 1, function() end, function() end)
		helpers.assert_eq(w.sent[1].client, "infer")
	end)
end)
