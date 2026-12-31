--- tests/unit/hotstrings/engine/matcher/instance/test_engine_log_lines.lua

--- ==============================================================================
--- MODULE: What the Hotstring Engine Logs (shared)
--- DESCRIPTION:
--- The lines a diagnostic report holds about a load, a match, a cascade and a
--- buffer edit: counts and reasons, never the typed text.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("hotstrings.engine.matcher")
local Drive = require("tests.support.hotstrings.matcher_drive")

local auto, ending = Drive.auto, Drive.ending

--- The engine's own lines while `body` runs, as "level text".
local function lines(body)
	local out = {}
	for _, line in ipairs(Drive.logged(body)) do
		if line.tag == "shared.hotstring_engine" then out[#out + 1] = line.level .. " " .. line.text end
	end
	return table.concat(out, "\n")
end

local function says(text, line)
	helpers.assert_contains(text, line)
end

helpers.describe("shared.matcher: the log of a catalogue load", function()
	helpers.it("pairs the start and the success with the counts", function()
		local text = lines(function() Drive.engine({ auto("a b", "x", { is_case_sensitive = true }) }) end)
		helpers.assert_eq(text,
			"start Loading mappings…\nsuccess Mappings loaded (1 mapping(s) → 3 entry(ies), 1 bucket(s)).")
	end)

	helpers.it("says why a catalogue is refused", function()
		local text = lines(function()
			helpers.assert_eq(Engine.new():load_mappings("rows"), false)
			helpers.assert_eq(Engine.new():load_mappings({ auto("a", "b", { personal_source = {} }) }), false)
		end)
		says(text, "error load_mappings(): expected table, got string.")
		says(text, "error load_mappings(): invalid personal-file descriptor — retaining the catalogue.")
	end)
end)

helpers.describe("shared.matcher: the log of the key path", function()
	helpers.it("counts what was typed and matched, and never quotes it", function()
		local owner = Drive.engine({ auto("qz", "secret") })
		local text = lines(function()
			Drive.type(owner, "qz")
			owner:reset()
			owner:restore("abc", true, false)
		end)
		helpers.assert_eq(text, table.concat({
			"debug on_char: buffer 1 codepoint(s).",
			"debug on_char: buffer 2 codepoint(s).",
			"debug Match: trigger of 2 char(s), backspaces=2 end_char=false.",
			"debug Expansion applied: buffer 6 codepoint(s).",
			"debug Buffer reset.",
			"debug Buffer restored: 3 codepoint(s).",
		}, "\n"))
	end)

	for reason, case in pairs({
		["an auto step would swallow the end character."] = { ending("ab", "c"), auto("c ", "d") },
		["a private mapping takes no part."] = { auto("ab", "c"), auto("c", "d", { is_private = true }) },
		["a mapping that presses a key takes no part."] =
			{ auto("ab", "c"), auto("c", "d", { has_key_tokens = true }) },
	}) do
		helpers.it("says a cascade stopped because " .. reason, function()
			local owner = Drive.engine(case)
			local text = lines(function()
				Drive.type(owner, "ab ", { cascade_max_arrows = 3 })
			end)
			says(text, "debug Cascade stopped: " .. reason)
		end)
	end

	helpers.it("logs no error for a plain expansion", function()
		local owner = Drive.engine({ auto("ab", "c") })
		local text = lines(function()
			Drive.type(owner, "ab")
			Drive.type(owner, "ab", { cascade_max_arrows = 1 })
		end)
		helpers.assert_nil(text:find("error", 1, true))
	end)
end)
