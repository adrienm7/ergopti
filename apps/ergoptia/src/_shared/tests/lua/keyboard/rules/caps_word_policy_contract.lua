--- _shared/tests/lua/keyboard/rules/caps_word_policy_contract.lua

--- ==============================================================================
--- MODULE: CapsWord Auto-Off Refusals Contract
--- DESCRIPTION:
--- What keyboard/engine/caps_word_auto_off refuses and why, the kind each
--- catalogue action belongs to, and that it loads where Lua has no utf8 library.
--- The verdicts of valid settings are the shared corpus's.
--- ==============================================================================

local M = {}

local refused = require("tests.lua.keyboard.rules.refusal")

local PREFIX = "keyboard.engine.caps_word_auto_off: "
local POINTERS = { "click" }

local function values()
	return { idle_timeout_seconds = 0, terminators = {}, pointer = { click = true },
		key_kinds = { navigation = true, shortcut = true, tap_action = true, other_key = true, deletion = true } }
end

local function compiled(Policy, only)
	local settings = values()
	if only then
		for kind in pairs(settings.key_kinds) do settings.key_kinds[kind] = kind == only end
	end
	return assert(Policy.compile(settings, POINTERS))
end

local function register_compile(helpers, Policy)
	helpers.it("gives the reason it refuses settings", function()
		for _, case in ipairs({
			{ "invalid_settings", function() return nil end },
			{ "invalid_idle_timeout", function(v) v.idle_timeout_seconds = -1; return v end },
			{ "invalid_terminators", function(v) v.terminators = "space"; return v end },
			{ "invalid_terminators", function(v) v.terminators = { extra = true }; return v end },
			{ "invalid_pointer", function(v) v.pointer = "click"; return v end },
			{ "invalid_pointer", function(v) v.pointer = true; return v end },
			{ "invalid_pointer", function(v) v.pointer = {}; return v end },
			{ "unknown_pointer_kind", function(v) v.pointer.scroll = true; return v end },
			{ "invalid_key_kinds", function(v) v.key_kinds = "all"; return v end },
			{ "unknown_key_kind", function(v) v.key_kinds.other = true; return v end },
		}) do
			local policy, reason = Policy.compile(case[2](values()), POINTERS)
			helpers.assert_nil(policy, case[1])
			helpers.assert_eq(reason, case[1])
		end
		for _, kinds in ipairs({ "click", {}, { "" }, { 3 }, { "click", "click" } }) do
			local policy, reason = Policy.compile(values(), kinds)
			helpers.assert_nil(policy)
			helpers.assert_eq(reason, "invalid_pointer_kinds")
		end
	end)
end

local function register_kinds(helpers, Policy)
	helpers.it("files every navigation and deletion action under its own box", function()
		local by_kind = {
			navigation = { "arrow_up", "arrow_down", "arrow_left", "arrow_right", "home", "end", "page_up", "page_down" },
			deletion = { "backspace", "ctrl_backspace", "opt_backspace", "cmd_backspace",
				"delete", "ctrl_delete", "opt_delete_fwd", "cmd_delete_fwd", "delete_line_end" },
			other_key = { "escape" },
			tap_action = { "copy" },
		}
		for kind, actions in pairs(by_kind) do
			local policy = compiled(Policy, kind)
			for _, action in ipairs(actions) do
				helpers.assert_eq(Policy.ends_on_action(policy, action), true, action .. " is " .. kind)
			end
		end
		helpers.assert_eq(Policy.ends_on_command(compiled(Policy, "tap_action")), true)
		helpers.assert_eq(Policy.ends_on_command(compiled(Policy, "other_key")), false)
		helpers.assert_eq(Policy.is_deletion_key("delete"), true)
		helpers.assert_eq(Policy.is_deletion_key("home"), false)
	end)
end

local function register_refusals(helpers, Policy)
	helpers.it("asks every question of a compiled policy only", function()
		local questions = { "ends_on_text", "ends_on_key", "ends_on_chord", "ends_on_keystroke", "ends_on_action",
			"ends_on_command", "ends_on_pointer", "idle_delay_ms", "idle_expired" }
		local partial = { "keys", "chars", "pointer", "key_kinds" }
		for _, name in ipairs(questions) do
			refused(helpers, function() Policy[name](nil) end, PREFIX .. "a compiled policy is required", true)
			for _, missing in ipairs(partial) do
				local policy = compiled(Policy)
				policy[missing] = nil
				refused(helpers, function() Policy[name](policy) end, PREFIX .. "a compiled policy is required")
			end
		end
	end)

	helpers.it("names the input it cannot judge and blames its caller", function()
		local policy = compiled(Policy)
		for _, case in ipairs({
			{ "unknown delimiter key nope", function() Policy.ends_on_key(policy, "nope") end },
			{ "the held modifiers are required", function() Policy.ends_on_chord(policy, "ctrl") end },
			{ "unknown modifier hyper", function() Policy.ends_on_chord(policy, { hyper = true }) end },
			{ "a named key is required", function() Policy.ends_on_keystroke(policy, "", {}) end },
			{ "a named key is required", function() Policy.ends_on_keystroke(policy, 3, {}) end },
			{ "a catalogue action is required", function() Policy.ends_on_action(policy, "") end },
			{ "a catalogue action is required", function() Policy.ends_on_action(policy, nil) end },
			{ "a contact watch needs its clock and its delay", function() Policy.new_contact_watch("now", 0) end },
			{ "a contact watch needs its clock and its delay", function() Policy.new_contact_watch(0, nil) end },
			{ "a contact watch needs its clock and its delay", function() Policy.new_contact_watch(0, -1) end },
			{ "undeclared pointer kind scroll", function() Policy.ends_on_pointer(policy, "scroll") end },
			{ "idle_expired needs two clock readings", function() Policy.idle_expired(policy, nil, 1) end },
			{ "idle_expired needs two clock readings", function() Policy.idle_expired(policy, 1, "1") end },
		}) do
			refused(helpers, case[2], PREFIX .. case[1], true)
		end
		helpers.assert_eq(Policy.new_contact_watch(0, 0).observe("pad", { { id = 1 } }, 0), true, "no resting delay")
		helpers.assert_eq(Policy.ends_on_text(policy, ""), false)
		helpers.assert_eq(Policy.ends_on_text(policy, 5), false)
	end)
end

local function register_loading(helpers)
	helpers.it("loads and reads characters where Lua has no utf8 library", function()
		local name = "keyboard.engine.caps_word_auto_off"
		local loaded, library = package.loaded[name], rawget(_G, "utf8")
		package.loaded[name], _G.utf8 = nil, nil
		local ok, err = pcall(function()
			local Policy = require(name)
			local settings = values()
			settings.terminators = { "space" }
			helpers.assert_eq(Policy.ends_on_text(Policy.compile(settings, POINTERS), "é "), true)
		end)
		package.loaded[name], _G.utf8 = loaded, library
		if not ok then error(err, 0) end
	end)
end

--- Registers the policy checks.
--- @param helpers table The driver's describe/it/assertion functions.
function M.register(helpers)
	local Policy = require("keyboard.engine.caps_word_auto_off")
	helpers.describe("CapsWord auto-off refusals (shared-caps-word-refusals)", function()
		register_compile(helpers, Policy)
		register_kinds(helpers, Policy)
		register_refusals(helpers, Policy)
		register_loading(helpers)
	end)
end

return M
