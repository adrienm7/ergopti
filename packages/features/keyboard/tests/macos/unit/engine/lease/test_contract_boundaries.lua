--- tests/unit/keyboard/engine/lease/test_contract_boundaries.lua

--- ==============================================================================
--- MODULE: Karabiner Lease Contract At Its Boundaries
--- DESCRIPTION:
--- A token, a variable name and a rule marker belong to the driver only when every
--- character is right. Each case here is one character or one operand away from an
--- accepted one, and each refusal gives its complete explanation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")
local Contract = require("keyboard.adapters.karabiner.lease_contract")

local TOKEN = "00112233445566778899aabbccddeeff"
-- The messages keep the name the application had when they were written.
local FORMER_NAME = Identifiers.macos_former.bundle:gsub("%.app$", "")
local MARKER = "[" .. FORMER_NAME .. " managed:"
local UUID = "00112233-4455-6677-8899-aabbccddeeff"

local function token_error(token)
	return "lease token must be exactly 32 lowercase hexadecimal characters, got " .. tostring(token)
end





-- =============================
-- =============================
-- ======= 1/ Host Token =======
-- =============================
-- =============================

helpers.describe("Karabiner lease contract: a token from the host", function()
	helpers.it("accepts both spellings in either case", function()
		for _, raw in ipairs({ TOKEN, TOKEN:upper(), UUID, UUID:upper() }) do
			helpers.assert_eq(table.pack(Contract.normalize_token(raw)), { TOKEN, n = 1 })
		end
	end)

	helpers.it("refuses a wrong character at every position of a UUID", function()
		for position = 1, #UUID do
			local wrong = UUID:sub(1, position - 1) .. "g" .. UUID:sub(position + 1)
			helpers.assert_eq({ Contract.normalize_token(wrong) }, { nil, token_error(wrong) })
		end
	end)

	helpers.it("refuses a hyphen in the place of a digit, and a digit in the place of a hyphen", function()
		for _, wrong in ipairs({
			"-0112233-4455-6677-8899-aabbccddeeff",
			"00112233-4455-6677-8899-aabbccddeef-",
			"0011223304455-6677-8899-aabbccddeeff",
			"------------------------------------",
			("g"):rep(32),
			("0"):rep(36),
		}) do
			helpers.assert_eq({ Contract.normalize_token(wrong) }, { nil, token_error(wrong) })
		end
	end)

	helpers.it("refuses another type or length", function()
		for _, wrong in ipairs({ 7, false, "", TOKEN .. "0", TOKEN:sub(2), UUID .. "0", UUID:sub(2) }) do
			helpers.assert_eq({ Contract.normalize_token(wrong) }, { nil, token_error(wrong) })
		end
		helpers.assert_eq({ Contract.normalize_token(nil) }, { nil, token_error(nil) })
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Variable Names =======
-- =================================
-- =================================

helpers.describe("Karabiner lease contract: names built and read", function()
	helpers.it("explains a token no name can carry", function()
		for _, build in ipairs({
			Contract.mode_variable_name, Contract.revoked_variable_name, Contract.variables,
			function(token) return Contract.runtime_variable_name("capsword", token) end,
		}) do
			helpers.assert_eq({ build("short") }, { nil, token_error("short") })
		end
	end)

	helpers.it("explains a logical name the driver does not own", function()
		for _, name in ipairs({ "personal", "", false }) do
			helpers.assert_eq({ Contract.runtime_variable_name(name, TOKEN) },
				{ nil, "runtime variable must be an " .. FORMER_NAME .. "-owned logical name" })
		end
	end)

	helpers.it("owns its fixed names and every held key", function()
		for _, name in ipairs({ "layer_active", "capsword", "nav_repeat_count", "ke_held_a", "ke_held_0", "ke_held__" }) do
			helpers.assert_eq(Contract.is_runtime_logical_name(name), true, name)
			helpers.assert_eq({ Contract.parse_runtime_variable_name("ergopti_" .. name .. "_" .. TOKEN) }, { name, TOKEN })
		end
		for _, name in ipairs({ "ke_held", "ke_held_", "xke_held_a", "ke_held_a-b", "ke_held_A", "capsword_", 7, false }) do
			helpers.assert_eq(Contract.is_runtime_logical_name(name), false, tostring(name))
		end
	end)

	helpers.it("reads nothing from a name that is one part away", function()
		for _, name in ipairs({
			7,
			"",
			"ergopti_" .. TOKEN,
			"ergopti__" .. TOKEN,
			"ergopti_personal_" .. TOKEN,
			"ergopti_capsword-" .. TOKEN,
			"ergopti_capsword_" .. TOKEN:upper(),
			"ergopti_capsword_" .. TOKEN:sub(2),
			"another_capsword_" .. TOKEN,
			"xxxxxxxxcapsword_" .. TOKEN,
		}) do
			helpers.assert_eq(table.pack(Contract.parse_runtime_variable_name(name)), { nil, n = 1 }, tostring(name))
			helpers.assert_eq(Contract.is_runtime_variable_name(name), false)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Reserved Namespace =======
-- =====================================
-- =====================================

helpers.describe("Karabiner lease contract: the reserved namespace", function()
	helpers.it("reserves each prefix, whatever follows it", function()
		for _, name in ipairs({
			"ergopti_layer_active_", "ergopti_capsword_x", "ergopti_nav_repeat_count_7", "ergopti_ke_held_", "ergopti_ke_held_A",
		}) do
			helpers.assert_eq(Contract.is_runtime_variable_namespace_name(name), true, name)
			helpers.assert_eq(Contract.is_managed_variable_name(name), true, name)
		end
		for _, name in ipairs({ "ergopti_mode_", "ergopti_revoked_x", "ergopti_lease_", "ergopti_pause_x" }) do
			helpers.assert_eq(Contract.is_runtime_variable_namespace_name(name), false, name)
			helpers.assert_eq(Contract.is_managed_variable_name(name), true, name)
		end
	end)

	helpers.it("leaves a personal name alone", function()
		for _, name in ipairs({
			"", "capsword", "ergopti_capsword", "ergopti_ke_held", "ergopti_mode", "ergopti_revoked", "ergopti_lease",
			"ergopti_pause", "xergopti_capsword_1", "ergopti_mine", 7, false,
		}) do
			helpers.assert_eq(Contract.is_runtime_variable_namespace_name(name), false, tostring(name))
			helpers.assert_eq(Contract.is_managed_variable_name(name), false, tostring(name))
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 4/ Rule Marker =======
-- ==============================
-- ==============================

helpers.describe("Karabiner lease contract: the marker of a managed rule", function()
	helpers.it("reads back the token and the mode it wrote", function()
		for _, mode in ipairs({ "normal", "pause" }) do
			local prefix = Contract.managed_description_prefix(TOKEN, mode)
			helpers.assert_eq(prefix, MARKER .. TOKEN .. ":" .. mode .. "] ")
			helpers.assert_eq({ Contract.parse_managed_description(prefix .. "Tab" ) }, { TOKEN, mode })
		end
	end)

	helpers.it("never claims a rule of the user", function()
		for _, description in ipairs({
			7,
			"My rule",
			" " .. MARKER .. TOKEN .. ":normal] Tab",
			MARKER .. TOKEN .. ":normal]Tab",
			MARKER .. TOKEN .. ":other] Tab",
			MARKER .. TOKEN:sub(2) .. ":normal] Tab",
			MARKER .. TOKEN .. "0:pause] Tab",
		}) do
			helpers.assert_eq(table.pack(Contract.parse_managed_description(description)), { nil, n = 1 },
				tostring(description))
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 5/ Stop Supersession =======
-- ====================================
-- ====================================

helpers.describe("Karabiner lease contract: a reason given by a stop", function()
	helpers.it("knows the two reasons of an accepted stop and no other", function()
		helpers.assert_eq(Contract.is_superseded_by_stop("stopped-before-ready"), true)
		helpers.assert_eq(Contract.is_superseded_by_stop("lease-stopping"), true)
		for _, reason in ipairs({ "", "worker-exit", false }) do
			helpers.assert_eq(Contract.is_superseded_by_stop(reason), false)
		end
		helpers.assert_eq(Contract.is_superseded_by_stop(nil), false)
	end)
end)
