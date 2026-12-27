--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_engine_admission.lua

--- ==============================================================================
--- MODULE: Dynamic rules engine admission
--- DESCRIPTION:
--- Start, stop and live changes: a shown value is revoked before anything that
--- changes its meaning, and a failed or stopped generation leaves only inert
--- callbacks, its rules removed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_rules_world")

helpers.describe("rules engine start: what it requires", function()
	helpers.it("refuses a missing keymap or registry transaction", function()
		World.run(function(world, engine)
			helpers.assert_eq(engine.start(nil), false)
			helpers.assert_true(World.logged(world, "error", "Keymap module missing"))
			world.keymap.registry_transaction = nil
			helpers.assert_eq(engine.start(world.keymap), false)
			helpers.assert_true(World.logged(world, "error", "registry transaction missing"))
			helpers.assert_nil(world.interceptor)
		end)
	end)

	helpers.it("is idempotent for its keymap and refuses another", function()
		World.run(function(world, engine)
			World.start(world, engine)
			local interceptor = world.interceptor
			helpers.assert_eq(engine.start(world.keymap), true)
			helpers.assert_eq(world.interceptor, interceptor)
			helpers.assert_eq(#world.shared.get_rules(), 3)
			local other = { registry_transaction = function() end }
			helpers.assert_eq(engine.start(other), false)
			helpers.assert_true(World.logged(world, "error", "already owns a different keymap"))
		end)
	end)

	helpers.it("refuses a second start made while the first one runs", function()
		World.run(function(world, engine)
			local register = world.keymap.register_interceptor
			local nested
			world.keymap.register_interceptor = function(fn)
				nested = engine.start(world.keymap)
				register(fn)
			end
			helpers.assert_eq(engine.start(world.keymap), true)
			helpers.assert_eq(nested, false)
			helpers.assert_true(World.logged(world, "error", "another start is in progress"))
		end)
	end)

	helpers.it("installs the reporter and the post-load hook of its own group", function()
		World.run(function(world, engine)
			World.start(world, engine)
			helpers.assert_eq(World.calls(world, "set_post_load_hook")[1][1], "dynamichotstrings")
			helpers.assert_eq(World.calls(world, "registry_transaction")[1][1], "dynamic_rules_start")
			engine.add_rule("boom", "mine", function() error("resolver broke", 0) end)
			world.provider("boom")
			helpers.assert_eq(World.calls(world, "resolver_failure")[1][1], "boom")
		end)
	end)
end)

helpers.describe("rules engine start: a failed step", function()
	for _, case in ipairs({
		{ step = "interceptor registration", method = "register_interceptor" },
		{ step = "preview-provider registration", method = "register_preview_provider" },
		{ step = "keymap registry transaction", method = "register_lua_group" },
		{ step = "keymap registry transaction", method = "set_post_load_hook" },
	}) do
		helpers.it("rolls back on a refusal of " .. case.method, function()
			World.run(function(world, engine)
				local original = world.keymap[case.method]
				local published
				world.keymap[case.method] = function(...)
					original(...)
					published = { interceptor = world.interceptor, provider = world.provider }
					return false
				end
				helpers.assert_eq(engine.start(world.keymap), false)
				helpers.assert_true(World.logged(world, "error", "start rolled back after " .. case.step))
				helpers.assert_eq(#world.shared.get_rules(), 0)
				if published.interceptor then
					world.interceptor = published.interceptor
					helpers.assert_nil(World.press(world, "td"))
				end
				if published.provider then helpers.assert_nil(published.provider("td", true)) end
				world.keymap[case.method] = original
				helpers.assert_eq(engine.start(world.keymap), true)
			end)
		end)
	end

	helpers.it("rolls back when the transaction does not commit", function()
		World.run(function(world, engine)
			world.keymap.registry_transaction = function() return nil end
			helpers.assert_eq(engine.start(world.keymap), false)
			helpers.assert_true(World.logged(world, "error", "start step 'keymap registry transaction' failed"))
		end)
	end)

	helpers.it("keeps rules registered before a failed start", function()
		World.run(function(world, engine)
			engine.add_rule("own", "mine", function() return "kept" end)
			world.keymap.register_interceptor = function() return false end
			helpers.assert_eq(engine.start(world.keymap), false)
			local rules = world.shared.get_rules()
			helpers.assert_eq(#rules, 1)
			helpers.assert_eq(rules[1].suffix, "own")
			helpers.assert_eq(rules[1].section, "mine")
			helpers.assert_eq(rules[1].resolver(), "kept")
			helpers.assert_nil(rules[1].require_word_boundary)
		end)
	end)
end)

helpers.describe("rules engine start: an ownership change", function()
	helpers.it("rolls back when a stop crosses the registry transaction", function()
		World.run(function(world, engine)
			local hook = world.keymap.set_post_load_hook
			world.keymap.set_post_load_hook = function(...)
				hook(...)
				engine.stop()
			end
			helpers.assert_eq(engine.start(world.keymap), false)
			helpers.assert_true(World.logged(world, "error", "start rolled back after keymap registry transaction"))
		end)
	end)

	helpers.it("rolls back when the engine is stopped after publication", function()
		World.run(function(world, engine)
			world.keymap.registry_transaction = function(_, mutation)
				mutation()
				engine.stop()
				return true
			end
			helpers.assert_eq(engine.start(world.keymap), false)
			helpers.assert_true(World.logged(world, "error", "final ownership verification"))
		end)
	end)

	helpers.it("leaves a newer generation alone when a stale start fails", function()
		World.run(function(world, engine)
			local transaction = world.keymap.registry_transaction
			world.keymap.registry_transaction = function()
				engine.stop()
				world.keymap.registry_transaction = transaction
				assert(engine.start(world.keymap))
				return false
			end
			helpers.assert_eq(engine.start(world.keymap), false)
			helpers.assert_true(World.logged(world, "error", "Stale rules-engine start failed"))
			helpers.assert_eq(#world.shared.get_rules(), 3)
			helpers.assert_eq(World.press(world, "td"), "consume")
		end)
	end)
end)

helpers.describe("rules engine stop and live changes", function()
	helpers.it("stops: rules removed, callbacks and hook inert, restartable", function()
		World.run(function(world, engine)
			engine.inject_data({ phone_number = "71" }, World.MAGIC)
			World.start(world, engine)
			world.calls = {}
			helpers.assert_eq(engine.stop(), true)
			helpers.assert_eq(#World.calls(world, "invalidate_preview"), 1)
			helpers.assert_eq(#world.shared.get_rules(), 0)
			helpers.assert_nil(World.press(world, "td"))
			helpers.assert_nil(world.provider("td", true))
			helpers.assert_eq(world.post_load(), true)
			helpers.assert_eq(#World.calls(world, "add"), 0)
			helpers.assert_eq(engine.stop(), true)
		end)
	end)

	helpers.it("reports a stop whose shown row could not be revoked", function()
		World.run(function(world, engine)
			World.start(world, engine)
			world.revoke = false
			helpers.assert_eq(engine.stop(), false)
			helpers.assert_nil(World.press(world, "td"))
			helpers.assert_eq(#world.shared.get_rules(), 0)
		end)
	end)
end)

helpers.describe("rules engine: live changes", function()
	helpers.it("needs the revocation before adding a rule or changing the key", function()
		for _, case in ipairs({
			{ set = function(world) world.revoke = false end, expected = "could not revoke" },
			{ set = function(world) world.revoke = "yes" end, expected = "could not revoke" },
			{ set = function(world) world.keymap.invalidate_hotstring_preview = function() error("x") end end,
				expected = "could not revoke" },
			{ set = function(world) world.keymap.invalidate_hotstring_preview = nil end,
				expected = "keymap fence is unavailable" },
		}) do
			World.run(function(world, engine)
				World.start(world, engine)
				case.set(world)
				helpers.assert_eq(engine.add_rule("zz", "mine", function() return "v" end), false)
				helpers.assert_eq(#world.shared.get_rules(), 3)
				helpers.assert_eq(engine.set_trigger_char("!"), false)
				helpers.assert_eq(engine.inject_data({}, "!"), false)
				helpers.assert_true(World.logged(world, "error", case.expected))
				helpers.assert_eq(World.press(world, "td"), "consume")
			end)
		end
	end)

	helpers.it("does not start while the revocation is refused", function()
		World.run(function(world, engine)
			World.start(world, engine)
			engine.stop()
			world.keymap.register_interceptor = function() error("must not register") end
			helpers.assert_eq(engine.start(world.keymap), false)
		end)
	end)

	helpers.it("moves the magic key and refuses an unusable one", function()
		World.run(function(world, engine)
			World.start(world, engine)
			helpers.assert_eq(engine.set_trigger_char("!"), true)
			helpers.assert_eq(engine.set_trigger_char(""), false)
			helpers.assert_eq(engine.set_trigger_char(7), false)
			helpers.assert_true(World.logged(world, "warn", "invalid value ('7')"))
			helpers.assert_nil(World.press(world, "td"))
			helpers.assert_eq(World.press(world, "td", nil, "!"), "consume")
			engine.inject_data({}, "")
			helpers.assert_eq(World.press(world, "td", nil, "!"), "consume")
			engine.inject_data({}, 5)
			helpers.assert_eq(World.press(world, "td", nil, "!"), "consume")
			engine.inject_data({}, "?")
			helpers.assert_eq(World.press(world, "td", nil, "?"), "consume")
		end)
	end)

	helpers.it("adds a rule only when the shared engine accepts it", function()
		World.run(function(world, engine)
			helpers.assert_eq(engine.add_rule("zz", "mine", function() return "v" end), true)
			helpers.assert_eq(engine.add_rule("", "mine", function() return "v" end), false)
			helpers.assert_eq(#world.shared.get_rules(), 1)
		end)
	end)
end)

return true
