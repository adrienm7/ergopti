--- tests/unit/hotstrings/engine/matcher/test_app_gate_scope.lua

--- ==============================================================================
--- MODULE: Hotstring Application Gate and Delimiter Scope (shared)
--- DESCRIPTION:
--- Which entries are out in the application in front (a language typed there, or
--- an application where only the user's own run), and which delimiter settings a
--- reset removes from the configuration.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppGate = require("hotstrings.engine.matcher.app_gate")
local AppScope = require("hotstrings.engine.catalogue.app_scope")
local Scope = require("hotstrings.engine.matcher.terminator_scope")
local Catalogue = require("layouts.engine.layers.terminators_catalogue")

local function with_gate(languages, personal_only, body)
	AppGate.set_blocked_languages(languages)
	AppGate.set_personal_only(personal_only)
	local ok, failure = pcall(body)
	AppGate.set_blocked_languages(nil)
	AppGate.set_personal_only(false)
	assert(ok, failure)
end

helpers.describe("shared.app_gate: which entries are out in the application in front", function()
	local tagged = { conflicts = { "de", "en" } }
	local shipped = {}
	local own = { is_private = true }

	helpers.it("blocks nothing while no language is typed and every entry runs", function()
		for _, set in ipairs({ false, {}, "en" }) do
			with_gate(set or nil, false, function()
				helpers.assert_eq(AppGate.blocks(tagged), false)
				helpers.assert_eq(AppGate.allows(tagged, { "x" }, 0), true)
			end)
		end
	end)

	helpers.it("blocks an entry any of whose languages is typed, and no other", function()
		with_gate({ en = true }, false, function()
			helpers.assert_eq(AppGate.blocks(tagged), true)
			helpers.assert_eq(AppGate.blocks({ conflicts = { "de" } }), false)
			helpers.assert_eq(AppGate.blocks(shipped), false)
			helpers.assert_eq(AppGate.allows(shipped, { "x" }, 0), true)
		end)
	end)

	helpers.it("releases a blocked entry only where the sentence is in another language", function()
		with_gate({ en = true }, false, function()
			local french = { "i", "l", " ", "e", "s", "t", " ", "d", "a", "n", "s", " ", "l", "e", " ", "m", "e", "m", "e" }
			helpers.assert_eq(AppGate.allows({ conflicts = { "en" } }, french, 15), true)
			-- Only the words before the trigger are read.
			helpers.assert_eq(AppGate.allows({ conflicts = { "en" } }, french, 0), false)
		end)
	end)

	helpers.it("lets only the user's own entries run where asked to", function()
		with_gate(nil, true, function()
			helpers.assert_eq(AppGate.blocks(shipped), true)
			helpers.assert_eq(AppGate.allows(shipped, { "x" }, 0), false)
			helpers.assert_eq(AppGate.blocks(own), false)
			helpers.assert_eq(AppGate.allows(own, { "x" }, 0), true)
		end)
		with_gate(nil, "yes", function() helpers.assert_eq(AppGate.blocks(shipped), false) end)
	end)

	helpers.it("still keeps a personal entry out for its languages", function()
		with_gate({ en = true }, true, function()
			helpers.assert_eq(AppGate.blocks({ is_private = true, conflicts = { "en" } }), true)
		end)
	end)
end)

helpers.describe("shared.app_scope: the scope of an application", function()
	helpers.it("says which entries are the user's own", function()
		for _, group in ipairs({ "personal", "custom", "personal_hotstrings", "personal_ext_notes" }) do
			helpers.assert_eq(AppScope.is_personal({ group = group }), true, group)
		end
		for _, group in ipairs({ "rolls", "personal_ext", "my_personal", "" }) do
			helpers.assert_eq(AppScope.is_personal({ group = group }), false, group)
		end
		helpers.assert_eq(AppScope.is_personal({}), false)
		helpers.assert_eq(AppScope.is_personal({ personal_source = {} }), true)
		helpers.assert_eq(AppScope.is_personal({ is_private = false }), false)
		helpers.assert_eq(AppScope.is_personal_group(12), false)
	end)

	helpers.it("runs a hotstring only in a scope that allows its owner", function()
		helpers.assert_eq(AppScope.runs(AppScope.ALL, false), true)
		helpers.assert_eq(AppScope.runs(AppScope.PERSONAL, true), true)
		helpers.assert_eq(AppScope.runs(AppScope.PERSONAL, false), false)
		helpers.assert_eq(AppScope.runs(AppScope.NONE, true), false)
	end)
end)

helpers.describe("shared.terminator_scope: the delimiter choices a reset removes", function()
	local shipped = {}
	for _, def in ipairs(Catalogue) do
		if def.key and def.custom ~= true then shipped[#shipped + 1] = def.key end
	end

	helpers.it("lists one default per shipped delimiter", function()
		local defaults, consume = Scope.defaults(), Scope.consume_defaults()
		local count = 0
		for _ in pairs(defaults) do count = count + 1 end
		helpers.assert_eq(count, #shipped)
		for _, def in ipairs(Catalogue) do
			if def.key and def.custom ~= true then
				helpers.assert_eq(defaults[def.key], def.default_enabled ~= false, def.key)
				helpers.assert_eq(consume[def.key], def.consume == true, def.key)
			end
		end
		local enabled, consumed = 0, 0
		for _, key in ipairs(shipped) do
			if defaults[key] then enabled = enabled + 1 end
			if consume[key] then consumed = consumed + 1 end
		end
		helpers.assert_true(enabled > 0 and consumed > 0)
		helpers.assert_true(consumed < #shipped)
	end)

	helpers.it("names only stored shipped leaves, state then consumption, sorted", function()
		local first, second = shipped[1], shipped[2]
		local low, high = first, second
		if high < low then low, high = high, low end
		local paths = Scope.builtin_state_leaves({ hotstrings = {
			terminator_states = { [first] = false, [second] = true, mine = true },
			terminator_consume = { [first] = true },
		} })
		local read = {}
		for _, path in ipairs(paths) do read[#read + 1] = table.concat(path, ".") end
		helpers.assert_eq(table.concat(read, " "), table.concat({
			"hotstrings.terminator_states." .. low,
			"hotstrings.terminator_states." .. high,
			"hotstrings.terminator_consume." .. first,
		}, " "))
	end)

	helpers.it("removes nothing from a configuration without such tables", function()
		helpers.assert_eq(#Scope.builtin_state_leaves({}), 0)
		helpers.assert_eq(#Scope.builtin_state_leaves({ hotstrings = 3 }), 0)
		helpers.assert_eq(#Scope.builtin_state_leaves({ hotstrings = { terminator_states = "no" } }), 0)
		helpers.assert_eq(#Scope.builtin_state_leaves({ hotstrings = { terminator_states = {} } }), 0)
		-- An array is another shape than the choices table: it is left alone.
		helpers.assert_eq(#Scope.builtin_state_leaves({ hotstrings = { terminator_states = { "x" } } }), 0)
		helpers.assert_true(not pcall(Scope.builtin_state_leaves, nil))
	end)
end)
