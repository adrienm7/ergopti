--- tests/unit/ai/engine/settings/entries/test_api_token_store_default_keyring.lua

--- ==============================================================================
--- MODULE: Token Store, Whether A Default Keyring Exists
--- DESCRIPTION:
--- When the lock of the default collection cannot be read, the store asks the
--- secret service which collection is the default. Without one it says so, so
--- that no key is stored behind a "new keyring" window. Either question can be
--- canceled: its child is stopped and the caller is told nothing more.
--- ==============================================================================

local helpers = require("tests.helpers")
local Errors = require("diagnostics._generated.adapter_errors")
local World = require("tests.support.ai.token_store_world")

local TIMEOUT_MS = 1500
local REFUSED = { exit_code = 1, stderr = "No such object\n", error = Errors.PROCESS_EXITED_UNSUCCESSFULLY }

--- What gdbus prints for a default alias.
--- @param text string
--- @return table result
local function printed(text) return { exit_code = 0, stdout = text } end

--- Starts one probe whose children answer when the test says so.
--- @param options table { start? } Another process starter.
--- @param body function Receives { calls, answers, operation }; calls[n].finish(result)
---   ends the n-th child, calls[n].cancels counts its cancellations.
local function probe(options, body)
	World.with_store(World.new_world(), function(store)
		local seen = { calls = {}, answers = {} }
		store._set_async_start_for_test(options.start or function(program, args, given, done)
			local call = { program = program, args = args, timeout_ms = given.timeout_ms, finish = done, cancels = 0 }
			seen.calls[#seen.calls + 1] = call
			call.operation = { cancel = function(self)
				assert(self == call.operation, "cancel() is a method of its own child")
				call.cancels = call.cancels + 1
				return "stopped child " .. call.position
			end }
			call.position = #seen.calls
			return call.operation
		end)
		seen.operation = store.probe_lock_async(TIMEOUT_MS, function(...) seen.answers[#seen.answers + 1] = { ... } end)
		body(seen)
	end)
end

helpers.describe("token store: the question about the default keyring", function()
	helpers.it("asks the secret service for its default alias once the lock is unreadable", function()
		probe({}, function(seen)
			helpers.assert_eq(#seen.calls, 1)
			seen.calls[1].finish(REFUSED)
			helpers.assert_eq(#seen.calls, 2)
			helpers.assert_eq(seen.answers, {}, "nothing is told before the second answer")
			helpers.assert_eq(seen.calls[2].program, "/trusted/gdbus")
			helpers.assert_eq(seen.calls[2].args, { "call", "--session", "--dest", "org.freedesktop.secrets",
				"--object-path", "/org/freedesktop/secrets",
				"--method", "org.freedesktop.Secret.Service.ReadAlias", "default" })
			helpers.assert_eq(seen.calls[2].timeout_ms, TIMEOUT_MS)
		end)
	end)

	helpers.it("tells the caller when the session has no default keyring", function()
		for _, text in ipairs({ "(objectpath '/',)\n", "'/'\n" }) do
			probe({}, function(seen)
				seen.calls[1].finish(REFUSED)
				seen.calls[2].finish(printed(text))
				helpers.assert_eq(seen.answers, { { "none", "this session has no default keyring yet" } }, text)
			end)
		end
	end)

	helpers.it("gives the first refusal when the default keyring exists or cannot be asked", function()
		for _, result in ipairs({ printed("(objectpath '/org/freedesktop/secrets/collection/login',)\n"),
			{ exit_code = 1, stdout = "(objectpath '/',)\n", error = Errors.PROCESS_EXITED_UNSUCCESSFULLY } }) do
			probe({}, function(seen)
				seen.calls[1].finish(REFUSED)
				seen.calls[2].finish(result)
				helpers.assert_eq(seen.answers, { { "unknown", "No such object" } })
			end)
		end
	end)
end)

helpers.describe("token store: canceling the keyring probe", function()
	helpers.it("stops the first question and never asks the second", function()
		probe({}, function(seen)
			helpers.assert_eq(seen.operation:cancel(), "stopped child 1")
			helpers.assert_eq(seen.calls[1].cancels, 1)
			-- The child's own end can still arrive after it was told to stop.
			seen.calls[1].finish({ error = "cancelled" })
			helpers.assert_eq({ #seen.calls, seen.answers }, { 1, {} })
		end)
	end)

	helpers.it("stops the second question once it is the one running", function()
		probe({}, function(seen)
			seen.calls[1].finish(REFUSED)
			helpers.assert_eq(seen.operation:cancel(), "stopped child 2")
			helpers.assert_eq({ seen.calls[1].cancels, seen.calls[2].cancels }, { 0, 1 })
			helpers.assert_eq(seen.answers, {})
		end)
	end)

	-- ROOT CAUSE ENCODED: a start refused at once answers before it returns, so the
	-- second child was already running when the first one's handle was recorded over it.
	helpers.it("stops the second question when the first could not even start", function()
		local started, stopped = 0, {}
		probe({ start = function(_, _, _, done)
			started = started + 1
			local position = started
			if position == 1 then done({ error = "refused at once" }) end
			return { cancel = function() stopped[#stopped + 1] = position; return true end }
		end }, function(seen)
			helpers.assert_eq({ started, seen.answers }, { 2, {} })
			helpers.assert_eq(seen.operation:cancel(), true)
			helpers.assert_eq(stopped, { 2 }, "the child still running is the one stopped")
		end)
	end)

	helpers.it("has nothing to stop when no child could be started", function()
		probe({ start = function() error("no process") end }, function(seen)
			helpers.assert_eq(#seen.answers, 1)
			helpers.assert_eq(seen.answers[1][1], "unknown")
			helpers.assert_contains(seen.answers[1][2], "the process could not start")
			helpers.assert_nil(seen.operation:cancel())
		end)
	end)
end)
