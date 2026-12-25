--- tests/unit/ai/engine/settings/entries/test_api_token_store_lookup_behaviour.lua

--- ==============================================================================
--- MODULE: API Token Store Lookup Behaviour
--- DESCRIPTION:
--- Reading and deleting keys: a silent failure is confirmed by a search that
--- tells a locked item from an absent one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.token_store_world")

--- A world answering each secret-tool verb with its own status, output and message.
local function answering(answers)
	local world = World.new_world()
	world.verbs = {}
	world.on_command = function(command)
		local verb = command:match("^<[^>]*> <(%a+)>")
		world.verbs[#world.verbs + 1] = verb
		local answer = assert(answers[verb], "unexpected verb " .. tostring(verb))
		world.status, world.output, world.stderr = answer[1], answer[2] or "", answer[3] or ""
	end
	return world
end

local LISTED = "[/org/freedesktop/secrets/collection/login/1]\nlabel = x\n"
local LOCKED = "the keyring is locked, or its unlock prompt was dismissed"

local function looked_up(answers)
	local world = answering(answers)
	local token, reason
	World.with_store(world, function(store)
		local tokens, reasons = store.lookup_many({ World.REFERENCE })
		token, reason = tokens[World.REFERENCE], reasons[World.REFERENCE]
	end)
	return token, reason, table.concat(world.verbs, " ")
end

helpers.describe("api_token_store: lookup and clear", function()
	helpers.it("returns the key byte for byte only when the tool succeeded with output", function()
		local token, reason, verbs = looked_up({ lookup = { "0", "csk-KEY\n" } })
		helpers.assert_eq(token, "csk-KEY\n")
		helpers.assert_eq(reason, nil)
		helpers.assert_eq(verbs, "lookup")
		token, reason = looked_up({ lookup = { "0", "" } })
		helpers.assert_eq(token, nil)
		helpers.assert_eq(reason, "exit status 0")
		token, reason = looked_up({ lookup = { "2", "partial" } })
		helpers.assert_eq(token, nil)
		helpers.assert_eq(reason, "exit status 2")
	end)

	helpers.it("confirms a silent failure with a search that tells locked from absent", function()
		local _, reason, verbs = looked_up({ lookup = { "1" }, search = { "0", "" } })
		helpers.assert_eq(reason, "absent")
		helpers.assert_eq(verbs, "lookup search")
		_, reason = looked_up({ lookup = { "1" }, search = { "0", LISTED } })
		helpers.assert_eq(reason, LOCKED)
		_, reason = looked_up({ lookup = { "1" }, search = { "0", "attributes\n" .. LISTED } })
		helpers.assert_eq(reason, LOCKED)
		_, reason = looked_up({ lookup = { "1" }, search = { "4", "", "bus down" } })
		helpers.assert_eq(reason, "bus down")
		_, reason, verbs = looked_up({ lookup = { "1", "", "no service" }, search = { "0", "" } })
		helpers.assert_eq(reason, "no service")
		helpers.assert_eq(verbs, "lookup")
	end)

	helpers.it("counts a clear as done only when the item is gone", function()
		local function cleared(answers)
			local world = answering(answers)
			local ok, reason
			World.with_store(world, function(store) ok, reason = store.clear(World.REFERENCE) end)
			return ok, reason, table.concat(world.verbs, " ")
		end
		local ok, reason, verbs = cleared({ clear = { "0" } })
		helpers.assert_eq(ok, true)
		helpers.assert_eq(reason, nil)
		helpers.assert_eq(verbs, "clear")
		ok, reason, verbs = cleared({ clear = { "1" }, search = { "0", "" } })
		helpers.assert_eq(ok, true)
		helpers.assert_eq(verbs, "clear search")
		ok, reason = cleared({ clear = { "1" }, search = { "0", LISTED } })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason, LOCKED .. "; the key stays in the secret service")
		ok, reason = cleared({ clear = { "1" }, search = { "5", "", "bus down" } })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason, "bus down")
		ok, reason, verbs = cleared({ clear = { "1", "", "denied" }, search = { "0", "" } })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason, "denied")
		helpers.assert_eq(verbs, "clear")
		ok, reason = cleared({ clear = { "2" }, search = { "0", "" } })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason, "exit status 2")
	end)

	helpers.it("refuses to clear something that is not a reference", function()
		local world = World.new_world()
		World.with_store(world, function(store)
			local ok, reason = store.clear("plain-key")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reason, "a secret-service reference is required")
			local async_ok, async_reason
			store.clear_async("plain-key", 10, function(done, text) async_ok, async_reason = done, text end)
			helpers.assert_eq(async_ok, false)
			helpers.assert_eq(async_reason, "a secret-service reference is required")
			helpers.assert_eq(#world.commands, 0)
		end)
	end)
end)

helpers.describe("api_token_store: lookup and clear (part 2)", function()
	helpers.it("asks nothing of the service for an empty list of references", function()
		local world = World.new_world()
		World.with_store(world, function(store)
			local tokens, reasons = store.lookup_many({})
			helpers.assert_eq(next(tokens), nil)
			helpers.assert_eq(next(reasons), nil)
			helpers.assert_eq(#world.has, 0)
			helpers.assert_eq(#world.commands, 0)
		end)
	end)

	helpers.it("keeps the keys read before a failure and gives only the others its reason", function()
		World.with_store(World.new_world(), function(store)
			store._set_backend_for_test({
				unavailable = function() return nil end,
				lookup = function(name)
					if name == "a#1" then return "key-a" end
					error("lookup boom")
				end,
			})
			local tokens, reasons = store.lookup_many({ "secret-service:a#1", "secret-service:b#1" })
			helpers.assert_eq(tokens["secret-service:a#1"], "key-a")
			helpers.assert_eq(reasons["secret-service:a#1"], nil)
			helpers.assert_eq(tokens["secret-service:b#1"], nil)
			helpers.assert_true(reasons["secret-service:b#1"]:find("lookup boom", 1, true) ~= nil)
		end)
	end)

	helpers.it("hands the keyboard to the desktop for the real tool only", function()
		local world = World.new_world()
		World.with_store(world, function(store)
			helpers.assert_eq(store.store("entry", "key"), World.REFERENCE)
			helpers.assert_eq(world.modal_runs, 1)
			helpers.assert_true(world.commands[1].command:find("</trusted/secret-tool>", 1, true) == 1)
			store._set_tool_for_test(World.TOOL_PATH)
			helpers.assert_eq(store.store("entry", "key"), World.REFERENCE)
			helpers.assert_eq(world.modal_runs, 1)
			store._set_tool_for_test(nil)
			store._set_backend_for_test({ unavailable = function() end, store = function() return true end })
			helpers.assert_eq(store.store("entry", "key"), World.REFERENCE)
			helpers.assert_eq(world.modal_runs, 1)
		end, true)
	end)
end)
