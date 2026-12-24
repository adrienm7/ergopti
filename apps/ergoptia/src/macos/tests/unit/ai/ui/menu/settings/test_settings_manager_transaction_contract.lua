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

helpers.describe("LLM setting compensation", function()
	helpers.it("restores only the runtime when the runtime sync refuses", function()
		H.run({}, function(env)
			local calls = 0
			env.behaviour[SETTER] = function(value)
				calls = calls + 1
				env.runtime.llm_max_words = value
				if calls == 1 then return false end
			end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_eq(table.concat(env.events, ","), "read:llm_max_words,set_llm_max_words,set_llm_max_words")
			helpers.assert_eq(env.runtime.llm_max_words, 7)
			helpers.assert_true(env.logged("error LLM setting 'llm_max_words' failed at 'runtime sync'; restoring the previous value."))
			helpers.assert_eq(env.labels[#env.labels], "LLM setting runtime rollback")
			helpers.assert_eq(env.manager.scope_idle(), true)
		end)
	end)

	helpers.it("rewrites preferences after a refused save without touching the native setting", function()
		H.run({}, function(env)
			env.native.llm_max_words = 5
			local n = 0
			env.behaviour.save = function() n = n + 1; return n > 1 end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_eq(table.concat(env.events, ","),
				"read:llm_max_words,set_llm_max_words,save,save,set_llm_max_words")
			helpers.assert_eq(env.saves[2].llm_max_words, 7, "the old value is persisted again")
			helpers.assert_eq(env.native.llm_max_words, 5)
			helpers.assert_true(env.logged("error LLM setting 'llm_max_words' failed at 'preference save'; restoring the previous value."))
		end)
	end)

	helpers.it("restores the native setting after its refused publication", function()
		H.run({}, function(env)
			env.native.llm_max_words = 5
			local n = 0
			env.behaviour.set = function(key, value)
				n = n + 1
				env.native[key] = value
				return n > 1
			end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_eq(env.native.llm_max_words, 5)
			helpers.assert_eq(env.state.llm_max_words, 7)
			helpers.assert_true(env.logged("error LLM setting 'llm_max_words' failed at 'native-setting publication'; restoring the previous value."))
		end)
	end)

	helpers.it("redraws the menu again after a refused refresh", function()
		H.run({}, function(env)
			local n = 0
			env.behaviour.menu = function() n = n + 1; return n > 1 end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_eq(n, 2)
			helpers.assert_eq(table.concat(env.events, ","),
				"read:llm_max_words,set_llm_max_words,save,set:llm_max_words,menu,menu,save,delete:llm_max_words,set_llm_max_words")
			helpers.assert_true(env.logged("error LLM setting 'llm_max_words' failed at 'menu refresh'; restoring the previous value."))
			helpers.assert_eq(table.concat(env.labels, ","), "LLM setting runtime snapshot,LLM setting runtime sync,"
				.. "LLM setting preference save,LLM setting menu refresh,LLM setting menu rollback,"
				.. "LLM setting preference rollback,LLM setting runtime rollback")
			helpers.assert_eq(env.manager.scope_idle(), true)
		end)
	end)

	helpers.it("retains every unsettled boundary, names it and retries only those first", function()
		H.run({}, function(env)
			env.native.llm_max_words = 5
			local broken = true
			env.behaviour.menu = function() return not broken end
			local saves = 0
			env.behaviour.save = function() saves = saves + 1; return saves == 1 or not broken end
			env.behaviour.set = function(key, value)
				env.native[key] = value
				return not broken or value == 12
			end
			env.behaviour[SETTER] = function(value)
				env.runtime.llm_max_words = value
				return not broken or value == 12
			end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_true(env.logged("error LLM setting 'llm_max_words' rollback remains unsettled at: "
				.. "menu rollback, preference rollback, native-setting rollback, runtime rollback."))
			helpers.assert_eq(env.manager.scope_idle(), false)
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(3)), false, "debt blocks the next action")
			helpers.assert_true(env.logged("warn Retrying retained LLM setting rollback before a new action."))
			helpers.assert_eq(env.runtime.llm_max_words, 7)
			broken = false
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(3)), true)
			helpers.assert_eq(table.concat(env.events, ","),
				"menu,save,set:llm_max_words,set_llm_max_words,read:llm_max_words,set_llm_max_words,save,set:llm_max_words,menu")
			helpers.assert_eq(env.manager.scope_idle(), true)
		end)
	end)

	helpers.it("reasserts the native value until the preference rollback settles", function()
		H.run({}, function(env)
			env.native.llm_max_words = 5
			local n = 0
			env.behaviour.menu = function() n = n + 1; return n > 1 end
			local saves = 0
			env.behaviour.save = function() saves = saves + 1; return saves ~= 2 end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_true(env.logged("error LLM setting 'llm_max_words' rollback remains unsettled at: preference rollback."))
			env.native.llm_max_words = 12 -- the preference owner republished its candidate
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(nil, { publish_setting = false })), true)
			helpers.assert_eq(env.events[1], "save")
			helpers.assert_eq(env.events[2], "set:llm_max_words")
			helpers.assert_eq(env.native.llm_max_words, 5)
		end)
	end)

	helpers.it("reclaims the old value when the outer owner republishes during the rollback save", function()
		H.run({}, function(env)
			env.behaviour.save = function() env.state.llm_max_words = 12; return false end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			helpers.assert_eq(env.state.llm_max_words, 7)
		end)
	end)

	helpers.it("names a single refused runtime compensation", function()
		H.run({}, function(env)
			env.behaviour[SETTER] = function() return false end
			env.manager.apply_setting_transaction(opts(12))
			helpers.assert_true(env.logged("error LLM setting 'llm_max_words' rollback remains unsettled at: runtime rollback."))
		end)
	end)
end)

helpers.describe("LLM context length session preference", function()
	local function context(value)
		return { key = "llm_context_length", value = value, runtime_fn = "set_llm_context_length" }
	end

	local function owner(env_ref)
		local calls = {}
		return calls, {
			release_feature = function(feature, keys)
				calls[#calls + 1] = { "release", feature, keys }
				return { token = 1 }
			end,
			readopt = function(released)
				calls[#calls + 1] = { "readopt", released }
				env_ref.readopts = (env_ref.readopts or 0) + 1
				return env_ref.readopt_result == nil or env_ref.readopt_result
			end,
		}
	end

	helpers.it("releases only the context demotion, and only for that key", function()
		local shared = {}
		local calls, demotions = owner(shared)
		H.run({ deps = { demotions = demotions } }, function(env)
			helpers.assert_eq(env.manager.apply_setting_transaction(context(900)), true)
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(calls[1][2], "ai")
			helpers.assert_eq(calls[1][3].llm_context_length, true)
			local n = 0
			for _ in pairs(calls[1][3]) do n = n + 1 end
			helpers.assert_eq(n, 1)
			env.manager.apply_setting_transaction(opts(3))
			helpers.assert_eq(#calls, 1)
		end)
	end)

	helpers.it("readopts before persisting the old value, and keeps the debt while that fails", function()
		local shared = { readopt_result = false }
		local calls, demotions = owner(shared)
		H.run({ deps = { demotions = demotions } }, function(env)
			env.behaviour.save = function() return false end
			helpers.assert_eq(env.manager.apply_setting_transaction(context(900)), false)
			helpers.assert_eq(#env.saves, 1, "no compensating save while the demotion is not reclaimed")
			helpers.assert_true(env.logged("error LLM setting 'llm_context_length' rollback remains unsettled at: session preference restoration."))
			shared.readopt_result = nil
			env.behaviour.save = nil
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(context(1000)), true)
			helpers.assert_eq(env.saves[1].llm_context_length, 300)
			helpers.assert_eq(shared.readopts, 2)
			helpers.assert_eq(calls[2][2].token, 1)
		end)
	end)

	helpers.it("counts only a literal true readoption, and an exception as a failure", function()
		for _, answer in ipairs({ function() return "yes" end, function() error("x") end }) do
			local demotions = { release_feature = function() return {} end, readopt = answer }
			H.run({ deps = { demotions = demotions } }, function(env)
				env.behaviour.save = function() return false end
				env.manager.apply_setting_transaction(context(900))
				helpers.assert_eq(env.manager.scope_idle(), false)
			end)
		end
	end)

	helpers.it("rejects a malformed or refusing demotion owner", function()
		local function ok() return {} end
		for _, case in ipairs({
			{ demotions = "no", at = "session preference ownership" },
			{ demotions = { readopt = ok }, at = "session preference ownership" },
			{ demotions = { release_feature = ok }, at = "session preference ownership" },
			{ demotions = { release_feature = function() return nil end, readopt = ok }, at = "session preference release" },
			{ demotions = { release_feature = function() error("x") end, readopt = ok }, at = "session preference release" },
		}) do
			H.run({ deps = { demotions = case.demotions } }, function(env)
				helpers.assert_eq(env.manager.apply_setting_transaction(context(900)), false)
				helpers.assert_true(env.logged("error LLM setting 'llm_context_length' failed at '" .. case.at
					.. "'; restoring the previous value."))
				helpers.assert_eq(env.state.llm_context_length, 300)
				helpers.assert_eq(#env.saves, 0)
			end)
		end
	end)
end)

helpers.describe("LLM setting source publication guard", function()
	local function preferences(source)
		local p = { source = source, receipt = { id = 0, source = source }, views = {} }
		p.current_view = function(path, raw)
			p.views[#p.views + 1] = { path, raw }
			return {}, p.source
		end
		p.source_matches = function(a, b)
			return type(a) == "table" and type(b) == "table" and a.content == b.content
		end
		p.publication_receipt = function(path)
			p.receipt_path = path
			return p.receipt
		end
		return p
	end

	local function guarded(body)
		H.run({}, function(env)
			local expected = { content = "v1" }
			local p = preferences({ content = "v1" })
			body(env.module.publication_guard(p, "cfg", expected), p, expected, env)
		end)
	end

	helpers.it("admits the captured source then only the next receipt", function()
		guarded(function(guard, p, expected)
			expected.content = "changed by the caller"
			helpers.assert_eq(guard("before"), true)
			helpers.assert_eq(p.views[1][1], "cfg")
			helpers.assert_eq(p.views[1][2], true)
			helpers.assert_eq(p.receipt_path, "cfg")
			p.source = { content = "v2" }
			p.receipt = { id = 1, source = p.source }
			helpers.assert_eq(guard("acknowledged"), true)
			helpers.assert_eq(guard("acknowledged"), false, "one receipt acknowledges once")
			helpers.assert_eq(guard("before"), true, "the checkpoint moved to the published source")
		end)
	end)

	helpers.it("refuses a drifted source, unknown phases and early acknowledgements", function()
		guarded(function(guard, p)
			helpers.assert_eq(guard("acknowledged"), false)
			p.source = { content = "foreign" }
			helpers.assert_eq(guard("before"), false)
			p.source = { content = "v1" }
			helpers.assert_eq(guard("before"), true)
			p.receipt = { id = 1, source = p.source }
			helpers.assert_eq(guard("other"), false)
		end)
	end)

	helpers.it("refuses a malformed receipt identity", function()
		for _, receipt in ipairs({ false, { id = "0" }, { id = -1 }, { id = 0.5 }, {} }) do
			guarded(function(guard, p)
				p.receipt = receipt or nil
				helpers.assert_eq(guard("before"), false)
			end)
		end
		guarded(function(guard, p)
			p.receipt = "text"
			helpers.assert_eq(guard("before"), false)
		end)
	end)

	helpers.it("refuses a skipped, missing or unreadable acknowledgement", function()
		for _, receipt in ipairs({ { id = 2, source = { content = "v2" } }, { id = 0, source = { content = "v2" } },
			{ id = 1 }, false }) do
			guarded(function(guard, p)
				helpers.assert_eq(guard("before"), true)
				p.receipt = receipt or nil
				helpers.assert_eq(guard("acknowledged"), false)
			end)
		end
	end)

	helpers.it("surrounds each persistence with the guard and refuses on either side", function()
		for _, case in ipairs({ { phase = "before", saves = 0 }, { phase = "acknowledged", saves = 2 } }) do
			for _, answer in ipairs({ function() return false end, function() return "yes" end, function() error("x") end }) do
				H.run({}, function(env)
					local phases = {}
					local guard = function(phase)
						phases[#phases + 1] = phase
						if phase == case.phase then return answer() end
						return true
					end
					helpers.assert_eq(env.manager.apply_setting_transaction(opts(12, { publication_guard = guard })), false)
					helpers.assert_eq(#env.saves, case.saves, case.phase)
					helpers.assert_eq(phases[1], "before")
				end)
			end
		end
		H.run({}, function(env)
			local phases = {}
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12, {
				publication_guard = function(phase) phases[#phases + 1] = phase; return true end })), true)
			helpers.assert_eq(table.concat(phases, ","), "before,acknowledged")
			helpers.assert_eq(table.concat(env.labels, ","), "LLM setting runtime snapshot,LLM setting runtime sync,"
				.. "LLM setting preference save source admission,LLM setting preference save,"
				.. "LLM setting preference save source receipt,LLM setting menu refresh")
		end)
	end)
end)

helpers.describe("LLM setting pause reads", function()
	helpers.it("fails closed on a throwing pause reader and open without one", function()
		for _, case in ipairs({
			{ control = false, disabled = false },
			{ control = {}, disabled = false },
			{ control = { is_paused = function() return false end }, disabled = false },
			{ control = { is_paused = function() return "yes" end }, disabled = false },
			{ control = { is_paused = function() return true end }, disabled = true },
			{ control = { is_paused = function() error("x") end }, disabled = true },
		}) do
			H.run({ deps = { script_control = case.control } }, function(env)
				local rows = env.manager.build_nav_modifier_menu()
				helpers.assert_eq(rows[1].disabled == true, case.disabled)
			end)
		end
	end)
end)

helpers.describe("LLM setting diagnostics ownership", function()
	helpers.it("logs every line under the settings module", function()
		H.run({}, function(env)
			env.manager.apply_setting_transaction(opts(12))
			env.manager.apply_setting_transaction(nil)
			local names = {}
			for name in pairs(env.modules) do names[#names + 1] = name end
			helpers.assert_eq(table.concat(names, ","), "menu_llm.settings")
		end)
	end)

	helpers.it("stops at the first refusal without reaching for the missing owner", function()
		H.run({}, function(env)
			env.keymap.get_llm_runtime_setting = nil
			env.manager.apply_setting_transaction(opts(3))
			helpers.assert_eq(#env.logs, 1)
			helpers.assert_eq(#env.labels, 0)
			helpers.assert_eq(env.manager.setting_snapshot(KEY), nil)
			helpers.assert_eq(#env.labels, 0)
		end)
		H.run({ deps = { save_prefs = false } }, function(env)
			env.manager.apply_setting_transaction(opts(12))
			for _, label in ipairs(env.labels) do
				helpers.assert_true(label:find("preference", 1, true) == nil, label)
			end
		end)
		H.run({}, function(env)
			env.manager.setting_snapshot(KEY)
			helpers.assert_eq(env.labels[1], "LLM display runtime snapshot")
		end)
	end)

	helpers.it("admits an odd context length", function()
		H.run({}, function(env)
			helpers.assert_eq(env.manager.apply_setting_transaction(
				{ key = "llm_context_length", value = 301, runtime_fn = "set_llm_context_length" }), true)
		end)
	end)

	helpers.it("retries only the boundary still owed, not the ones already settled", function()
		H.run({}, function(env)
			local broken = true
			env.behaviour.menu = function() return false end
			env.behaviour[SETTER] = function(value)
				env.runtime.llm_max_words = value
				return not broken or value == 12
			end
			env.behaviour.menu = function() env.behaviour.menu = nil; return false end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			broken = false
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(nil, { publish_setting = false })), true)
			helpers.assert_eq(table.concat(env.events, ","), "set_llm_max_words,set_llm_max_words,save,menu")
		end)
	end)

	helpers.it("retires each compensation once it settles while another boundary stays owed", function()
		H.run({}, function(env)
			env.native.llm_max_words = 5
			local menus = 0
			env.behaviour.menu = function() menus = menus + 1; return false end
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(12)), false)
			env.clear()
			helpers.assert_eq(env.manager.apply_setting_transaction(opts(3)), false)
			helpers.assert_eq(table.concat(env.events, ","), "menu", "only the menu is still owed")
		end)
	end)
end)
