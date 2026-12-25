--- _shared/tests/lua/hotstrings/studio_hotstrings_contract.lua

--- ==============================================================================
--- MODULE: Studio Hotstrings Contract
--- DESCRIPTION:
--- The macOS and Linux drivers replay the same read of the user's hotstrings
--- for Ergopti Studio (_shared/hotstrings/engine/studio_hotstrings.lua) through
--- their own ports module (hotstrings/engine/catalogue/studio_ports.lua): the
--- enabled catalogue sections the page asked about, the literal entries of the
--- enabled personal sections parsed by the shared TOML reader with their
--- resolved priority, the end characters with the magic key written ★, the
--- cascade bound, and a refusal for a malformed request or an unreadable file.
--- ==============================================================================

local M = {}

-- One personal file: a section on, a section off, and a template and an action
-- the Studio cannot type as fixed text.
local PERSONAL_TOML = table.concat({
	"[_meta]",
	"priority = 60",
	"sections_order = [\"mail\", \"-\", \"off\"]",
	"",
	"[_meta.sections.mail]",
	"priority = 70",
	"",
	"[[mail]]",
	"\"gm★\" = { output = \"gmail\", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }",
	"\"adr\" = { output = \"1 rue\", is_word = true, auto_expand = true, is_case_sensitive = true, "
		.. "final_result = true, is_case_sensitive_strict = true, priority = 90 }",
	"\"dt\" = { output = \"{date:YYYY}\", is_word = true, auto_expand = false, is_case_sensitive = false, "
		.. "final_result = false, template = true }",
	"\"sa\" = { action = \"select_all\", erase_trigger = false }",
	"",
	"[[off]]",
	"\"zz\" = { output = \"never\", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false }",
	"",
}, "\n")

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
--- @param read function read(sections, fakes) -> ok, answer_or_code, detail: the
---   driver's studio_ports.read over the fakes, which name the gate
---   (enabled["group.section"]), the personal files ({ group, path, text }), the
---   end characters (defs, enabled, consume) and the cascade bound.
--- @param parse_text function The shared TOML reader's parse_text.
function M.run(helpers, read, parse_text)
	local function fakes(overrides)
		local base = {
			enabled = { ["magic_key.base"] = true, ["rolls.hashtag_quote"] = false, ["personal.mail"] = true },
			personal = { { group = "personal", path = "/home/u/personal.toml", text = PERSONAL_TOML } },
			terminators = {
				defs = {
					{ key = "space", chars = { " " } },
					{ label = "-", type = "separator" },
					{ key = "star", chars = { "ù" } },
					{ key = "comma", chars = { "," } },
				},
				enabled = { space = true, star = true, comma = false },
				consume = { star = true },
			},
			cascade = 2,
			parse_text = parse_text,
		}
		for key, value in pairs(overrides or {}) do base[key] = value end
		return base
	end

	helpers.describe("Studio hotstrings read (studio-host-hotstrings)", function()
		helpers.it("answers the enabled sections, the literal personal entries, the end characters and the cascade", function()
			local ok, answer = read({ "magic_key.base", "rolls.hashtag_quote", "rolls.chevron_equal" }, fakes())
			helpers.assert_true(ok, tostring(answer))
			helpers.assert_eq(answer.sections, { "magic_key.base" })
			helpers.assert_eq(#answer.personal, 2, "the template, the action and the disabled section are left out")
			helpers.assert_eq(answer.personal[1], { trigger = "gm★", output = "gmail", is_word = true,
				auto_expand = false, is_case_sensitive = false, is_case_sensitive_strict = false,
				final_result = false, priority = 70 })
			helpers.assert_eq(answer.personal[2].priority, 90, "an entry's own priority wins")
			helpers.assert_true(answer.personal[2].is_case_sensitive_strict)
			helpers.assert_eq(answer.terminators, { { chars = { " " }, consume = false },
				{ chars = { "★" }, consume = true } })
			helpers.assert_eq(answer.cascade_max_arrows, 2)
		end)

		helpers.it("leaves out an entry turned off in the editor (studio-disabled-entry-2026-12-24)", function()
			local flags = "is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false"
			local text = table.concat({
				"[[mail]]",
				"\"a\" = { output = \"one\", " .. flags .. " }",
				"\"b\" = { output = \"two\", " .. flags .. ", enabled = false }",
				"\"c\" = { output = \"three\", " .. flags .. ", enabled = true }",
				"",
			}, "\n")
			local ok, answer = read({}, fakes({ personal = {
				{ group = "personal", path = "/home/u/personal.toml", text = text } } }))
			helpers.assert_true(ok, tostring(answer))
			local typed = {}
			for index, entry in ipairs(answer.personal) do typed[index] = entry.trigger end
			helpers.assert_eq(typed, { "a", "c" }, "no loader registers the entry, so the Studio does not type it")
		end)

		helpers.it("encodes every empty list as a JSON array", function()
			local Json = require("core.text.engine.json")
			local ok, answer = read({}, fakes({ personal = {} }))
			helpers.assert_true(ok, tostring(answer))
			helpers.assert_contains(Json.encode(answer), '"personal":[]')
			helpers.assert_contains(Json.encode(answer), '"sections":[]')
		end)

		helpers.it("refuses a malformed request and an unreadable personal file", function()
			local ok, code = read({ "Magic Key" }, fakes())
			helpers.assert_true(ok == false)
			helpers.assert_eq(code, "hotstrings_request_invalid")
			ok, code = read("magic_key.base", fakes())
			helpers.assert_eq(code, "hotstrings_request_invalid")
			ok, code = read({ "magic_key.base" }, fakes({ personal = {
				{ group = "personal", path = "/home/u/broken.toml", text = false } } }))
			helpers.assert_true(ok == false)
			helpers.assert_eq(code, "hotstrings_unreadable")
		end)
	end)
end

return M
