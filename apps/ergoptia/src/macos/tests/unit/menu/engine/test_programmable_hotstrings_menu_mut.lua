--- tests/unit/menu/engine/test_programmable_hotstrings_menu_mut.lua

--- ==============================================================================
--- MODULE: Programmable Hotstring Menu Behaviour
--- DESCRIPTION:
--- The feature rows, commands and delay prompt handed to the renderer, with the
--- exact native calls of each click.
--- ==============================================================================

local helpers = require("tests.helpers")
local Menu = require("menu.engine.programmable_hotstrings")
local ValueCheck = require("settings.engine.value_check")

local FEATURE = "hotstrings.dynamic.user_code"
local DELAY_KEY = ValueCheck.KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS

--- An assertion message, whole: the interpreter may put a position before it.
local function assert_message(err, text)
	helpers.assert_true(err == text or err:sub(-#text - 2) == ": " .. text, err)
end


--- A menu over recording ports; `state` steers each answer.
local function setup(overrides)
	local state = { enabled = true, seconds = 2, master = true, calls = {}, set_answer = true,
		open = true, reload = true, create = true, problem = nil, prompt_opened = true }
	for key, value in pairs(overrides or {}) do state[key] = value end
	local function call(...) state.calls[#state.calls + 1] = { ... } end
	local ports = {
		problem = function() return state.problem end,
		master = function() return state.master end,
		get = function() return state.enabled, state.seconds end,
		set = function(enabled, seconds) call("set", enabled, seconds); return state.set_answer end,
		changed = function() call("changed") end,
		refusal = function(message) call("refusal", message) end,
		i18n = function(key)
			if key == "common.label_value" then return "{1} = {2}" end
			return "T:" .. key
		end,
		open = function() call("open"); if state.raise then error("x") end; return state.open end,
		reload = function() call("reload"); return state.reload end,
		create = function() call("create"); return state.create end,
		prompt = function(value, answer)
			call("prompt", value)
			state.answer = answer
			if state.immediate ~= nil then state.answered = answer(state.immediate) end
			return state.prompt_opened
		end,
	}
	ports.manifest = {
		build = function(key, group, a, b, options)
			state.build = { key = key, group = group, a = a, b = b, options = options }
			state.rows = {}
			local order = { "open_user_hotstring_source", "reload_user_hotstring_source", "create_user_hotstring_example" }
			for index, id in ipairs(order) do state.rows[index] = { fn = options.commands[id] } end
			return state.rows
		end,
	}
	state.ports = ports
	state.result = Menu.build(ports)
	return state
end

--- The feature row and its two entries, as the renderer would draw them.
local function feature(state)
	return state.build.options.feature_rows[FEATURE]()
end





-- ===================================
-- ===================================
-- ======= 1/ Entry Projection =======
-- ===================================
-- ===================================

helpers.describe("programmable hotstrings: parent entry", function()

	local function manifest(rows)
		local seen = {}
		return { build = function(key, group, a, providers, options)
			seen.args = { key, group, a, options }
			seen.providers = providers
			return rows
		end }, seen
	end

	helpers.it("renders the declared parent around the native controls", function()
		local rows, builder = { { title = "P" } }, function() end
		local double, seen = manifest(rows)
		helpers.assert_true(Menu.build_entry(double, builder) == rows)
		helpers.assert_eq(seen.args, { "programmable_hotstring_entry", "Hotstrings", nil, {} })
		helpers.assert_true(seen.providers.programmable_hotstrings == builder)
	end)

	helpers.it("turns the parent rows into provider data", function()
		local menu = { { title = "c" } }
		local double = manifest({ { title = "P", menu = menu, checked = true, disabled = false },
			{ title = "Q", checked = false, disabled = true } })
		local out = Menu.build_entry_rows(double, function() end)
		helpers.assert_eq(out, {
			{ label = "P", submenu = menu, checked = true, disabled = false },
			{ label = "Q", checked = false, disabled = true },
		})
		helpers.assert_true(out[1].submenu == menu)
		helpers.assert_eq(Menu.build_entry_rows(manifest({}), function() end), {})
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Feature Rows ==========
-- ==================================
-- ==================================

helpers.describe("programmable hotstrings: feature row", function()

	helpers.it("renders the declared menu with its commands", function()
		local state = setup()
		helpers.assert_eq({ state.build.key, state.build.group, state.build.a, state.build.b },
			{ "programmable_hotstrings", "Hotstrings" })
		helpers.assert_true(state.result == state.rows)
		helpers.assert_nil(state.rows[1].disabled)
	end)

	helpers.it("labels the row and its entries from the live state", function()
		local state = setup({ enabled = false })
		local row = feature(state)
		helpers.assert_eq(row.label, "T:menu.hotstrings.user_code.title")
		helpers.assert_eq(row.checked, false)
		helpers.assert_eq(#row.items, 2)
		helpers.assert_eq(row.items[1].label, "T:menu.hotstrings.user_code.title")
		helpers.assert_eq(row.items[1].checked, false)
		helpers.assert_eq(row.items[1].disabled, false)
		helpers.assert_eq(row.items[2].disabled, false)
		helpers.assert_eq(row.items[2].label, "T:hs_config.label_delay = 2000")
		state.master = false
		row = feature(state)
		helpers.assert_eq(row.items[1].disabled, true)
		helpers.assert_eq(row.items[2].disabled, true)
		state.master = 1
		helpers.assert_eq(feature(state).items[1].disabled, true)
	end)

	helpers.it("names a source problem on the feature row and greys opening a missing one", function()
		for _, problem in ipairs({ "missing", "failed" }) do
			local state = setup({ problem = problem })
			helpers.assert_eq(feature(state).label,
				"T:menu.hotstrings.user_code.title — T:menu.hotstrings.user_code.problem_" .. problem)
			helpers.assert_eq(feature(state).items[1].label, "T:menu.hotstrings.user_code.title")
			helpers.assert_eq(state.rows[1].disabled, problem == "missing" or nil)
			helpers.assert_nil(state.rows[2].disabled)
			helpers.assert_nil(state.rows[3].disabled)
		end
	end)

	helpers.it("refuses an unknown problem and a missing refusal port", function()
		local ok, err = pcall(setup, { problem = "broken" })
		helpers.assert_eq(ok, false)
		assert_message(err, "unknown programmable source problem: broken")
		ok, err = pcall(Menu.build, {})
		helpers.assert_eq(ok, false)
		assert_message(err, "programmable menu needs a refusal port")
	end)

	helpers.it("toggles the option through the native set", function()
		local state = setup()
		helpers.assert_eq(feature(state).items[1].action(), true)
		helpers.assert_eq(state.calls, { { "set", false, 2 }, { "changed" } })
		state = setup({ enabled = false })
		helpers.assert_eq(feature(state).items[1].action(), true)
		helpers.assert_eq(state.calls, { { "set", true, 2 }, { "changed" } })
	end)

	helpers.it("refuses a toggle with a redraw when the write cannot happen", function()
		for _, case in ipairs({
			{ { master = false }, { { "changed" } } },
			{ { seconds = -1 }, { { "changed" } } },
			{ { set_answer = false }, { { "set", false, 2 }, { "changed" } } },
			{ { set_answer = 1 }, { { "set", false, 2 }, { "changed" } } },
		}) do
			local state = setup(case[1])
			helpers.assert_eq(feature(state).items[1].action(), false)
			helpers.assert_eq(state.calls, case[2])
		end
		local state = setup({ enabled = "yes" })
		local row = feature(state)
		state.enabled = nil
		helpers.assert_eq(row.items[1].action(), true, "nil toggles to true")
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Delay Prompt ==========
-- ==================================
-- ==================================

helpers.describe("programmable hotstrings: delay prompt", function()

	local function open(overrides)
		local state = setup(overrides)
		local result = feature(state).items[2].action()
		return state, result
	end

	helpers.it("opens in milliseconds and answers whether it opened while waiting", function()
		local state, result = open()
		helpers.assert_eq(result, true)
		helpers.assert_eq(state.calls, { { "prompt", 2000 } })
		local _, closed = open({ prompt_opened = false })
		helpers.assert_eq(closed, false)
		local _, odd = open({ prompt_opened = "yes" })
		helpers.assert_eq(odd, false)
	end)

	helpers.it("commits the typed delay when the answer comes later", function()
		local state = open()
		state.calls = {}
		helpers.assert_eq(state.answer("500"), true)
		helpers.assert_eq(state.calls, { { "set", true, 0.5 }, { "changed" } })
	end)

	helpers.it("returns the outcome of an immediate answer over the opened flag", function()
		local state, result = open({ immediate = "3000", prompt_opened = false })
		helpers.assert_eq(result, true)
		helpers.assert_eq(state.calls, { { "prompt", 2000 }, { "set", true, 3 }, { "changed" } })
		local _, refused = open({ immediate = "3000", set_answer = false })
		helpers.assert_eq(refused, false)
	end)

	helpers.it("keeps one prompt's immediate outcome from the next", function()
		local _, first = open({ immediate = "3000", set_answer = false })
		helpers.assert_eq(first, false)
		local _, second = open()
		helpers.assert_eq(second, true)
		helpers.assert_nil(rawget(_G, "outcome"))
	end)

	helpers.it("does nothing for a cancelled prompt", function()
		local state = open()
		state.calls = {}
		helpers.assert_eq(state.answer(nil), false)
		helpers.assert_eq(state.calls, {})
	end)

	helpers.it("refuses when the state moved since the prompt opened", function()
		for _, change in ipairs({ { "enabled", false }, { "seconds", 3 } }) do
			local state = open()
			state.calls = {}
			state[change[1]] = change[2]
			helpers.assert_eq(state.answer("500"), false)
			helpers.assert_eq(state.calls, { { "changed" } })
		end
	end)

	helpers.it("tells a refused typed delay in words, then redraws", function()
		local state = open()
		state.calls = {}
		local typed = ValueCheck.parse_entry(ValueCheck.declaration(DELAY_KEY), "abc")
		helpers.assert_eq(state.answer("abc"), false)
		helpers.assert_eq(state.calls,
			{ { "refusal", ValueCheck.refusal_text(DELAY_KEY, typed, state.ports.i18n) }, { "changed" } })
		helpers.assert_contains(state.calls[1][2], "T:dialog.value_check")
	end)
end)





-- ==================================
-- ==================================
-- ======= 4/ Commands ==============
-- ==================================
-- ==================================

helpers.describe("programmable hotstrings: commands", function()

	local function run(id, overrides)
		local state = setup(overrides)
		local result = state.build.options.commands[id]()
		return state, result
	end

	helpers.it("redraws after a committed or refused command", function()
		for _, case in ipairs({
			{ "open_user_hotstring_source", "open" }, { "reload_user_hotstring_source", "reload" },
		}) do
			local state, result = run(case[1])
			helpers.assert_eq(result, true)
			helpers.assert_eq(state.calls, { { case[2] }, { "changed" } })
			state, result = run(case[1], { [case[2]] = false })
			helpers.assert_eq(result, false)
			helpers.assert_eq(state.calls, { { case[2] }, { "changed" } })
			state, result = run(case[1], { [case[2]] = "yes" })
			helpers.assert_eq(result, false)
		end
		local state, result = run("open_user_hotstring_source", { raise = true })
		helpers.assert_eq(result, false)
		helpers.assert_eq(state.calls, { { "open" }, { "changed" } })
	end)

	helpers.it("creates the example then enables it when the option is on", function()
		local state, result = run("create_user_hotstring_example")
		helpers.assert_eq(result, true)
		helpers.assert_eq(state.calls, { { "create" }, { "set", true, 2 }, { "changed" } })
	end)

	helpers.it("only creates while the option or the master is off", function()
		for _, overrides in ipairs({ { enabled = false }, { master = false }, { enabled = "yes" } }) do
			local state, result = run("create_user_hotstring_example", overrides)
			helpers.assert_eq(result, true)
			helpers.assert_eq(state.calls, { { "create" }, { "changed" } })
		end
	end)

	helpers.it("reports a failed creation or enable", function()
		local state, result = run("create_user_hotstring_example", { create = false })
		helpers.assert_eq(result, false)
		helpers.assert_eq(state.calls, { { "create" }, { "changed" } })
		state, result = run("create_user_hotstring_example", { create = "yes" })
		helpers.assert_eq(state.calls, { { "create" }, { "changed" } })
		state, result = run("create_user_hotstring_example", { set_answer = false })
		helpers.assert_eq(result, false)
		state, result = run("create_user_hotstring_example", { set_answer = "yes" })
		helpers.assert_eq(result, false)
	end)
end)
