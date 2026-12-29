--- tests/unit/metrics/engine/privacy/vault/test_overlapping_provisions.lua

--- ==============================================================================
--- MODULE: Two Requests For One Device Key (Linux)
--- DESCRIPTION:
--- An import confirmed while the vault is being created asks for the device key a
--- second time before the Secret Service answered the first. A second key would
--- replace the one that wrapped the vault, which the next start could then open
--- only with the recovery code. A late answer must not cause it either.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.vault_world")

--- Runs a case over a Secret Service that answers only when told to.
--- @param body function fn(vault, world, service, log_lines); service = { pending, stores, answer(index), drain() }
local function with_service(body)
	World.with(nil, function(Vault, world, lines)
		local service = { pending = {}, stores = 0 }
		local function later(answer) service.pending[#service.pending + 1] = answer end
		function service.answer(index) table.remove(service.pending, index)() end
		function service.drain() while #service.pending > 0 do service.answer(1) end end
		Vault._set_store_for_test({
			probe_lock_async = function(_, on_answer) later(function() on_answer(world.lock, world.detail) end) end,
			store_async = function(_, token, _, on_answer)
				service.stores = service.stores + 1
				later(function()
					if world.store_refusal then return on_answer(nil, world.store_refusal) end
					world.items["ref-1"] = token
					on_answer("ref-1")
				end)
			end,
			lookup_many = function(references)
				local held = world.items[references[1]]
				return { [references[1]] = held }, { [references[1]] = not held and "absent" or nil }
			end,
		}, world.folder .. "/state")
		World.open(Vault, world)
		body(Vault, world, service, lines)
	end)
end

--- Asks for the device key and keeps every answer.
local function ask(Vault, answers, asked)
	Vault.provision(function(ok, reason) answers[#answers + 1] = { ok, reason } end, asked)
end

helpers.describe("two overlapping requests for the device key", function()
	helpers.it("store one key and both get it", function()
		with_service(function(Vault, _, service)
			local answers = {}
			ask(Vault, answers)
			ask(Vault, answers, true)
			service.drain()
			helpers.assert_eq(answers, { { true }, { true } })
			helpers.assert_eq(service.stores, 1)
		end)
	end)

	helpers.it("share a refusal, after which the next request asks again", function()
		with_service(function(Vault, world, service)
			local answers = {}
			world.store_refusal = "denied"
			ask(Vault, answers, true)
			ask(Vault, answers, true)
			service.drain()
			helpers.assert_eq(answers, { { false, "denied" }, { false, "denied" } })
			helpers.assert_eq(service.stores, 1)
			world.store_refusal = nil
			ask(Vault, answers, true)
			service.drain()
			helpers.assert_eq(answers[3], { true })
		end)
	end)

	helpers.it("give a person the prompt that nobody else may open", function()
		with_service(function(Vault, world, service)
			local automatic, person = {}, {}
			world.lock, world.detail = "none", "no keyring yet"
			ask(Vault, automatic)
			ask(Vault, person, true)
			service.drain()
			helpers.assert_eq(automatic, { { false, "no keyring yet" } })
			helpers.assert_eq(person, { { true } })
			helpers.assert_eq(service.stores, 1)
		end)
	end)

	helpers.it("are both answered when the first one's follow-up raises", function()
		with_service(function(Vault, _, service)
			local answers = {}
			Vault.provision(function() error("follow-up broke") end)
			ask(Vault, answers)
			service.drain()
			helpers.assert_eq(answers, { { true } })
		end)
	end)

	helpers.it("leave in the log the one follow-up that raised, and nothing of the other", function()
		with_service(function(Vault, _, service, lines)
			ask(Vault, {})
			service.drain()
			helpers.assert_eq(Isolated.count(lines, "error"), 0)
			Vault._reset_for_test()
			Vault.provision(function() error("follow-up broke", 0) end)
			ask(Vault, {})
			service.drain()
			helpers.assert_eq(Isolated.count(lines, "error"), 1)
			helpers.assert_eq(Isolated.count(lines, "error",
				"What follows the device key failed: follow-up broke. [metrics.engine.privacy.vault]"), 1)
		end)
	end)
end)

helpers.describe("a device key the Secret Service has stored", function()
	helpers.it("is kept, and never stored again, when an older question is answered late", function()
		for name, spoil in pairs({
			absent = function(world) world.items = {} end,
			locked = function(world) world.lock = "locked" end,
		}) do
			with_service(function(Vault, world, service)
				world.write("state/" .. require("metrics.engine.privacy.vault_data").device.reference_file, "ref-1\n")
				local answers = {}
				Vault.reload(function() end)
				ask(Vault, answers)
				-- The older question stays first in the queue, unanswered
				while #service.pending > 1 do service.answer(2) end
				helpers.assert_eq(answers, { { true } }, name)
				spoil(world)
				service.answer(1)
				helpers.assert_eq(#world.ports.store_get(), 32, name)
				ask(Vault, answers)
				service.drain()
				helpers.assert_eq(answers[2], { true }, name)
				helpers.assert_eq(service.stores, 1, name)
			end)
		end
	end)
end)
