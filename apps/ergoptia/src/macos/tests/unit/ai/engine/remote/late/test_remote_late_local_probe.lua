--- tests/unit/ai/engine/remote/late/test_remote_late_local_probe.lua

--- ==============================================================================
--- MODULE: Remote API Local Server Probe
--- DESCRIPTION:
--- One probe asks one local server for its models. These tests pin which HTTP
--- owner sends it, how an unsettled predecessor is waited for, and what the
--- sweep receives when the server, the settings or the native client fail.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

local STORED = Fixture.KEYCHAIN_PREFIX .. "l1"

--- A backend with one configured LM Studio entry.
--- @return table world, table entry
local function world_of(fields)
	local entry = Fixture.lmstudio(fields)
	local w = Fixture.new()
	w.api.set_entries({ entry })
	return w, entry
end

--- Probes the LM Studio target once.
--- @return table outcome { settled, returned, ticket }
local function probe(w, target)
	local outcome = { ticket = { current = true } }
	outcome.ticket.is_current = function() return outcome.ticket.current end
	local settle
	outcome.settled, settle = Fixture.recorder()
	outcome.returned = w.api._probe_local_target(target or w.api.local_server_target("lmstudio"), settle, outcome.ticket)
	return outcome
end

--- Asserts that the probe settled once as a native refusal.
local function assert_native_failure(w, outcome)
	helpers.assert_eq(outcome.returned, true)
	helpers.assert_eq(#outcome.settled, 1)
	local result = outcome.settled[1][1]
	helpers.assert_eq(result.ok, false)
	helpers.assert_eq(result.status, 0)
	helpers.assert_eq(result.body, "")
	helpers.assert_eq(result.probe_error, true)
	w.assert_logged("error", "Local discovery native HTTP acquisition was refused for 'lmstudio'.")
end

--- Makes the probe client exist and leaves it for the test to alter.
local function prepared(fields)
	local w, entry = world_of(fields)
	probe(w)
	w.sent[1].answer(Fixture.models_answer("m"))
	w.logs = {}
	return w, w.clients.late8, entry
end

helpers.describe("local server probe: the request", function()

	helpers.it("asks the models list with a short deadline and no redirect, on one client per server", function()
		local w = world_of()
		local outcome = probe(w)
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].method, "get")
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:9999/v1/models")
		helpers.assert_nil(w.sent[1].headers.Authorization)
		helpers.assert_eq(w.clients.late8.options.timeout_ms, 1500)
		helpers.assert_eq(w.clients.late8.options.follow_redirects, false)
		helpers.assert_eq(#outcome.settled, 0)
		local answer = Fixture.models_answer("m")
		w.sent[1].answer(answer)
		helpers.assert_eq(#outcome.settled, 1)
		helpers.assert_eq(outcome.settled[1][1], answer)
		w.assert_logged("debug", "Local server 'lmstudio' probe answered HTTP 200.")
		probe(w)
		helpers.assert_eq(#w.created, 8, "the second probe reuses the server's client")
		helpers.assert_eq(w.clients.late8.cancels, 0, "a settled client is not cancelled")
	end)

	helpers.it("hands over an answer delivered during the dispatch", function()
		local w, client = prepared()
		client.reply = Fixture.models_answer("m")
		local outcome = probe(w)
		helpers.assert_eq(#outcome.settled, 1)
		helpers.assert_eq(outcome.settled[1][1], client.reply)
		client.accept = false
		assert_native_failure(w, probe(w))
	end)

	helpers.it("refuses an invalid address without a request", function()
		local w = world_of({ base_url = "ftp://x.test" })
		local outcome = probe(w)
		helpers.assert_eq(outcome.returned, false)
		helpers.assert_eq(#outcome.settled, 0)
		helpers.assert_eq(#w.created, 7)
		helpers.assert_eq(w.logged("warn", "Local server 'lmstudio' has an invalid address: "), 1)
	end)

	helpers.it("settles as a native refusal when no client can be built", function()
		for _, broken in ipairs({ { refuse_clients = "no socket" }, { broken_client = false }, { broken_client = "client" } }) do
			local w = world_of()
			w.refuse_clients, w.broken_client = broken.refuse_clients, broken.broken_client
			local outcome = probe(w)
			helpers.assert_eq(outcome.returned, true)
			helpers.assert_eq(#outcome.settled, 1)
			helpers.assert_eq(outcome.settled[1][1].probe_error, true)
			helpers.assert_eq(outcome.settled[1][1].ok, false)
			helpers.assert_eq(outcome.settled[1][1].status, 0)
			helpers.assert_eq(outcome.settled[1][1].body, "")
			w.assert_logged("error", "Local discovery native HTTP owner construction was refused.")
			w.refuse_clients, w.broken_client = nil, nil
			helpers.assert_eq(probe(w).returned, true)
			helpers.assert_eq(#w.sent, 1, "the next probe builds its client")
		end
	end)

	helpers.it("settles as a native refusal when the client lacks a method or raises", function()
		for _, method in ipairs({ "get", "cancel", "isSettled", "onSettled" }) do
			local w, client = prepared()
			client[method] = nil
			assert_native_failure(w, probe(w))
			helpers.assert_eq(#w.sent, 1)
		end
		local w, client = prepared()
		client.raise = "socket gone"
		assert_native_failure(w, probe(w))
	end)
end)

helpers.describe("local server probe: the request (part 2)", function()

	helpers.it("names a silent server, and separates a dispatch the native client refused", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 0, error = "timed out" }, line = "probe answered nothing (timed out)." },
			{ response = { ok = false, status = 401 }, line = "probe answered HTTP 401." },
			{ response = "none", line = "probe answered nothing (no response)." },
			{ response = { ok = false, status = 0, error_kind = "native_dispatch" }, native = true, line = "probe answered nothing (no response)." },
			{ response = { ok = false, status = 5, error_kind = "native_dispatch" }, line = "HTTP 5." },
			{ response = { status = 0, error_kind = "native_dispatch" }, line = "probe answered nothing (no response)." },
		}) do
			local w = world_of()
			local outcome = probe(w)
			w.sent[1].answer(case.response)
			helpers.assert_eq(#outcome.settled, 1)
			local result = outcome.settled[1][1]
			if case.native then
				helpers.assert_eq(result.ok, false)
				helpers.assert_eq(result.status, 0)
				helpers.assert_eq(result.body, "")
				helpers.assert_eq(result.probe_error, true)
			else
				helpers.assert_eq(result, case.response)
			end
			w.assert_logged("debug", case.line)
		end
	end)
end)

local CHANGES = {
	function(_, _, outcome) outcome.ticket.current = false end,
	function(_, _, outcome) outcome.ticket.current = "maybe" end,
	function(_, entry) entry.base_url = "http://127.0.0.1:1111/v1" end,
	function(_, entry) entry.token = "typed" end,
	function(_, entry) entry.id = "l2" end,
	function(w) w.api.is_local_server_view = function() return false end end,
	function(w) w.api.local_server_target = function() return nil end end,
	function(w)
		local target_of = w.api.local_server_target
		w.api.local_server_target = function(id) local target = target_of(id); target.provider = "other"; return target end
	end,
	function(w)
		local target_of = w.api.local_server_target
		w.api.local_server_target = function(id) local target = target_of(id); target.id = "other"; return target end
	end,
}

helpers.describe("local server probe: superseded settings", function()

	helpers.it("drops the answer", function()
		for index, change in ipairs(CHANGES) do
			local w, entry = world_of()
			local outcome = probe(w)
			change(w, entry, outcome)
			w.sent[1].answer(Fixture.models_answer("m"))
			helpers.assert_eq(#outcome.settled, 1, "change " .. index)
			helpers.assert_eq(outcome.settled[1].n, 1)
			helpers.assert_nil(outcome.settled[1][1])
			w.assert_logged("debug", "Local server 'lmstudio' probe answer dropped: its settings changed meanwhile.")
		end
	end)

	helpers.it("sends nothing for a target that is no longer the server's", function()
		local w, entry = world_of()
		local target = w.api.local_server_target("lmstudio")
		entry.base_url = "http://127.0.0.1:1111/v1"
		local outcome = probe(w, target)
		helpers.assert_eq(outcome.returned, false, "the sweep settles a target that was not dispatched")
		helpers.assert_eq(#outcome.settled, 0)
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("settles a target whose key arrived after the change", function()
		local w, entry = world_of({ token = STORED })
		local outcome = probe(w)
		helpers.assert_eq(outcome.returned, true)
		entry.base_url = "http://127.0.0.1:1111/v1"
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(#outcome.settled, 1)
		helpers.assert_nil(outcome.settled[1][1])
		helpers.assert_eq(#w.sent, 0)

		local lost, changed = world_of({ token = STORED })
		probe(lost)
		changed.base_url = "http://127.0.0.1:1111/v1"
		lost.reads[1].finish(false, nil, "locked")
		helpers.assert_eq(lost.logged("warn", "key is unreadable"), 0, "the key of an older target is nobody's concern")
	end)
end)

helpers.describe("local server probe: the key", function()

	helpers.it("borrows the one of the server's own settings", function()
		local w = world_of({ base_url = "" })
		w.servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:4242/v1", api_key = "file-key",
			pids = { 1 }, source = "config" } })
		probe(w)
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:4242/v1/models")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer file-key")
	end)

	helpers.it("sends the stored one", function()
		local w = world_of({ token = STORED })
		probe(w)
		helpers.assert_eq(#w.sent, 0)
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-stored")
		helpers.assert_eq(w.logged("warn", "key is unreadable"), 0)
	end)

	helpers.it("probes without one it cannot read, so the server says whether it wants one", function()
		for _, case in ipairs({ { false, "sk" }, { true, "" }, { true, nil } }) do
			local w = world_of({ token = STORED })
			local outcome = probe(w)
			w.reads[1].finish(case[1], case[2], "locked")
			helpers.assert_eq(#w.sent, 1)
			helpers.assert_nil(w.sent[1].headers.Authorization)
			helpers.assert_eq(#outcome.settled, 0)
			w.assert_logged("warn", "Local server 'lmstudio' key is unreadable: locked.")
		end
	end)
end)

helpers.describe("local server probe: an unsettled client", function()

	helpers.it("is cancelled, then used once the cancellation settled it", function()
		local w, client = prepared()
		client.settled = false
		client.on_cancel = function() client.settled = true end
		client.onSettled = function() return false end
		local outcome = probe(w)
		helpers.assert_eq(client.cancels, 1)
		helpers.assert_eq(#w.sent, 2)
		helpers.assert_eq(#outcome.settled, 0)
	end)

	helpers.it("is waited for, never replaced", function()
		local w, client = prepared()
		client.settled = false
		local outcome = probe(w)
		helpers.assert_eq(outcome.returned, true)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(#client.observers, 1)
		client.settled = true
		client.observers[1]()
		helpers.assert_eq(#w.sent, 2)
		w.sent[2].answer(Fixture.models_answer("m"))
		helpers.assert_eq(#outcome.settled, 1)
		helpers.assert_eq(outcome.settled[1][1].status, 200)
	end)

	helpers.it("fails the probe when its settlement was false or could not be observed", function()
		local w, client = prepared()
		client.settled = false
		local outcome = probe(w)
		client.observers[1]()
		assert_native_failure(w, outcome)
		helpers.assert_eq(#w.sent, 1)

		for _, on_settled in ipairs({ function() return false end, function() error("no observer") end }) do
			local refused, owner = prepared()
			owner.settled = false
			owner.onSettled = on_settled
			assert_native_failure(refused, probe(refused))
			helpers.assert_eq(#refused.sent, 1)
		end
	end)

	helpers.it("sends the request once when the observer runs while it is registered", function()
		for _, case in ipairs({ { registered = true, sent = 2 }, { registered = false, sent = 1 } }) do
			local w, client = prepared()
			client.settled = false
			client.onSettled = function(observer)
				client.settled = true
				observer()
				helpers.assert_eq(#w.sent, 1, "no request goes out before the registration is known")
				return case.registered
			end
			local outcome = probe(w)
			helpers.assert_eq(#w.sent, case.sent)
			if not case.registered then assert_native_failure(w, outcome) end
		end
	end)
end)

helpers.describe("local server probe: an unsettled client (part 2)", function()

	helpers.it("settles without a request when the settings changed during the wait", function()
		local w, client, entry = prepared()
		client.settled = false
		local outcome = probe(w)
		entry.base_url = "http://127.0.0.1:1111/v1"
		client.settled = true
		client.observers[1]()
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(#outcome.settled, 1)
		helpers.assert_nil(outcome.settled[1][1])
	end)

	helpers.it("fails the probe when the settled client can no longer tell its state", function()
		local w, client = prepared()
		client.settled = false
		local outcome = probe(w)
		client.isSettled = function() error("native gone") end
		client.observers[1]()
		assert_native_failure(w, outcome)
	end)
end)
