--- tests/unit/ai/ui/menu/settings/test_settings_manager_transaction_contract.lua

--- ==============================================================================
--- MODULE: LLM Setting Transaction Contract
--- DESCRIPTION:
--- Pins the admission rules, boundary order, compensation ledger and source
--- publication guard of the settings manager.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.support.ai.ui.settings_manager_harness")

local KEY, SETTER = "llm_max_words", "set_llm_max_words"

local function opts(value, extra)
	local o = { key = KEY, value = value, runtime_fn = SETTER, publish_setting = true }
	for k, v in pairs(extra or {}) do o[k] = v end
	return o
end

local function refused(env, options, message)
	helpers.assert_eq(env.manager.apply_setting_transaction(options), false)
	helpers.assert_eq(#env.events, 0, "nothing is reached")
	if message then helpers.assert_true(env.logged("error " .. message), message) end
end

helpers.describe("LLM setting admission", function()
	helpers.it("refuses malformed options with a diagnostic", function()
		H.run({}, function(env)
			local message = "LLM setting transaction refused invalid options."
			for _, bad in ipairs({
				"text", { value = 1, runtime_fn = SETTER }, { key = 4, value = 1, runtime_fn = SETTER },
				{ key = "", value = 1, runtime_fn = SETTER }, { key = KEY, value = 1 },
				{ key = KEY, value = 1, runtime_fn = 3 },
			}) do
				env.clear()
				refused(env, bad, message)
			end
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(nil), false)
			helpers.assert_true(env.logged("error " .. message))
			env.clear()
			refused(env, opts(1, { publication_guard = true }))
		end)
	end)

	helpers.it("admits a context length only inside the supported integer range", function()
		H.run({}, function(env)
			local message = "LLM context length refused outside the supported integer range."
			for _, bad in ipairs({ "1500", 4001, 100.5 }) do
				env.clear()
				refused(env, { key = "llm_context_length", value = bad, runtime_fn = "set_llm_context_length" }, message)
			end
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(
				{ key = "llm_context_length", value = 4000, runtime_fn = "set_llm_context_length" }), true)
			helpers.assert_eq(env.state.llm_context_length, 4000)
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(
				{ key = "llm_max_words", value = 100.5, runtime_fn = SETTER }), true,
				"the integer rule belongs to the context length only")
		end)
	end)

	helpers.it("refuses non-finite numbers", function()
		H.run({}, function(env)
			for _, bad in ipairs({ math.huge, -math.huge, 0 / 0 }) do
				env.clear()
				refused(env, opts(bad), "LLM setting 'llm_max_words' refused a non-finite numeric value.")
			end
		end)
	end)

	helpers.it("refuses without a state table", function()
		H.run({ deps = { state = false } }, function(env)
			refused(env, opts(3), "LLM setting 'llm_max_words' refused because state is unavailable.")
		end)
	end)

	helpers.it("refuses a missing runtime setter or getter", function()
		H.run({}, function(env)
			env.keymap[SETTER] = nil
			refused(env, opts(3),
				"LLM setting 'llm_max_words' refused because runtime setter 'set_llm_max_words' is unavailable.")
		end)
		H.run({}, function(env)
			env.keymap.get_llm_runtime_setting = nil
			refused(env, opts(3), "LLM setting 'llm_max_words' refused because its runtime getter is unavailable.")
		end)
		H.run({ deps = { keymap = false } }, function(env)
			refused(env, opts(3))
		end)
	end)
end)

helpers.describe("LLM setting admission, part 2", function()
	helpers.it("refuses an unreadable runtime value", function()
		local message = "LLM setting 'llm_max_words' refused because runtime state is unavailable."
		for _, answer in ipairs({
			function() return false, 1 end, function() return "yes", 1 end, function() error("gone") end,
		}) do
			H.run({}, function(env)
				env.behaviour.get_runtime = answer
				refused(env, opts(3), message)
				helpers.assert_eq(env.labels[1], "LLM setting runtime snapshot")
			end)
		end
	end)

	helpers.it("refuses an unreadable native setting only when it publishes one", function()
		H.run({}, function(env)
			env.behaviour.read = function() return false, "stale" end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(3)), false)
			helpers.assert_eq(table.concat(env.events, ","), "read:llm_max_words")
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(3, { publish_setting = false })), true)
			helpers.assert_eq(table.concat(env.events, ","), "set_llm_max_words,save,menu")
			helpers.assert_eq(env.native.llm_max_words, nil, "no native publication without publish_setting")
		end)
	end)
end)

helpers.describe("LLM setting commit", function()
	helpers.it("crosses every boundary in order and announces it", function()
		H.run({}, function(env)
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), true)
			helpers.assert_eq(table.concat(env.events, ","),
				"read:llm_max_words,set_llm_max_words,save,set:llm_max_words,menu")
			helpers.assert_eq(env.state.llm_max_words, 12)
			helpers.assert_eq(env.runtime.llm_max_words, 12)
			helpers.assert_eq(env.native.llm_max_words, 12)
			helpers.assert_eq(env.saves[1].llm_max_words, 12)
			helpers.assert_true(env.logged("info LLM setting 'llm_max_words' committed successfully."))
			helpers.assert_eq(table.concat(env.labels, ","), "LLM setting runtime snapshot,LLM setting runtime sync,"
				.. "LLM setting preference save,LLM setting menu refresh")
			helpers.assert_eq(env.manager.scope_idle(), true)
		end)
	end)

	helpers.it("detaches the published candidate from the caller's table", function()
		H.run({ state = { llm_nav_modifiers = { "alt" } } }, function(env)
			env.behaviour.set_llm_nav_modifiers = function(value) value[1] = "mutated-by-runtime" end
			env.behaviour.set = function(_, value) value[1] = "stored"; return true end
			local value = { "cmd" }
			helpers.assert_eq(env.manager.apply_setting_transaction(
				{ key = "llm_nav_modifiers", value = value, runtime_fn = "set_llm_nav_modifiers", publish_setting = true }), true)
			helpers.assert_eq(value[1], "cmd")
			helpers.assert_eq(env.state.llm_nav_modifiers[1], "cmd")
			value[1] = "later"
			helpers.assert_eq(env.state.llm_nav_modifiers[1], "cmd")
		end)
	end)

	helpers.it("deletes the native setting when the candidate is absent", function()
		H.run({}, function(env)
			env.native.llm_max_words = 9
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(nil)), true)
			helpers.assert_eq(env.native.llm_max_words, nil)
			helpers.assert_eq(table.concat(env.deleted, ","), "llm_max_words")
		end)
	end)

	helpers.it("needs an explicit true from persistence and from the native writers", function()
		for _, case in ipairs({
			{ "save", function() return nil end }, { "save", function() return "yes" end },
			{ "set", function() return nil end }, { "menu", function() return false end },
			{ "menu", function() error("boom") end }, { "save", function() error("boom") end },
		}) do
			H.run({}, function(env)
				env.behaviour[case[1]] = case[2]
				helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false, case[1])
				helpers.assert_eq(env.state.llm_max_words, 7)
			end)
		end
		H.run({}, function(env)
			env.behaviour.delete = function() return nil end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(nil)), false)
		end)
		H.run({}, function(env)
			env.behaviour.menu = function() return nil end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), true)
		end)
	end)

	helpers.it("diagnoses a missing persistence or menu owner", function()
		H.run({ deps = { save_prefs = false } }, function(env)
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_true(env.logged("error LLM setting preference save refused because save_prefs is unavailable."))
		end)
		H.run({ deps = { update_menu = false } }, function(env)
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_true(env.logged("error LLM setting menu refresh refused because update_menu is unavailable."))
		end)
	end)
end)

helpers.describe("LLM setting commit, part 2", function()
	helpers.it("answers snapshots of the runtime with its own revision", function()
		H.run({}, function(env)
			local first = env.manager.setting_snapshot(KEY)
			helpers.assert_eq(first.owner, env.manager)
			helpers.assert_eq(first.generation, 0)
			helpers.assert_eq(first.value, 7)
			env.manager.apply_setting_transaction(opts(12))
			helpers.assert_eq(env.manager.setting_snapshot(KEY).generation, 1)
			helpers.assert_eq(env.manager.setting_snapshot(KEY).value, 12)
			env.behaviour[SETTER] = function() return false end
			env.manager.apply_setting_transaction(opts(3))
			helpers.assert_eq(env.manager.setting_snapshot(KEY).generation, 2,
				"a refused attempt still invalidates earlier rows")
			for _, answer in ipairs({ function() return false end, function() error("gone") end }) do
				env.behaviour.get_runtime = answer
				helpers.assert_eq(env.manager.setting_snapshot(KEY), nil)
			end
			env.keymap.get_llm_runtime_setting = nil
			helpers.assert_eq(env.manager.setting_snapshot(KEY), nil)
			env.deps.keymap = nil
			helpers.assert_eq(env.manager.setting_snapshot(KEY), nil)
		end)
	end)
end)
