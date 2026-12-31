--- tests/unit/menu/engine/test_native_presentation_core_mut.lua

--- ==============================================================================
--- MODULE: Declared Native Presentation Behaviour
--- DESCRIPTION:
--- Admission of a declared title, each way an owner or a declaration can move
--- between reads, and the receipts of one driver's receiver.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("menu.engine.native_presentation_core")

--- An assertion message, whole: the interpreter may put a position before it.
local function assert_message(err, text)
	helpers.assert_true(err == text or err:sub(-#text - 2) == ": " .. text, err)
end


local function descriptor(overrides)
	local base = { kind = "dialog", title_key = "a.title_1", platforms = { "hs", "linux" } }
	for key, value in pairs(overrides or {}) do base[key] = value end
	return base
end

--- A working cohort; `state` lets a test change an answer between reads.
local function cohort()
	local state = { locale = "fr", title = "Titre", source = descriptor(), alive = true, lookups = {}, reads = 0 }
	local policy = { native_presentation = function(id, kind, platform)
		state.lookups[#state.lookups + 1] = { id, kind, platform }
		if state.on_lookup then state.on_lookup() end
		return state.source
	end }
	local translator = { get = function(key)
		if state.on_get then state.on_get() end
		return state.title, key
	end }
	local locale = {
		get = function() end,
		current_locale = function()
			state.reads = state.reads + 1
			if state.on_locale then state.on_locale() end
			return state.locale
		end,
	}
	state.policy, state.translator, state.locale_owner = policy, translator, locale
	state.prepare = function(id, kind, platform)
		return Core.prepare(policy, translator, locale, id or "quit", kind or "dialog", platform or "hs",
			function() return state.alive end)
	end
	return state
end





-- =================================
-- =================================
-- ======= 1/ Admission ============
-- =================================
-- =================================

helpers.describe("native presentation: prepare", function()
	helpers.it("answers the translated title and a live predicate", function()
		local state = cohort()
		local prepared = state.prepare("quit_2", "dialog", "linux")
		helpers.assert_eq(prepared.title, "Titre")
		helpers.assert_eq(prepared.current(), true)
		helpers.assert_eq(state.lookups[1], { "quit_2", "dialog", "linux" })
		state.source = descriptor({ kind = "notification", platforms = { "ahk" } })
		helpers.assert_eq(state.prepare("n", "notification", "ahk").title, "Titre")
	end)

	helpers.it("refuses a wrong id, kind, platform or predicate before any read", function()
		for _, case in ipairs({
			{ "", "dialog", "hs" }, { "1a", "dialog", "hs" }, { "A", "dialog", "hs" }, { "a-b", "dialog", "hs" },
			{ 3, "dialog", "hs" }, { "a", "menu", "hs" }, { "a", "dialog", "win" },
		}) do
			local state = cohort()
			helpers.assert_nil(state.prepare(case[1], case[2], case[3]))
			helpers.assert_eq(state.reads, 0)
		end
		local state = cohort()
		helpers.assert_nil(Core.prepare(state.policy, state.translator, state.locale_owner, "a", "dialog", "hs", true))
		helpers.assert_eq(state.reads, 0)
	end)

	helpers.it("refuses owners that are not plain tables with their functions", function()
		for _, owner in ipairs({ "policy", "translator", "locale_owner" }) do
			local state = cohort()
			setmetatable(state[owner], {})
			helpers.assert_nil(state.prepare(), owner)
			helpers.assert_eq(state.reads, 0, owner)
		end
		local state = cohort()
		for _, args in ipairs({
			{ nil, state.translator, state.locale_owner }, { state.policy, "t", state.locale_owner },
			{ state.policy, state.translator, false },
			{ {}, state.translator, state.locale_owner }, { state.policy, {}, state.locale_owner },
			{ state.policy, state.translator, { get = state.locale_owner.get } },
			{ state.policy, state.translator, { current_locale = state.locale_owner.current_locale } },
		}) do
			helpers.assert_nil(Core.prepare(args[1], args[2], args[3], "a", "dialog", "hs", function() return true end))
		end
		helpers.assert_eq(state.reads, 0)
	end)

	helpers.it("refuses a dead source before and between reads", function()
		local state = cohort()
		state.alive = false
		helpers.assert_nil(state.prepare())
		helpers.assert_eq(state.reads, 0)
		state.alive = 1
		helpers.assert_nil(state.prepare())
		for _, hook in ipairs({ "on_locale", "on_lookup", "on_get" }) do
			state = cohort()
			state[hook] = function() state.alive = false end
			helpers.assert_nil(state.prepare(), hook)
		end
		state = cohort()
		state.on_locale = function() state.alive = false end
		state.prepare()
		helpers.assert_eq(#state.lookups, 0, "no lookup after the source died")
	end)

	helpers.it("refuses an unusable locale code or a raising reader", function()
		for _, code in ipairs({ "", 3, false }) do
			local state = cohort()
			state.locale = code
			helpers.assert_nil(state.prepare())
			helpers.assert_eq(#state.lookups, 0)
		end
		for _, hook in ipairs({ "on_locale", "on_lookup", "on_get" }) do
			local state = cohort()
			state[hook] = function() error("x") end
			helpers.assert_nil(state.prepare(), hook)
		end
	end)
end)

helpers.describe("native presentation: prepare", function()
	helpers.it("refuses a malformed declaration", function()
		local bad = {
			"text",
			setmetatable(descriptor(), {}),
			descriptor({ kind = "notification" }),
			descriptor({ title_key = 3 }), descriptor({ title_key = "" }), descriptor({ title_key = "A" }),
			descriptor({ title_key = "a-b" }), descriptor({ title_key = "1a" }),
			descriptor({ platforms = "hs" }), descriptor({ platforms = setmetatable({ "hs" }, {}) }),
			descriptor({ extra = 1 }),
			descriptor({ platforms = {} }),
			descriptor({ platforms = { "linux" } }),
			descriptor({ platforms = { "hs", "hs" } }),
			descriptor({ platforms = { "hs", "windows" } }),
			descriptor({ platforms = { [1] = "hs", [3] = "linux" } }),
			descriptor({ platforms = { [2] = "hs" } }),
			descriptor({ platforms = { [4] = "hs" } }),
			descriptor({ platforms = { [0] = "hs" } }),
			descriptor({ platforms = { [1.5] = "hs" } }),
			descriptor({ platforms = { x = "hs" } }),
		}
		for index, source in ipairs(bad) do
			local state = cohort()
			state.source = source
			helpers.assert_nil(state.prepare(), "case " .. index)
		end
		local state = cohort()
		state.source = { kind = "dialog", title_key = "a" }
		helpers.assert_nil(state.prepare())
		state.source = descriptor({ platforms = { "linux", "ahk", "hs" } })
		helpers.assert_eq(state.prepare().title, "Titre")
	end)

	helpers.it("refuses an empty, echoed, non-string or raising translation", function()
		for _, title in ipairs({ "", "a.title_1", 5, false }) do
			local state = cohort()
			state.title = title
			helpers.assert_nil(state.prepare(), tostring(title))
		end
	end)

	helpers.it("turns stale when an owner, the locale or the declaration moves", function()
		local moves = {
			function(s) s.alive = false end,
			function(s) s.policy.native_presentation = function() return descriptor() end end,
			function(s) s.translator.get = function() return "Titre" end end,
			function(s) s.locale_owner.get = function() end end,
			function(s) s.locale_owner.current_locale = function() return "fr" end end,
			function(s) setmetatable(s.policy, {}) end,
			function(s) setmetatable(s.translator, {}) end,
			function(s) setmetatable(s.locale_owner, {}) end,
			function(s) s.locale = "en" end,
			function(s) s.on_locale = function() error("gone") end end,
			function(s) s.on_lookup = function() error("gone") end end,
			function(s) s.source = descriptor({ title_key = "other" }) end,
			function(s) s.source = descriptor({ platforms = { "hs" } }) end,
			function(s) s.source = descriptor({ platforms = { "linux", "hs" } }) end,
			function(s) s.source = nil end,
			function(s) s.source = descriptor({ platforms = { "ahk", "linux" } }) end,
			function(s) s.on_locale = function() s.alive = false end end,
			function(s) s.on_lookup = function() s.alive = false end end,
		}
		for index, move in ipairs(moves) do
			local state = cohort()
			local prepared = state.prepare("quit", "dialog", index == 16 and "linux" or "hs")
			helpers.assert_eq(prepared.current(), true, "case " .. index)
			move(state)
			helpers.assert_eq(prepared.current(), false, "case " .. index)
		end
	end)

	helpers.it("asks the lookup again with the same identity and keeps the answer live", function()
		local state = cohort()
		local prepared = state.prepare("quit", "dialog", "linux")
		state.lookups = {}
		helpers.assert_eq(prepared.current(), true)
		helpers.assert_eq(state.lookups, { { "quit", "dialog", "linux" } })
	end)
end)

helpers.describe("native presentation: prepare", function()
	helpers.it("reads nothing more once the owners are dead", function()
		local state = cohort()
		local prepared = state.prepare()
		local reads, lookups = state.reads, #state.lookups
		state.alive = false
		helpers.assert_eq(prepared.current(), false)
		helpers.assert_eq({ state.reads, #state.lookups }, { reads, lookups })
	end)

	helpers.it("does not translate a title whose locale moved during the lookup", function()
		local state = cohort()
		local translated = 0
		state.on_get = function() translated = translated + 1 end
		state.on_lookup = function() state.locale = "en" end
		helpers.assert_nil(state.prepare())
		helpers.assert_eq(translated, 0)
	end)

	helpers.it("answers nothing when the owners move during the title lookup", function()
		local state = cohort()
		state.on_get = function() state.locale = "en" end
		helpers.assert_nil(state.prepare())
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Receiver =============
-- =================================
-- =================================

local TITLES_NAME = "core.ui._generated.window_titles"
local CORE_NAME = "menu.engine.native_presentation_core"
local NAME, I18N, LOCALE, IMPL = "__mut.receiver", "__mut.i18n", "__mut.locale", "__mut.core"

--- Runs body over a receiver wired to fake owners, restoring package.loaded.
local function with_receiver(platform, body, prepare_double)
	local names = { TITLES_NAME, CORE_NAME, NAME, I18N, LOCALE, IMPL }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local state = { title = "Bonjour", locale = "fr", source = descriptor(), lookups = {} }
	local policy = { native_presentation = function(id, kind, asked)
		state.lookups[#state.lookups + 1] = { id, kind, asked }
		if state.on_lookup then state.on_lookup() end
		return state.source
	end }
	local i18n = { get = function() return state.title end }
	local locale = { get = function() end, current_locale = function() return state.locale end }
	local impl = { get = function() end, current_locale = function() end }
	package.loaded[TITLES_NAME] = policy
	package.loaded[CORE_NAME] = Core
	package.loaded[I18N], package.loaded[LOCALE], package.loaded[IMPL] = i18n, locale, impl
	-- The receiver retains the preparation it finds when it is built.
	local real_prepare = Core.prepare
	if prepare_double then Core.prepare = prepare_double end
	local receiver = Core.receiver({ platform = platform, name = NAME, i18n = { name = I18N, module = i18n },
		locale = { name = LOCALE, module = locale }, core = { name = IMPL, module = impl } })
	package.loaded[NAME] = receiver
	state.policy, state.i18n, state.locale_owner, state.impl, state.receiver = policy, i18n, locale, impl, receiver
	local ok, err = pcall(body, state)
	Core.prepare = real_prepare
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

local function valid_options()
	return { platform = "hs", name = "n", i18n = { name = "i", module = {} },
		locale = { name = "l", module = {} }, core = { name = "c", module = {} } }
end

helpers.describe("native presentation: receiver options", function()

	helpers.it("accepts both platforms and refuses bad options", function()
		local function refused(options, text)
			local ok, err = pcall(Core.receiver, options)
			helpers.assert_eq(ok, false, text)
			assert_message(err, "native presentation receiver: " .. text)
		end
		refused(nil, "options must be a plain table")
		refused(setmetatable(valid_options(), {}), "options must be a plain table")
		local options = valid_options()
		options.extra = 1
		refused(options, "unknown option extra")
		for _, platform in ipairs({ "ahk", "x" }) do
			options = valid_options()
			options.platform = platform
			refused(options, "unknown platform " .. platform)
		end
		for _, name in ipairs({ "", 2 }) do
			options = valid_options()
			options.name = name
			refused(options, "name must be its package.loaded key")
		end
		for _, owner in ipairs({ "i18n", "locale", "core" }) do
			for _, entry in ipairs({ false, { name = "", module = {} }, { name = 1, module = {} },
				{ name = "x", module = "m" }, setmetatable({ name = "x", module = {} }, {}) }) do
				options = valid_options()
				options[owner] = entry
				refused(options, owner .. " needs its name and module")
			end
		end
		for _, platform in ipairs({ "hs", "linux" }) do
			options = valid_options()
			options.platform = platform
			options.i18n.module.get = function() end
			local receiver = Core.receiver(options)
			helpers.assert_eq(type(receiver.prepare), "function", platform)
			helpers.assert_eq(type(receiver.title), "function", platform)
		end
	end)
end)

helpers.describe("native presentation: receipts", function()
	helpers.it("issues opaque receipts for the driver platform", function()
		for _, platform in ipairs({ "hs", "linux" }) do
			with_receiver(platform, function(state)
				local receipt = state.receiver.prepare("quit", "dialog")
				helpers.assert_eq(receipt, {})
				helpers.assert_eq(state.lookups[1], { "quit", "dialog", platform })
				helpers.assert_eq(state.receiver.title(receipt), "Bonjour")
				local second = state.receiver.prepare("quit", "dialog")
				helpers.assert_true(second ~= receipt)
				helpers.assert_nil(state.receiver.title({}))
				helpers.assert_nil(state.receiver.title(nil))
			end)
		end
	end)

	helpers.it("admits only a plain, live preparation with a text title", function()
		local answer
		local function alive() return true end
		with_receiver("hs", function(state)
			local bad = {
				function() return nil end,
				function() return "title" end,
				function() return setmetatable({ title = "t", current = alive }, {}) end,
				function() return { title = 3, current = alive } end,
				function() return { title = "t" } end,
				function() return { title = "t", current = true } end,
				function() return { title = "t", current = function() return false end } end,
				function() return { title = "t", current = function() return 1 end } end,
				function() return { title = "t", current = function() error("x") end } end,
				function() package.loaded[IMPL] = {}; return { title = "t", current = alive } end,
				function() return { title = "t", current = function() package.loaded[IMPL] = {}; return true end } end,
				function() error("x") end,
			}
			for index, prepared in ipairs(bad) do
				answer = prepared
				helpers.assert_nil(state.receiver.prepare("quit", "dialog"), "case " .. index)
				package.loaded[IMPL] = state.impl
			end
			local live = true
			answer = function() return { title = "t", current = function() return live end } end
			local receipt = state.receiver.prepare("quit", "dialog")
			helpers.assert_eq(state.receiver.title(receipt), "t")
			live = 1
			helpers.assert_nil(state.receiver.title(receipt))
		end, function() return answer() end)
	end)

	helpers.it("keeps its retained functions out of the global table", function()
		with_receiver("hs", function()
			helpers.assert_nil(rawget(_G, "PrepareApi"))
			helpers.assert_nil(rawget(_G, "TitleApi"))
		end)
	end)

	helpers.it("refuses a receipt once the declaration or locale moved", function()
		with_receiver("hs", function(state)
			local receipt = state.receiver.prepare("quit", "dialog")
			state.locale = "en"
			helpers.assert_nil(state.receiver.title(receipt))
			state.locale = "fr"
			helpers.assert_eq(state.receiver.title(receipt), "Bonjour")
			state.source = descriptor({ title_key = "z" })
			helpers.assert_nil(state.receiver.title(receipt))
		end)
	end)
end)

helpers.describe("native presentation: receipts", function()
	helpers.it("refuses to prepare or deliver once any owner identity moved", function()
		local moves = {
			function(s) package.loaded[NAME] = {} end,
			function(s) package.loaded[TITLES_NAME] = {} end,
			function(s) package.loaded[CORE_NAME] = {} end,
			function(s) package.loaded[I18N] = {} end,
			function(s) package.loaded[LOCALE] = {} end,
			function(s) package.loaded[IMPL] = {} end,
			function(s) s.policy.native_presentation = function() return descriptor() end end,
			function(s) s.i18n.get = function() return "Bonjour" end end,
			function(s) s.locale_owner.get = function() end end,
			function(s) s.locale_owner.current_locale = function() return "fr" end end,
			function(s) s.impl.get = function() end end,
			function(s) s.impl.current_locale = function() end end,
			function(s) s.receiver.prepare = function() end end,
			function(s) s.receiver.title = function() end end,
			function(s) setmetatable(s.receiver, {}) end,
			function(s) setmetatable(s.policy, {}) end,
			function(s) setmetatable(s.i18n, {}) end,
			function(s) setmetatable(s.locale_owner, {}) end,
			function(s) setmetatable(s.impl, {}) end,
		}
		for index, move in ipairs(moves) do
			with_receiver("hs", function(state)
				local prepare, title = state.receiver.prepare, state.receiver.title
				local receipt = prepare("quit", "dialog")
				helpers.assert_eq(title(receipt), "Bonjour", "case " .. index)
				move(state)
				state.lookups = {}
				helpers.assert_nil(title(receipt), "case " .. index)
				helpers.assert_nil(prepare("quit", "dialog"), "case " .. index)
				helpers.assert_eq(state.lookups, {}, "case " .. index)
			end)
		end
	end)

	helpers.it("answers nothing when an owner moves during a delivery or a preparation", function()
		with_receiver("hs", function(state)
			local receipt = state.receiver.prepare("quit", "dialog")
			state.on_lookup = function() package.loaded[IMPL] = {} end
			helpers.assert_nil(state.receiver.title(receipt))
			package.loaded[IMPL] = state.impl
			helpers.assert_nil(state.receiver.prepare("quit", "dialog"))
		end)
	end)
end)
