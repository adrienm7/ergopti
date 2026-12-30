--- _shared/tests/lua/settings_documents/publication_binding/keyboard.lua

--- ==============================================================================
--- MODULE: Keyboard Catalogue Publication Vectors
--- DESCRIPTION:
--- The published keyboard inventory: its projection, withdrawal, refusals and
--- the composed logical and physical domains.
--- ==============================================================================

local Identity = require("settings.engine.publication.binding_identity")
local Keyboard = require("settings.engine.publication.keyboard_publication")
local Publication = require("settings.engine.publication.binding_publication")

local FACADE = "settings.engine.publication.keyboard_publication"
local NATIVE_KEYBOARD = "shortcuts.engine.keyboard_shortcuts"

local Kit = require("tests.lua.settings_documents.publication_binding.kit")

local with_loaded = Kit.with_loaded

--- One key inventory and one modifier group inventory.
local function source()
	return { { id = "a", chord_key = "q" }, { id = "b" } }, { { "ctrl_", { "ctrl" } }, { "ctrl_shift_", { "ctrl", "shift" } } }
end


--- Projection and withdrawal of a published inventory.
local function keyboard_publication(helpers)
	local eq = helpers.assert_eq
	helpers.it("projects the contextual slot and every group and key", function()
		local keys, groups = source()
		local accessor = Keyboard.publish(keys, groups, "at_hash")
		eq(accessor(keys, groups, "at_hash"), { prefix = "keyboard__", slots = {
			at_hash = true, ctrl_a = true, ctrl_b = true, ctrl_shift_a = true, ctrl_shift_b = true } })
	end)

	helpers.it("withdraws when a source identity or a consumed field changes", function()
		local changes = {
			key_table = function(keys) keys[1] = { id = "a", chord_key = "q" } end,
			key_id = function(keys) keys[1].id = "c" end,
			chord_changed = function(keys) keys[1].chord_key = "w" end,
			chord_removed = function(keys) keys[1].chord_key = nil end,
			chord_added = function(keys) keys[2].chord_key = "w" end,
			key_added = function(keys) keys[3] = { id = "c" } end,
			key_removed = function(keys) keys[2] = nil end,
			key_order = function(keys) keys[1], keys[2] = keys[2], keys[1] end,
			key_invalid = function(keys) keys[1].id = "" end,
			group_table = function(_, groups) groups[1] = { "ctrl_", groups[1][2] } end,
			group_added = function(_, groups) groups[3] = { "alt_", { "alt" } } end,
			group_removed = function(_, groups) groups[2] = nil end,
			prefix = function(_, groups) groups[1][1] = "alt_" end,
			modifier_table = function(_, groups) groups[1][2] = { "ctrl" } end,
			modifier = function(_, groups) groups[1][2][1] = "alt" end,
			modifier_added = function(_, groups) groups[2][2][3] = "alt" end,
			modifier_removed = function(_, groups) groups[2][2][2] = nil end,
		}
		for label, change in pairs(changes) do
			local keys, groups = source()
			local accessor = Keyboard.publish(keys, groups, "at_hash")
			eq(accessor(keys, groups, "at_hash").slots.at_hash, true, label)
			change(keys, groups)
			eq(accessor(keys, groups, "at_hash"), nil, label)
		end
		local keys, groups = source()
		local other_keys, other_groups = source()
		local accessor = Keyboard.publish(keys, groups, "at_hash")
		eq(accessor(other_keys, groups, "at_hash"), nil)
		eq(accessor(keys, other_groups, "at_hash"), nil)
		eq(accessor({ keys[1], keys[2] }, groups, "at_hash"), nil, "another list of the same keys")
		eq(accessor(keys, { groups[1], groups[2] }, "at_hash"), nil, "another list of the same groups")
		eq(accessor(keys, groups, "at_star"), nil)
		keys[1].label = "unconsumed"
		eq(accessor(keys, groups, "at_hash").slots.ctrl_a, true, "an unconsumed field withdraws nothing")
	end)
end


--- Each malformed inventory and its reason.
local function keyboard_inventories(helpers)
	local refuses = Kit.asserter(helpers)
	helpers.it("refuses each malformed inventory with its reason", function()
		local prefix = "config_keyboard_publication: "
		local function case(message, change, label)
			local keys, groups = source()
			local contextual = "at_hash"
			local new_keys, new_groups, new_contextual = change(keys, groups)
			if new_contextual ~= nil then contextual = new_contextual end
			refuses(prefix .. message, function() Keyboard.publish(new_keys or keys, new_groups or groups, contextual) end, label)
		end
		case("invalid contextual owner", function() return nil, nil, 3 end, "numeric contextual")
		case("invalid contextual owner", function() return nil, nil, "" end, "blank contextual")
		case("invalid contextual owner", function() return nil, nil, "a__b" end, "qualified contextual")
		case("invalid contextual owner", function() return nil, nil, "__a" end, "leading separator")
		for label, inventory in pairs({
			scalar = "keys", empty = {}, inherited = setmetatable({ { id = "a" } }, {}), named = { a = { id = "a" } },
			zero = { [0] = { id = "a" } }, fraction = { [1.5] = { id = "a" } }, sparse = { { id = "a" }, [3] = { id = "b" } },
			headless = { [2] = { id = "a" } },
		}) do
			case("invalid native inventory", function() return inventory end, "keys " .. label)
			case("invalid native inventory", function() return nil, inventory end, "groups " .. label)
		end
		for label, key in pairs({
			scalar = "a", number = 5, leading = { id = "__a" }, inherited = setmetatable({ id = "c" }, {}), idless = {}, numbered = { id = 1 }, blank = { id = "" },
			qualified = { id = "a__b" }, twice = { id = "b" }, chord_blank = { id = "c", chord_key = "" },
			chord_number = { id = "c", chord_key = 1 }, chord_false = { id = "c", chord_key = false },
		}) do
			case("invalid native key", function(keys) keys[3] = key end, "key " .. label)
		end
		for label, group in pairs({
			scalar = "ctrl_", number = 5, inherited = setmetatable({ "alt_", { "alt" } }, {}), single = { "alt_" },
			triple = { "alt_", { "alt" }, "extra" }, numbered = { 1, { "alt" } }, unterminated = { "alt", { "alt" } },
			capital = { "Alt_", { "alt" } }, qualified = { "alt__", { "alt" } }, leading = { "__alt_", { "alt" } }, twice = { "ctrl_", { "alt" } },
		}) do
			case("invalid native modifier group", function(_, groups) groups[3] = group end, "group " .. label)
		end
		for label, modifiers in pairs({ number = { 1 }, blank = { "" }, twice = { "alt", "alt" } }) do
			case("invalid native modifier", function(_, groups) groups[3] = { "alt_", modifiers } end, "modifier " .. label)
		end
		case("invalid native inventory", function(_, groups) groups[3] = { "alt_", {} } end, "no modifier")
		local keys, groups = source()
		refuses("config_binding_identity: invalid native keyboard catalogue",
			function() Keyboard.publish(keys, groups, "ctrl_a") end, "a contextual slot colliding with a group slot")
	end)
end


--- Composed domains and the facade that vouches for them.
local function keyboard_composition(helpers)
	local eq = helpers.assert_eq
	local refuses = Kit.asserter(helpers)
	helpers.it("composes the logical and physical domains only when both are published", function()
		local logical = { prefix = "keyboard__", slots = { ctrl_a = true, at_hash = true } }
		local physical = { prefix = "keyboard__", slots = { physical_30 = true } }
		eq(Keyboard.compose(logical, physical),
			{ prefix = "keyboard__", slots = { ctrl_a = true, at_hash = true, physical_30 = true } })
		eq(Keyboard.compose(nil, physical), nil)
		eq(Keyboard.compose(logical, nil), nil)
		local message = "config_keyboard_publication: invalid native composition"
		for label, broken in pairs({
			scalar = "x", inherited = setmetatable({ prefix = "keyboard__", slots = { ctrl_a = true } }, {}),
			foreign = { prefix = "tap_key__", slots = { ctrl_a = true } }, slotless = { prefix = "keyboard__" },
			listed = { prefix = "keyboard__", slots = "ctrl_a" }, empty = { prefix = "keyboard__", slots = {} },
			inherited_slots = { prefix = "keyboard__", slots = setmetatable({ ctrl_a = true }, {}) },
			extra = { prefix = "keyboard__", slots = { ctrl_a = true }, private = true },
			numbered = { prefix = "keyboard__", slots = { true } }, blank = { prefix = "keyboard__", slots = { [""] = true } },
			truthy = { prefix = "keyboard__", slots = { ctrl_a = 1 } },
			physical = { prefix = "keyboard__", slots = { physical_30 = true } },
		}) do
			refuses(message, function() Keyboard.compose(broken, physical) end, "logical " .. label)
		end
		refuses(message, function() Keyboard.compose(logical, logical) end, "a logical slot in the physical domain")
		refuses(message, function() Keyboard.compose(logical, { prefix = "keyboard__", slots = { physica = true } }) end)
	end)

	helpers.it("answers for its native owner through the keyboard family", function()
		local owner = {}
		local function getter() return { from = "genuine" } end
		owner.published_binding_catalogue = getter
		with_loaded(NATIVE_KEYBOARD, owner, function()
			eq(Keyboard.owner_is_current(owner), false)
			eq(Keyboard.current(owner), nil)
			Keyboard.register(owner, getter)
			eq(Keyboard.owner_is_current(owner), true)
			eq(Keyboard.current(owner), { from = "genuine" })
			eq(Publication.owner_is_current("keyboard", NATIVE_KEYBOARD, owner), true)
			eq(Publication.owner_is_current("tap", NATIVE_KEYBOARD, owner), false)

			local captured = { module = Keyboard, compose = Keyboard.compose, owner_is_current = Keyboard.owner_is_current }
			with_loaded(FACADE, Keyboard, function()
				eq(Keyboard.facade_current(captured, owner), true)
				eq(Keyboard.facade_current(captured, {}), false, "another owner is not current")
			end)
		end)
	end)

	helpers.it("vouches for a facade only while its module and exports are the captured ones", function()
		local function facade()
			local module = { compose = function() end, owner_is_current = function(owner) return owner == "owner" end }
			return module, { module = module, compose = module.compose, owner_is_current = module.owner_is_current }
		end
		local function judge(change, loaded)
			local module, captured = facade()
			if change then change(module, captured) end
			local answer
			with_loaded(FACADE, loaded == nil and module or loaded, function()
				answer = Keyboard.facade_current(captured, "owner")
			end)
			return answer
		end
		eq(judge(), true)
		eq(judge(nil, {}), false, "another module is registered")
		eq(judge(function(module) setmetatable(module, {}) end), false)
		eq(judge(function(module) module.compose = function() end end), false)
		eq(judge(function(module) module.owner_is_current = function() return true end end), false)
		eq(judge(function(module, captured) module.compose, captured.compose = nil, nil end), false)
		eq(judge(function(module, captured) module.compose, captured.compose = "x", "x" end), false)
		eq(judge(function(module, captured) module.owner_is_current, captured.owner_is_current = nil, nil end), false)
		eq(judge(function(module, captured)
			local truthy = function() return 1 end
			module.owner_is_current, captured.owner_is_current = truthy, truthy
		end), false, "only a literal acknowledgement counts")
		eq(judge(function(module, captured)
			local refused = function() return false end
			module.owner_is_current, captured.owner_is_current = refused, refused
		end), false)
	end)
end


--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("keyboard catalogue publication (boundaries)", function()
		keyboard_publication(helpers)
		keyboard_inventories(helpers)
		keyboard_composition(helpers)
	end)
end
