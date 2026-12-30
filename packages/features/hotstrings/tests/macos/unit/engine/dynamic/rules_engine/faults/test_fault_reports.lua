--- tests/unit/hotstrings/engine/dynamic/rules_engine/faults/test_fault_reports.lua

--- ==============================================================================
--- MODULE: Dynamic rules fault reports and degraded installs
--- DESCRIPTION:
--- What the log names when something is refused, and that typing still works
--- when an optional collaborator cannot be loaded.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_rules_world")

local ABSENT = { "hotstrings.engine.expander.utils", "metrics.engine", "core.i18n.engine.locale" }

--- Gives the keymap a transaction API in place of its one-call replacement.
local function transaction_only(world)
	world.keymap.inject_dynamic = nil
	for _, name in ipairs({ "arm_synthetic", "finish_synthetic", "cancel_synthetic" }) do
		world.keymap[name] = function() return "tx" end
	end
	world.keymap.with_synthetic_transaction = function(_, fn) fn() end
end

helpers.describe("dynamic rules: a collaborator that cannot be loaded", function()
	helpers.it("still types the value through key strokes", function()
		World.run(function(world, engine)
			World.start(world, engine)
			engine.add_rule("z", "mine", function() return "v" end)
			helpers.assert_eq(World.press(world, "z"), "consume")
			helpers.assert_eq(World.calls(world, "key_strokes")[1][1], "v")
			helpers.assert_eq(#World.calls(world, "log_private"), 0)
			transaction_only(world)
			helpers.assert_eq(World.press(world, "z"), "consume")
		end, ABSENT)
	end)

	helpers.it("describes the date rows without a translator", function()
		World.run(function(world, engine)
			World.start(world, engine)
			local call = World.calls(world, "register_lua_group")[1]
			local long = world.shared.today_date_strings(function() return os.date("*t") end).long_fr
			helpers.assert_eq(call[2], "")
			helpers.assert_eq(call[3][1].description,
				"date" .. World.MAGIC .. " inserts long date (" .. long .. ")")
		end, ABSENT)
	end)
end)

helpers.describe("dynamic rules: what the log traces", function()
	helpers.it("traces the start, a key change and a deferred registration", function()
		World.run(function(world, engine)
			engine.inject_data({}, World.MAGIC)
			helpers.assert_true(World.logged(world, "debug", "deferred to M.start()"))
			World.start(world, engine)
			helpers.assert_true(world.modules["dynamic_hotstrings.rules"])
			helpers.assert_true(World.logged(world, "debug", "Starting dynamic rules engine"))
			helpers.assert_true(World.logged(world, "debug", "Registering prefix-based"))
			helpers.assert_true(World.logged(world, "info", "Prefix-based dynamic hotstrings registered"))
			helpers.assert_true(World.logged(world, "info", "Dynamic rules engine started successfully"))
			engine.set_trigger_char("!")
			helpers.assert_true(World.logged(world, "debug", "Trigger char: '!'"))
		end)
	end)

	helpers.it("names the operation whose shown row could not be revoked", function()
		for label, operation in pairs({
			["Rule registration"] = function(engine) engine.add_rule("z", "s", function() end) end,
			["Personal-data update"] = function(engine) engine.inject_data({}, "!") end,
			["Trigger-key update"] = function(engine) engine.set_trigger_char("!") end,
			["Rules-engine stop"] = function(engine) engine.stop() end,
		}) do
			World.run(function(world, engine)
				World.start(world, engine)
				world.revoke = false
				operation(engine)
				helpers.assert_true(World.logged(world, "error", label .. " could not revoke"))
			end)
		end
	end)

	helpers.it("names the failed start step", function()
		for label, sabotage in pairs({
			["preview-provider registration"] = function(world)
				world.keymap.register_preview_provider = function() return false end
			end,
			["shared date-rule registration"] = function(world)
				world.shared.register_date_rules = function() error("x") end
			end,
			["section metadata preparation"] = function(world)
				world.shared.today_date_strings = function() error("x") end
			end,
		}) do
			World.run(function(world, engine)
				sabotage(world)
				helpers.assert_eq(engine.start(world.keymap), false)
				helpers.assert_true(World.logged(world, "error", "start step '" .. label .. "' failed"))
				helpers.assert_true(World.logged(world, "error", "start rolled back after " .. label))
			end)
		end
	end)
end)

helpers.describe("dynamic rules: what a refusal says", function()
	helpers.it("names a suffix that is no longer readable text", function()
		World.run(function(world, engine)
			World.start(world, engine)
			engine.add_rule("z", "mine", function() return "v" end)
			local rules = world.shared.get_rules()
			rules[#rules].suffix = "\255"
			helpers.assert_nil(World.press(world, "\255"))
			helpers.assert_true(World.logged(world, "error", "not valid UTF-8; output refused"))
			helpers.assert_eq(#World.calls(world, "inject"), 0)
		end)
	end)

	helpers.it("reports an output failure by its own message", function()
		World.run(function(world, engine)
			World.start(world, engine)
			world.keymap.inject_dynamic = nil
			helpers.assert_nil(World.press(world, "td"))
			helpers.assert_true(World.logged(world, "error", "injection failed: dynamic fallback requires"))
			transaction_only(world)
			world.emit_error = "emitter broke"
			helpers.assert_nil(World.press(world, "td"))
			helpers.assert_true(World.logged(world, "error", "injection failed: emitter broke."))
			world.keymap.cancel_synthetic = function() error("seal broke", 0) end
			helpers.assert_nil(World.press(world, "td"))
			helpers.assert_true(World.logged(world, "error",
				"injection failed: dynamic fallback transaction close failed"))
		end)
	end)

	helpers.it("tells the keymap which step of a reload was refused", function()
		for _, case in ipairs({
			{ method = "set_group_context", value = function(group) return group == nil end,
				expected = "group-context registration explicitly refused" },
			{ method = "set_group_context", value = function(group) return group ~= nil end,
				expected = "group-context reset explicitly refused" },
			{ method = "sort_mappings", expected = "prefix mapping sort capability is unavailable" },
		}) do
			World.run(function(world, engine)
				engine.inject_data({ phone_number = "71" }, World.MAGIC)
				World.start(world, engine)
				helpers.assert_eq(world.post_load(), true)
				world.keymap[case.method] = case.value
				local ok, err = pcall(world.post_load)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err:find(case.expected, 1, true), 1)
			end)
		end
	end)

	helpers.it("lets the reload hook succeed before any personal data", function()
		World.run(function(world, engine)
			World.start(world, engine)
			helpers.assert_eq(world.post_load(), true)
		end)
	end)
end)

return true
