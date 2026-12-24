--- tests/unit/ai/engine/remote/late/test_remote_late_warmup.lua

--- ==============================================================================
--- MODULE: Remote API Warmup Ownership
--- DESCRIPTION:
--- The warmup ping decides whether predictions start. These tests pin what it
--- sends, when it reports its acquisition, which answers make the backend
--- ready, and how a superseded or refused warmup leaves no work to resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")
local world_of = Fixture.active

--- Asserts that a refused warmup reported once, sent nothing and left nothing
--- for a pause to retain: a pause then a resume sends no ping.
local function assert_refused(w, acquired, returned, sent)
	helpers.assert_eq(returned, false, "a refused warmup answers false")
	helpers.assert_eq(#acquired, 1, "the refusal is reported exactly once")
	helpers.assert_eq(acquired[1][1], false)
	helpers.assert_eq(w.api.is_ready(), false)
	helpers.assert_eq(#w.sent, sent or 0)
	Fixture.assert_nothing_to_resume(w)
end

--- Replaces the token resolver by one whose callbacks the test calls.
--- @return table asked Array of { callback, lease } per resolution.
local function hold_resolver(w)
	local asked = {}
	w.api.resolve_active_entry = function(callback)
		local lease = { cancels = 0 }
		lease.cancel = function() lease.cancels = lease.cancels + 1; return true end
		asked[#asked + 1] = { callback = callback, lease = lease }
		return lease
	end
	return asked
end

helpers.describe("remote warmup: a sent ping", function()

	helpers.it("pings the models list with the key and becomes ready on its answer", function()
		local w = world_of()
		local acquired, on_acquired = Fixture.recorder()
		helpers.assert_eq(w.api.warmup("m", nil, on_acquired), true)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].client, "warmup")
		helpers.assert_eq(w.sent[1].method, "get")
		helpers.assert_eq(w.sent[1].url, "https://api.openai.com/v1/models")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-one")
		helpers.assert_eq(#acquired, 1, "the acquisition is reported once, before the answer")
		helpers.assert_eq(acquired[1][1], true)
		helpers.assert_eq(w.api.is_ready(), false, "a sent ping proves nothing yet")
		w.sent[1].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), true)
		helpers.assert_eq(#acquired, 1)
		w.assert_logged("info", "Remote API ready (provider=openai, model=plain-model).")
		helpers.assert_eq(w.logged("error", ""), 0)
		-- An answered warmup is over: a pause has nothing to bring back
		w.api.pause_warmup()
		w.api.resume_warmup()
		w.fire_timers()
		helpers.assert_eq(#w.sent, 1)
	end)

	helpers.it("needs no acquisition callback, and contains one that raises", function()
		local w = world_of()
		helpers.assert_eq(w.api.warmup("m"), true)
		helpers.assert_eq(w.logged("error", ""), 0)
		helpers.assert_eq(w.api.warmup("m", nil, function() error("observer broke") end), true)
		w.assert_logged("error", "Remote warmup acquisition callback raised")
		helpers.assert_eq(w.logged("error", "observer broke"), 1)
	end)

	helpers.it("applies an answer that came during the dispatch only once it was accepted", function()
		local w = world_of()
		w.clients.warmup.reply = Fixture.models_answer("a")
		local ready_at_report
		w.api.warmup("m", nil, function() ready_at_report = w.api.is_ready() end)
		helpers.assert_eq(ready_at_report, true, "the answer is applied before the acquisition is reported")

		local refused = world_of()
		refused.clients.warmup.reply = Fixture.models_answer("a")
		refused.clients.warmup.accept = false
		local acquired, on_acquired = Fixture.recorder()
		local returned = refused.api.warmup("m", nil, on_acquired)
		refused.assert_logged("error", "Remote warmup GET acquisition failed: false.")
		refused.clients.warmup.reply = nil
		assert_refused(refused, acquired, returned, 1)
	end)

	helpers.it("keeps the state of a refused dispatch to itself", function()
		local w = world_of()
		w.clients.warmup.reply = Fixture.models_answer("a")
		w.clients.warmup.accept = false
		w.clients.warmup.on_send = function(request) request.answer({ ok = false, status = 500 }) end
		Fixture.assert_no_new_global(function() w.api.warmup("m") end)
	end)

	helpers.it("refuses when the HTTP client raises", function()
		local w = world_of()
		w.clients.warmup.raise = "socket gone"
		local acquired, on_acquired = Fixture.recorder()
		local returned = w.api.warmup("m", nil, on_acquired)
		helpers.assert_eq(w.logged("error", "Remote warmup GET acquisition failed: socket gone"), 1)
		assert_refused(w, acquired, returned)
	end)
end)

helpers.describe("remote warmup: the answer's verdict", function()

	helpers.it("stays not ready on an HTTP refusal, and names its status", function()
		local w = world_of()
		w.api.warmup("m")
		w.sent[1].answer({ ok = false, status = 503, body = "" })
		helpers.assert_eq(w.api.is_ready(), false)
		w.assert_logged("warn", "Remote API ping failed (status=503) for provider=openai.")
		helpers.assert_eq(w.logged("info", "Remote API ready"), 0)
		helpers.assert_eq(w.logged("warn", "invalid models response"), 0)
	end)

	helpers.it("stays not ready on a missing answer", function()
		local w = world_of()
		w.api.warmup("m")
		w.sent[1].answer(nil)
		helpers.assert_eq(w.api.is_ready(), false)
		w.assert_logged("warn", "Remote API ping failed (status=nil) for provider=openai.")
	end)

	helpers.it("stays not ready on a 200 that is no models list, and says so", function()
		local w = world_of()
		w.api.warmup("m")
		w.sent[1].answer({ ok = true, status = 200, body = "<html>sign in</html>" })
		helpers.assert_eq(w.api.is_ready(), false)
		w.assert_logged("warn", "Remote warmup received an invalid models response (provider=openai, status=200")
		helpers.assert_eq(w.logged("warn", "ping failed"), 0)
		helpers.assert_eq(w.logged("info", "Remote API ready"), 0)
	end)

	helpers.it("ignores the answer of a superseded warmup", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.warmup("m")
		helpers.assert_eq(#w.sent, 2)
		w.sent[1].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), false, "the first ping no longer owns the verdict")
		w.sent[2].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), true)
	end)

	helpers.it("a new warmup withdraws the readiness until its own answer", function()
		local w = world_of()
		w.api.warmup("m")
		w.sent[1].answer(Fixture.models_answer("a"))
		w.api.warmup("m")
		helpers.assert_eq(w.api.is_ready(), false)
	end)

	helpers.it("ignores an answer once the active entry was swapped in place", function()
		local w = world_of()
		w.api.warmup("m")
		w.api.get_entries()[1] = Fixture.entry({ token = "sk-other" })
		w.sent[1].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), false, "the answer proves the key of an entry that is gone")
	end)
end)

helpers.describe("remote warmup: refusals before any ping", function()

	helpers.it("refuses without an active entry", function()
		local w = Fixture.new()
		local acquired, on_acquired = Fixture.recorder()
		local returned = w.api.warmup("m", nil, on_acquired)
		w.assert_logged("debug", "warmup: active API token unavailable (no_active_entry).")
		assert_refused(w, acquired, returned)
	end)

	helpers.it("refuses an entry whose provider this build does not have", function()
		local w = world_of(Fixture.entry({ provider = "ghost" }))
		local acquired, on_acquired = Fixture.recorder()
		local returned = w.api.warmup("m", nil, on_acquired)
		w.assert_logged("warn", "names provider 'ghost'")
		helpers.assert_eq(w.logged("error", ""), 0, "nothing follows the refusal")
		assert_refused(w, acquired, returned)
	end)

	helpers.it("refuses an invalid endpoint", function()
		local w = world_of(Fixture.entry({ base_url = "ftp://api.openai.com" }))
		local acquired, on_acquired = Fixture.recorder()
		local returned = w.api.warmup("m", nil, on_acquired)
		w.assert_logged("error", "Remote warmup refused invalid endpoint configuration for provider 'openai' (entry 'e1')")
		helpers.assert_eq(w.logged("error", ""), 1, "nothing follows the refusal")
		assert_refused(w, acquired, returned)
	end)

	helpers.it("refuses a provider that serves no prediction", function()
		local w = world_of(Fixture.entry({ provider = "typesafe" }))
		local acquired, on_acquired = Fixture.recorder()
		local returned = w.api.warmup("m", nil, on_acquired)
		w.assert_logged("warn", "warmup: provider 'typesafe' serves the agent's System 1 only")
		assert_refused(w, acquired, returned)
	end)

	helpers.it("refuses when the token resolver raises or returns no lease", function()
		for _, case in ipairs({
			{ resolver = function() error("resolver broke") end, line = "Remote warmup dispatch raised" },
			{ resolver = function() return nil end, line = "returned no exact waiter lease" },
			{ resolver = function() return {} end, line = "returned no exact waiter lease" },
			{ resolver = function() return "lease" end, line = "returned no exact waiter lease" },
		}) do
			local w = world_of()
			local resolve = w.api.resolve_active_entry
			w.api.resolve_active_entry = case.resolver
			local acquired, on_acquired = Fixture.recorder()
			local returned = w.api.warmup("m", nil, on_acquired)
			helpers.assert_eq(w.logged("error", case.line), 1, case.line)
			helpers.assert_eq(w.logged("error", ""), 1, "one refusal, one line")
			w.api.resolve_active_entry = resolve
			assert_refused(w, acquired, returned)
		end
	end)
end)

local STORED = Fixture.KEYCHAIN_PREFIX .. "e1"

helpers.describe("remote warmup: a stored key", function()

	helpers.it("pings only once the Keychain answered", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		local acquired, on_acquired = Fixture.recorder()
		helpers.assert_eq(w.api.warmup("m", nil, on_acquired), true)
		helpers.assert_eq(#w.sent, 0)
		helpers.assert_eq(#acquired, 0, "nothing is acquired while the key is read")
		w.reads[1].finish(true, "sk-stored")
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer sk-stored")
		helpers.assert_eq(acquired[1][1], true)
		-- The settled read holds no lease: a second warmup is not refused by it
		w.reads[1].cancel_result = false
		helpers.assert_eq(w.api.warmup("m"), true)
	end)

	helpers.it("holds no lease once its key was read and its ping answered", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		w.api.warmup("m")
		w.reads[1].finish(true, "sk-stored")
		w.sent[1].answer(Fixture.models_answer("a"))
		Fixture.assert_nothing_to_resume(w)
	end)

	helpers.it("a late resolution neither pings nor takes the newer warmup's lease", function()
		local w = world_of()
		local asked = hold_resolver(w)
		w.api.warmup("m")
		w.api.warmup("m")
		asked[1].callback(true, Fixture.entry(), nil)
		helpers.assert_eq(#w.sent, 0)
		w.api.stop_warmup()
		helpers.assert_eq(asked[2].lease.cancels, 1, "the newer lease is still the warmup's to cancel")
		asked[2].callback(true, Fixture.entry(), nil)
		helpers.assert_eq(#w.sent, 0)
	end)

	helpers.it("refuses a resolution that failed, lost its entry or gave no key", function()
		for _, case in ipairs({
			{ resolved = false, entry = Fixture.entry(), line = "warmup: active API token unavailable (why)." },
			{ resolved = true, entry = nil, line = "warmup: active API token unavailable (why)." },
			{ resolved = true, entry = Fixture.entry({ token = "" }), line = "warmup: no token configured for entry 'e1'." },
		}) do
			local w = world_of()
			w.api.resolve_active_entry = function(callback)
				callback(case.resolved, case.entry, "why")
				return { cancel = function() return true end }
			end
			local acquired, on_acquired = Fixture.recorder()
			local returned = w.api.warmup("m", nil, on_acquired)
			w.assert_logged("debug", case.line)
			assert_refused(w, acquired, returned)
		end
	end)

	helpers.it("drops the late key of a superseded warmup", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		w.api.warmup("m")
		local late = w.reads[1].finish
		w.api.stop_warmup()
		late(true, "sk-stored")
		helpers.assert_eq(#w.sent, 0)
	end)
end)

helpers.describe("remote warmup: a stored key (part 2)", function()

	helpers.it("refuses while the previous read cannot be cancelled", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		w.api.warmup("m")
		w.reads[1].cancel_result = false
		local acquired, on_acquired = Fixture.recorder()
		helpers.assert_eq(w.api.warmup("m", nil, on_acquired), false)
		helpers.assert_eq(#acquired, 1)
		helpers.assert_eq(acquired[1][1], false)
		w.assert_logged("error", "Remote warmup refused over unsettled token-resolution ownership.")
		helpers.assert_eq(#w.reads, 1, "no second read may overlap the first")
	end)

	helpers.it("refuses over the cleanup debt of an older identity, then recovers", function()
		local w = world_of(Fixture.entry({ token = STORED }))
		w.api.warmup("m")
		w.reads[1].cancel_result = false
		w.use(Fixture.entry({ id = "e2" }))
		local acquired, on_acquired = Fixture.recorder()
		helpers.assert_eq(w.api.warmup("m", nil, on_acquired), false)
		helpers.assert_eq(#acquired, 1)
		helpers.assert_eq(acquired[1][1], false)
		w.assert_logged("error", "Remote warmup refused over shared Keychain cleanup debt.")
		helpers.assert_eq(w.logged("debug", "active API token unavailable"), 0, "no key is asked over a debt")
		helpers.assert_eq(#w.sent, 0)
		w.reads[1].cancel_result = true
		Fixture.assert_nothing_to_resume(w)
		helpers.assert_eq(w.api.warmup("m"), true)
		helpers.assert_eq(#w.sent, 1)
	end)
end)

--- @param fields table|nil
--- @return table world, table scans Callbacks of the detections asked.
local function local_world(fields, answer)
	local entry = Fixture.entry({ provider = "lmstudio", token = "" })
	for key, value in pairs(fields or {}) do entry[key] = value end
	local w = world_of(entry)
	local scans = {}
	w.api.detect_local_servers = function(on_done)
		scans[#scans + 1] = on_done
		return answer ~= false
	end
	return w, scans, entry
end

helpers.describe("remote warmup: a local server's address", function()

	helpers.it("reports the acquisition when the scan starts, and borrows the server's key", function()
		local w, scans, entry = local_world()
		local acquired, on_acquired = Fixture.recorder()
		helpers.assert_eq(w.api.warmup("m", nil, on_acquired), true)
		helpers.assert_eq(#scans, 1)
		helpers.assert_eq(acquired[1][1], true, "a resumed warmup must not wait for the scan")
		w.assert_logged("debug", "warmup: locating local server 'lmstudio' before its ping.")
		helpers.assert_eq(#w.sent, 0)
		w.servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:4242/v1",
			api_key = "file-key", pids = { 1 }, source = "config" } })
		scans[1](true)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:4242/v1/models")
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer file-key")
		helpers.assert_eq(entry.token, "", "the stored entry never holds the borrowed key")
		helpers.assert_eq(#acquired, 1)
	end)

	helpers.it("keeps the user's own key after the scan", function()
		local w, scans = local_world({ token = "typed-key" })
		w.api.warmup("m")
		w.servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:4242/v1",
			api_key = "file-key", pids = { 1 }, source = "config" } })
		scans[1](true)
		helpers.assert_eq(w.sent[1].headers.Authorization, "Bearer typed-key")
	end)

	helpers.it("pings the default address when no scan can start", function()
		local w, scans = local_world(nil, false)
		local acquired, on_acquired = Fixture.recorder()
		helpers.assert_eq(w.api.warmup("m", nil, on_acquired), true)
		helpers.assert_eq(#scans, 1)
		helpers.assert_eq(#w.sent, 1)
		helpers.assert_eq(w.sent[1].url, "http://127.0.0.1:1234/v1/models")
		helpers.assert_eq(#acquired, 1)
	end)

	helpers.it("drops the deferred ping of a stopped warmup", function()
		local w, scans = local_world()
		w.api.warmup("m")
		w.api.stop_warmup()
		scans[1](true)
		helpers.assert_eq(#w.sent, 0)
	end)
end)

helpers.describe("remote warmup: a local server's address (part 2)", function()

	helpers.it("reports an absent server and a wanted key once, never a wrong address", function()
		for _, case in ipairs({
			{ response = { ok = false, status = 0 }, kind = "not_running", status = 0 },
			{ response = { ok = false, status = 401 }, kind = "needs_key", status = 401 },
			{ response = { ok = false, status = 403 }, kind = "needs_key", status = 403 },
			{ response = { ok = false, status = 404 } },
			{ response = { ok = false, status = 500 } },
			{ response = "no table", kind = "not_running", status = 0 },
		}) do
			local w = local_world({ base_url = "http://127.0.0.1:9999/v1" })
			local reports, on_report = Fixture.recorder()
			w.servers.set_failure_handler(on_report)
			w.api.warmup("m")
			w.sent[1].answer(case.response)
			if case.kind then
				helpers.assert_eq(#reports, 1, case.kind)
				helpers.assert_eq(reports[1][1], "lmstudio")
				helpers.assert_eq(reports[1][2], case.kind)
				helpers.assert_eq(reports[1][3].status, case.status)
				helpers.assert_eq(reports[1][3].model, "plain-model")
			else
				helpers.assert_eq(#reports, 0, "only an absent server or a wanted key is reported")
			end
		end
	end)

	helpers.it("an answering server clears its reported failure", function()
		local w = local_world({ base_url = "http://127.0.0.1:9999/v1" })
		local reports, on_report = Fixture.recorder()
		w.servers.set_failure_handler(on_report)
		w.api.warmup("m")
		w.sent[1].answer({ ok = false, status = 0 })
		w.api.warmup("m")
		w.sent[2].answer(Fixture.models_answer("a"))
		helpers.assert_eq(w.api.is_ready(), true)
		w.api.warmup("m")
		w.sent[3].answer({ ok = false, status = 0 })
		helpers.assert_eq(#reports, 2, "a failure after an answer is a new failure")
	end)
end)
