--- _shared/tests/lua/settings_documents/publication_binding/publication_binding_mutation_contract.lua

--- ==============================================================================
--- MODULE: Binding Publication Boundary Contract
--- DESCRIPTION:
--- Pins every admission clause of the binding catalogues one by one: the exact
--- refusal of a malformed catalogue, the three answers of each family rule
--- (kept, retired, unjudged) and the withdrawal of a publication whose owner,
--- source identity or consumed field changed.
--- ==============================================================================

local Combinations = require("tap_hold.engine.key_combinations")
local Identity = require("settings.engine.publication.binding_identity")
local Publication = require("settings.engine.publication.binding_publication")

local POLICY = "tap_hold.engine.key_combinations"

local Kit = require("tests.lua.settings_documents.publication_binding.kit")

local with_loaded, reason = Kit.with_loaded, Kit.reason

local NAME = "tests.virtual.binding_publication_boundary"

--- One native owner with its accessor, by default one that names its owner.
local function owned(getter)
	local owner = {}
	owner.published_binding_catalogue = getter or function() return { from = owner } end
	return owner, owner.published_binding_catalogue
end


--- Retired reasons and the fit rule of each family.
local function identity_rules(helpers)
	local eq = helpers.assert_eq
	local refuses = Kit.asserter(helpers)
	helpers.it("names one retired reason per family", function()
		eq(Identity.RETIRED_GESTURE, "no gesture slot of this build has this name")
		eq(Identity.RETIRED_SCRIPT, "no script chord slot of this build has this name")
		eq(Identity.RETIRED_TAP, "no number-row tap key of this build has this name")
		eq(Identity.RETIRED_KEYBOARD, "no keyboard shortcut slot of this build has this name")
		eq(Identity.RETIRED_COMBINATION, "no ordered key-combination slot of this build has this name")
	end)

	helpers.it("keeps, retires or leaves unjudged a bare gesture id", function()
		local bare = { prefix = "", slots = { swipe = true } }
		eq(Identity.gesture_binding_fits("swipe", bare), true)
		eq(Identity.gesture_binding_fits("pinch", bare), false)
		eq(Identity.gesture_binding_fits("gesture__swipe", bare), nil, "a qualified id is another family's")
		eq(Identity.gesture_binding_fits("__swipe", bare), nil)
		eq(rawget(_G, "slot"), nil, "the rule leaks no global")
		eq(Identity.gesture_binding_fits(3, bare), nil)
		eq(Identity.gesture_binding_fits("swipe", nil), nil)
	end)

	helpers.it("keeps, retires or leaves unjudged a qualified gesture id", function()
		local qualified = { prefix = "gesture__", slots = { swipe = true } }
		eq(Identity.gesture_binding_fits("gesture__swipe", qualified), true)
		eq(Identity.gesture_binding_fits("gesture__pinch", qualified), false)
		eq(Identity.gesture_binding_fits("gesture__", qualified), false)
		eq(Identity.gesture_binding_fits("swipe", qualified), nil)
		eq(Identity.gesture_binding_fits("tap_key__swipe", qualified), nil)
	end)

	helpers.it("refuses a malformed published gesture catalogue", function()
		for label, catalogue in pairs({
			scalar = 1, text = "gesture__", prefixless = { slots = { a = true } },
			numbered = { prefix = 1, slots = { a = true } }, slotless = { prefix = "" }, listed = { prefix = "", slots = "a" },
		}) do
			refuses("config_binding_identity: invalid published catalogue",
				function() Identity.gesture_binding_fits("a", catalogue) end, label)
		end
		for label, slots in pairs({
			number = { true }, empty = { [""] = true }, qualified = { a__b = true }, leading = { __a = true }, refused = { a = false }, truthy = { a = 1 },
		}) do
			refuses("config_binding_identity: invalid published slot set",
				function() Identity.gesture_binding_fits("a", { prefix = "", slots = slots }) end, label)
		end
		eq(Identity.gesture_binding_fits("a", { prefix = "", slots = {} }), false, "an empty gesture catalogue retires all")
	end)

	local families = {
		{ rule = "script_binding_fits", prefix = "script__", message = "config_binding_identity: invalid published script catalogue" },
		{ rule = "tap_binding_fits", prefix = "tap_key__", message = "config_binding_identity: invalid published tap-key catalogue" },
		{ rule = "keyboard_binding_fits", prefix = "keyboard__", message = "config_binding_identity: invalid published keyboard catalogue" },
		{ rule = "combination_binding_fits", prefix = "combination__", message = "config_binding_identity: invalid published combination catalogue" },
	}
	for _, family in ipairs(families) do
		helpers.it(family.rule .. " judges only its own acknowledged prefix", function()
			local fits = Identity[family.rule]
			local catalogue = { prefix = family.prefix, slots = { one = true } }
			eq(fits(family.prefix .. "one", catalogue), true)
			eq(fits(family.prefix .. "two", catalogue), false)
			eq(fits("other__one", catalogue), nil)
			eq(fits(nil, catalogue), nil)
			eq(fits(family.prefix .. "one", nil), nil, "a missing publication judges nothing")
			for label, broken in pairs({
				scalar = "x", foreign = { prefix = "gesture__", slots = { one = true } }, bare = { slots = { one = true } },
				slotless = { prefix = family.prefix }, listed = { prefix = family.prefix, slots = "one" },
				empty = { prefix = family.prefix, slots = {} },
			}) do
				refuses(family.message, function() fits(family.prefix .. "one", broken) end, label)
			end
		end)
	end
end


--- The catalogues projected from native sources.
local function identity_projections(helpers)
	local eq = helpers.assert_eq
	local refuses = Kit.asserter(helpers)
	helpers.it("projects the tap keys and refuses each malformed source", function()
		local message = "config_binding_identity: invalid native tap-key catalogue"
		local keys = { { id = "digit_1" }, { id = "digit_2" } }
		local catalogue = Identity.tap_binding_catalogue(keys)
		eq(catalogue, { prefix = "tap_key__", slots = { digit_1 = true, digit_2 = true } })
		for label, broken in pairs({
			scalar = 1, empty = {}, metatable = setmetatable({ { id = "a" } }, {}), sparse = { { id = "a" }, [3] = { id = "b" } },
			named = { a = { id = "a" } }, zero = { [0] = { id = "a" } }, fraction = { [1.5] = { id = "a" } },
			scalar_key = { "a" }, inherited = { setmetatable({ id = "a" }, {}) }, idless = { {} }, numbered = { { id = 1 } },
			blank = { { id = "" } }, qualified = { { id = "a__b" } }, twice = { { id = "a" }, { id = "a" } },
			leading = { { id = "__a" } }, headless = { [2] = { id = "a" } }, number_key = { 5 },
		}) do
			refuses(message, function() Identity.tap_binding_catalogue(broken) end, label)
		end
	end)

	helpers.it("projects the keyboard slots and refuses each malformed source", function()
		local message = "config_binding_identity: invalid native keyboard catalogue"
		eq(Identity.keyboard_binding_catalogue({ "at_hash", "ctrl_a" }),
			{ prefix = "keyboard__", slots = { at_hash = true, ctrl_a = true } })
		for label, broken in pairs({
			scalar = 1, empty = {}, metatable = setmetatable({ "a" }, {}), sparse = { "a", [3] = "b" }, named = { a = "a" },
			zero = { [0] = "a" }, fraction = { [1.5] = "a" }, number = { 1 }, blank = { "" }, qualified = { "a__b" }, twice = { "a", "a" },
			leading = { "__a" }, headless = { [2] = "a" },
		}) do
			refuses(message, function() Identity.keyboard_binding_catalogue(broken) end, label)
		end
	end)

	helpers.it("projects every ordered pair of distinct combination keys", function()
		eq(Identity.combination_binding_catalogue({ { id = "a" }, { id = "b" }, { id = "c" } }), {
			prefix = "combination__",
			slots = { a_then_b = true, a_then_c = true, b_then_a = true, b_then_c = true, c_then_a = true, c_then_b = true },
		})
		eq(Identity.combination_binding_catalogue({ { id = "a" }, { id = "b" } }).slots, { a_then_b = true, b_then_a = true })
		refuses("config_binding_identity: at least two native combination keys required",
			function() Identity.combination_binding_catalogue({ { id = "a" } }) end)
	end)

	helpers.it("refuses ordered pairs once their separator owner changed", function()
		local message = "config_binding_identity: original ordered-pair separator required"
		local keys = { { id = "a" }, { id = "b" } }
		local function build() return Identity.combination_binding_catalogue(keys) end
		local copy = {}
		for key, value in pairs(Combinations) do copy[key] = value end
		with_loaded(POLICY, copy, function() refuses(message, build, "a copied policy") end)
		local separator = Combinations.PAIR_SEPARATOR
		Combinations.PAIR_SEPARATOR = "_and_"
		local failure = helpers.assert_throws(build)
		Combinations.PAIR_SEPARATOR = separator
		eq(reason(failure), message)
		setmetatable(Combinations, {})
		failure = helpers.assert_throws(build)
		setmetatable(Combinations, nil)
		eq(reason(failure), message)
		eq(build().prefix, "combination__")
		-- A build whose separator was never the declared one publishes no pair at all.
		local module = "settings.engine.publication.binding_identity"
		with_loaded(POLICY, { PAIR_SEPARATOR = "_and_" }, function()
			with_loaded(module, nil, function()
				local other = require(module)
				refuses(message, function() other.combination_binding_catalogue(keys) end)
			end)
		end)
	end)
end


--- Registration and the owner each family answers for.
local function accessor_registration(helpers)
	local eq = helpers.assert_eq
	local refuses = Kit.asserter(helpers)
	helpers.it("refuses each malformed registration with one reason", function()
		local message = "config_binding_publication: invalid or repeated native registration"
		with_loaded(NAME, nil, function()
			local owner, getter = owned()
			local text = "getter"
			local cases = {
				domain = { "layout", NAME, owner, getter }, module = { "tap", 3, owner, getter }, blank = { "tap", "", owner, getter },
				scalar = { "tap", NAME, "owner", getter }, number = { "tap", NAME, 3, getter }, foreign = { "tap", NAME, owner, function() end },
				uncallable = { "tap", NAME, { published_binding_catalogue = text }, text },
				inherited = { "tap", NAME, setmetatable({ published_binding_catalogue = getter }, {}), getter },
				unexported = { "tap", NAME, {}, getter },
			}
			for label, case in pairs(cases) do
				refuses(message, function() Publication.register(case[1], case[2], case[3], case[4]) end, label)
			end
			Publication.register("tap", NAME, owner, getter)
			refuses(message, function() Publication.register("tap", NAME, owner, getter) end, "repeated")
		end)
	end)

	helpers.it("admits a loading sentinel and refuses another registered module", function()
		local owner, getter = owned()
		with_loaded(NAME, {}, function()
			refuses("config_binding_publication: another native owner is registered",
				function() Publication.register("script", NAME, owner, getter) end)
		end)
		with_loaded(NAME, true, function()
			Publication.register("script", NAME, owner, getter)
			eq(Publication.owner_is_current("script", NAME, owner), false, "a sentinel is not the owner")
		end)
		local loaded, loaded_getter = owned()
		with_loaded(NAME, loaded, function()
			Publication.register("script", NAME, loaded, loaded_getter)
			eq(Publication.owner_is_current("script", NAME, loaded), true)
			eq(Publication.owner_is_current("script", NAME, owner), false, "the predecessor is withdrawn")
			eq(Publication.current("script", NAME, loaded).from, loaded)
		end)
		with_loaded(NAME, owner, function()
			eq(Publication.owner_is_current("script", NAME, owner), true, "a restored predecessor is current again")
		end)
	end)

	for _, domain in ipairs({ "keyboard", "script", "tap", "gesture", "combination" }) do
		helpers.it("registers and publishes the " .. domain .. " family for its owner alone", function()
			local owner, getter = owned()
			with_loaded(NAME, owner, function()
				eq(Publication.owner_is_current(domain, NAME, owner), false, "nothing is registered yet")
				Publication.register(domain, NAME, owner, getter)
				eq(Publication.owner_is_current(domain, NAME, owner), true)
				eq(Publication.owner_is_current(domain, NAME .. ".other", owner), false)
				eq(Publication.owner_is_current("layout", NAME, owner), false)
				eq(Publication.owner_is_current(domain, NAME, nil), false)
				eq(Publication.owner_is_current(domain, NAME, NAME), false)
				eq(Publication.current(domain, NAME, owner).from, owner)
				eq(Publication.current(domain, NAME, {}), nil)
				setmetatable(owner, {})
				eq(Publication.owner_is_current(domain, NAME, owner), false)
				setmetatable(owner, nil)
				owner.published_binding_catalogue = function() return {} end
				eq(Publication.owner_is_current(domain, NAME, owner), false)
				eq(Publication.current(domain, NAME, owner), nil)
				owner.published_binding_catalogue = nil
				eq(Publication.owner_is_current(domain, NAME, owner), false)
			end)
		end)
	end
end


--- Successors, detached slots and weak retention.
local function accessor_withdrawal(helpers)
	local eq = helpers.assert_eq
	helpers.it("withdraws an unregistered successor loaded under the same name", function()
		local owner, getter = owned()
		with_loaded(NAME, owner, function() Publication.register("gesture", NAME, owner, getter) end)
		local successor = {}
		with_loaded(NAME, successor, function()
			eq(Publication.owner_is_current("gesture", NAME, successor), false)
			eq(Publication.owner_is_current("gesture", NAME, owner), false)
		end)
	end)

	helpers.it("detaches the slot ids of a current owner only", function()
		local owner, getter = owned()
		local catalogue = { prefix = "gesture__", slots = { swipe = { label = "Swipe" }, pinch = 2 }, private = true }
		with_loaded(NAME, owner, function()
			eq(Publication.slot_publication("gesture", NAME, owner, catalogue), nil, "an unregistered owner publishes nothing")
			Publication.register("gesture", NAME, owner, getter)
			eq(Publication.slot_publication("gesture", NAME, owner, nil), nil)
			eq(Publication.slot_publication("gesture", NAME, owner, catalogue),
				{ prefix = "gesture__", slots = { swipe = true, pinch = true } })
			eq(catalogue.slots.pinch, 2, "the owner's catalogue is not touched")
		end)
	end)

	helpers.it("retains no withdrawn owner through its accessor closure", function()
		local probe = setmetatable({}, { __mode = "k" })
		do
			local owner, getter = owned()
			probe[owner] = true
			with_loaded(NAME, owner, function() Publication.register("tap", NAME, owner, getter) end)
		end
		collectgarbage("collect"); collectgarbage("collect")
		eq(next(probe), nil, "the ledgers hold the owner weakly")
	end)
end


--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	require("tests.lua.settings_documents.publication_binding.keyboard")(helpers)
	helpers.describe("binding identity catalogues (boundaries)", function()
		identity_rules(helpers)
		identity_projections(helpers)
	end)

	helpers.describe("binding accessor authority (boundaries)", function()
		accessor_registration(helpers)
		accessor_withdrawal(helpers)
	end)
end
