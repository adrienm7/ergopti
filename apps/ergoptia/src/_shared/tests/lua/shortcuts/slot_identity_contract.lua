--- _shared/tests/lua/shortcuts/slot_identity_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Slot Identity Contract
--- DESCRIPTION:
--- What the neutral slot roles and the physical-key slots answer when an id, a
--- driver, a modifier set or a registry is refused: the reason a menu shows,
--- not only the refusal. Registered by both Lua drivers.
--- ==============================================================================

local M = {}

--- The message raised by fn, or a failure when it does not raise.
local function raised(helpers, fn)
	local ok, message = pcall(fn)
	helpers.assert_true(not ok, "the call raises")
	return tostring(message)
end

--- A small physical-key registry with one key of each sort the model meets.
local function registry()
	return {
		schema_version = 1,
		forms = { "ansi", "iso" },
		keys = {
			KeyJ = { kind = "key", group = "letters", hs = 38, evdev = 36, ahk = "SC024" },
			ShiftLeft = { kind = "key", group = "modifiers", hs = 56 },
			WheelUp = { kind = "wheel" },
		},
	}
end

local function register_roles(helpers)
	local Roles = require("shortcuts.engine.slot_roles")

	helpers.describe("neutral slot refusals (shared contract)", function()
		local refusals = {
			{ 12, "not a string" },
			{ "", "not a string" },
			{ "_primary_g", "empty token" },
			{ "primary_g_", "empty token" },
			{ "primary__g", "empty token" },
			{ "hyper_g", "unknown role hyper" },
			{ "shift_primary_g", "role out of order or repeated: primary" },
			{ "primary_primary_g", "role out of order or repeated: primary" },
			{ "primary_shift", "no key after the roles" },
			{ "g", "no modifier: a bare key is never a shortcut slot" },
		}
		for _, case in ipairs(refusals) do
			helpers.it("(slot-identity) says why " .. tostring(case[1]) .. " is no slot", function()
				local parsed, reason = Roles.parse(case[1])
				helpers.assert_nil(parsed)
				helpers.assert_eq(reason, case[2])
			end)
		end

		helpers.it("(slot-identity) builds an id only from a whole key and ordered roles", function()
			helpers.assert_eq(Roles.id({ "primary", "shift" }, "g"), "primary_shift_g")
			for _, key in ipairs({ "", "a_b", 3 }) do
				local id, reason = Roles.id({ "primary" }, key)
				helpers.assert_nil(id)
				helpers.assert_eq(reason, "invalid key")
			end
			local id, reason = Roles.id({ "shift", "primary" }, "g")
			helpers.assert_nil(id)
			helpers.assert_eq(reason, "role out of order or repeated: primary")
		end)

		helpers.it("(slot-identity) lists the roles, and the keys a driver adds", function()
			helpers.assert_eq(Roles.roles(), { "primary", "secondary", "alt", "meta", "shift" })
			helpers.assert_eq(Roles.extra_keys("macos"), {
				{ id = "quote", label = "'", chord_key = "'" },
				{ id = "capslock", label = "Caps Lock", chord_key = "capslock" },
			})
			helpers.assert_eq(Roles.extra_keys("linux"), {})
		end)

		helpers.it("(slot-identity) orders a chord's modifiers whatever order they arrive in", function()
			helpers.assert_eq(Roles.from_native("linux", { "shift", "alt", "ctrl" }, "g"), "primary_alt_shift_g")
			helpers.assert_eq(Roles.from_native("linux", { "shift", "super" }, "g"), "meta_shift_g")
		end)

		helpers.it("(slot-identity) a driver learns why a slot is refused", function()
			local native, reason = Roles.native("linux", "g")
			helpers.assert_nil(native)
			helpers.assert_eq(reason, "no modifier: a bare key is never a shortcut slot")
			local id
			id, reason = Roles.id({ "primary" }, "_a")
			helpers.assert_nil(id)
			helpers.assert_eq(reason, "invalid key")
		end)

		helpers.it("(slot-identity) refuses a generated family its driver cannot honor", function()
			local families = require("shortcuts.engine.slot_roles_data").families
			families[#families + 1] = { driver = "linux", prefix = "secondary_", roles = { "secondary" } }
			local ok, message = pcall(Roles.families, "linux")
			families[#families] = nil
			helpers.assert_true(not ok)
			helpers.assert_contains(tostring(message), "family names a role absent on linux")
		end)

	end)
end

local function register_role_queries(helpers)
	local Roles = require("shortcuts.engine.slot_roles")

	helpers.describe("neutral slot queries (shared contract)", function()
		helpers.it("(slot-identity) a chord of a driver names one slot or says why not", function()
			local families = Roles.families("linux")
			local native = families[1].native[1]
			local slot, reason = Roles.from_native("linux", { native, native }, "g")
			helpers.assert_nil(slot)
			helpers.assert_eq(reason, "repeated modifier " .. native)
			slot, reason = Roles.from_native("linux", { "hyper" }, "g")
			helpers.assert_nil(slot)
			helpers.assert_eq(reason, "unknown modifier hyper")
		end)

		helpers.it("(slot-identity) every query refuses a driver the table does not describe", function()
			for name, query in pairs({
				native = function() return Roles.native("beos", "primary_g") end,
				from_native = function() return Roles.from_native("beos", {}, "g") end,
				families = function() return Roles.families("beos") end,
				extra_keys = function() return Roles.extra_keys("beos") end,
				family_modifiers = function() return Roles.family_modifiers("beos", "primary_") end,
			}) do
				helpers.assert_contains(raised(helpers, query), "unknown driver beos", name)
			end
		end)

		helpers.it("(slot-identity) reads the modifiers of one family and refuses another", function()
			for _, family in ipairs(Roles.families("linux")) do
				helpers.assert_eq(Roles.family_modifiers("linux", family.prefix), family.native)
			end
			local absent = function() Roles.family_modifiers("linux", "hyper_") end
			local message = raised(helpers, absent)
			helpers.assert_contains(message, "slot roles: linux has no family hyper_")
			helpers.assert_contains(message, ":" .. debug.getinfo(absent, "S").linedefined .. ":")
		end)
	end)
end

local function register_physical_reasons(helpers)
	local Slots = require("shortcuts.engine.physical_slots")

	helpers.describe("physical slot refusals (shared contract)", function()
		helpers.it("(slot-identity) names the reason a stored slot is refused", function()
			local owner = Slots.new(registry())
			for slot, expected in pairs({
				cmd_j = "outside_namespace",
				physical_none_KeyZ = "invalid_physical_key",
				physical_shift_ctrl_KeyJ = "noncanonical_slot",
				physical_ctrl_ctrl_KeyJ = "invalid_modifiers",
				physical_hyper_KeyJ = "invalid_modifiers",
			}) do
				local parsed, reason = owner.parse(slot)
				helpers.assert_nil(parsed, slot)
				helpers.assert_eq(reason, expected, slot)
			end
		end)

		helpers.it("(slot-identity) refuses a modifier list with a hole, and foreign event modifiers", function()
			local owner = Slots.new(registry())
			local slot, reason = owner.encode("KeyJ", { "ctrl", nil, "alt" })
			helpers.assert_nil(slot)
			helpers.assert_eq(reason, "invalid_modifiers")
			slot, reason = owner.match({ physical = true, code = "KeyJ", mods = { altgr = true } })
			helpers.assert_nil(slot)
			helpers.assert_eq(reason, "invalid_modifiers")
			-- A constructor keeps the length past the hole, on LuaJIT as on PUC Lua.
			helpers.assert_nil(owner.encode("KeyJ", { "ctrl", nil, "alt", "shift" }))
			-- A hole balanced by a foreign index keeps the count right.
			for index, holed in ipairs({
				{ "ctrl", nil, "alt", "shift", [0] = "super" },
				{ "ctrl", nil, "alt", "shift", [1.5] = "super" },
				{ "ctrl", nil, "alt", "shift", [9] = "super" },
			}) do
				helpers.assert_nil(owner.encode("KeyJ", holed), "foreign index " .. index)
			end
			helpers.assert_nil(owner.encode("KeyJ", { "meta" }))
			slot, reason = owner.match({ physical = true, code = "KeyJ", mods = { ctrl = "yes" } })
			helpers.assert_nil(slot)
			helpers.assert_eq(reason, "invalid_modifiers")
		end)

		helpers.it("(slot-identity) says why a native identity is not answered", function()
			local owner = Slots.new(registry())
			local value, reason = owner.stable_native_code("physical_none_KeyJ", "logical")
			helpers.assert_nil(value)
			helpers.assert_eq(reason, "invalid_native_field")
			value, reason = owner.code_for(nil, "hs")
			helpers.assert_nil(value)
			helpers.assert_eq(reason, "native_key_unavailable")
			value, reason = owner.code_for(99, "hs")
			helpers.assert_nil(value)
			helpers.assert_eq(reason, "native_key_unavailable")
			value, reason = owner.code_for(38, "hs")
			helpers.assert_eq(value, "KeyJ")
			helpers.assert_nil(reason, "a resolved key carries no refusal")
		end)

		helpers.it("(slot-identity) never offers a modifier key or a wheel as a slot", function()
			local owner = Slots.new(registry())
			helpers.assert_eq(owner.candidates("hs"), { "KeyJ" })
			helpers.assert_nil(owner.encode("ShiftLeft"))
		end)

	end)
end

local function register_physical_owner(helpers)
	local Slots = require("shortcuts.engine.physical_slots")

	helpers.describe("physical slot owner (shared contract)", function()
		helpers.it("(slot-identity) a broken registry raises with what is wrong in it", function()
			local record = "physical-key registry record is invalid"
			local form = "physical-key registry form is invalid"
			local dense = "physical-key registry forms must be a dense array"
			local native = "physical-key native identity is invalid"
			local cases = {
				{ "require the canonical physical-key registry", function(r) r.schema_version = 2 end },
				{ form, function(r) r.forms = { "ansi", "Iso" } end },
				{ dense, function(r) r.forms = {} end },
				{ record, function(r) r.keys["Bad Code"] = { kind = "key", group = "letters" } end },
				{ record, function(r) r.keys.KeyJ.kind = "logical" end },
				{ "physical-key geometry is invalid", function(r) r.keys.KeyJ.geometry = 1 end },
				{ "physical-key group is invalid", function(r) r.keys.KeyJ.group = "" end },
				{ "physical-key group is invalid", function(r) r.keys.KeyJ.group = 4 end },
				{ native, function(r) r.keys.KeyJ.ahk = "" end },
				{ "physical-key macOS identity override is invalid",
					function(r) r.keys.KeyJ.macos_iso = { hs = "grave" } end },
				{ "physical-key registry has no shortcut keys", function(r) r.keys.KeyJ = nil end },
			}
			for index, case in ipairs(cases) do
				local bad = registry()
				case[2](bad)
				helpers.assert_contains(raised(helpers, function() Slots.new(bad) end), case[1], "case " .. index)
			end
			local single = registry()
			single.forms = { "ansi" }
			helpers.assert_eq(Slots.new(single).candidates("hs"), { "KeyJ" })
		end)

		helpers.it("(slot-identity) every lookup passes on why it refused", function()
			local owner = Slots.new(registry())
			local function refused(expected, value, reason)
				helpers.assert_nil(value)
				helpers.assert_eq(reason, expected)
			end
			refused("invalid_physical_key", owner.encode("KeyZ"))
			refused("physical_evidence_required", owner.match({ code = "KeyJ", mods = {} }))
			refused("outside_namespace", owner.native_code("cmd_j", "hs"))
			refused("outside_namespace", owner.stable_native_code("cmd_j", "hs"))
			refused("invalid_native_field", owner.candidates("logical"))
			refused("invalid_keyboard_form", owner.candidates("hs", "jis"))
			refused("invalid_native_field", owner.code_for(38, "logical"))
			refused("native_key_unavailable", owner.code_for(nil, "logical"))
		end)

	end)
end

local function register_physical_publication(helpers)
	local Slots = require("shortcuts.engine.physical_slots")

	helpers.describe("physical slot publication (shared contract)", function()
		helpers.it("(slot-identity) publishes its keys only while the owner is untouched", function()
			local owner, publication = Slots.new(registry())
			local catalogue = publication(owner)
			helpers.assert_eq(catalogue.prefix, "keyboard__")
			helpers.assert_eq(catalogue.slots.physical_none_KeyJ, true)
			helpers.assert_eq(catalogue.slots.physical_ctrl_alt_shift_super_KeyJ, true)

			local copy = {}
			for name, method in pairs(owner) do copy[name] = method end
			helpers.assert_nil(publication(copy), "a copy is not the owner")
			setmetatable(owner, {})
			helpers.assert_nil(publication(owner), "a dressed owner")
			setmetatable(owner, nil)
			setmetatable(Slots, {})
			local dressed = publication(owner)
			setmetatable(Slots, nil)
			helpers.assert_nil(dressed, "a dressed module")
			for _, target in ipairs({ { owner, "parse" }, { Slots, "new" }, { Slots, "modifiers" } }) do
				local saved = target[1][target[2]]
				target[1][target[2]] = function() end
				local answer = publication(owner)
				target[1][target[2]] = saved
				helpers.assert_nil(answer, "a replaced " .. target[2])
			end
			local saved = package.loaded["shortcuts.engine.physical_slots"]
			package.loaded["shortcuts.engine.physical_slots"] = {}
			local answer = publication(owner)
			package.loaded["shortcuts.engine.physical_slots"] = saved
			helpers.assert_nil(answer, "a replaced module")
			helpers.assert_true(publication(owner) ~= nil, "restored, it publishes again")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	register_roles(helpers)
	register_role_queries(helpers)
	register_physical_reasons(helpers)
	register_physical_owner(helpers)
	register_physical_publication(helpers)
end

return M
