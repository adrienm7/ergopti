--- common/tests/lua/hotstrings/matcher/automatic_space_contract.lua

--- ==============================================================================
--- MODULE: Automatic Space Contract (shared)
--- DESCRIPTION:
--- Replays the shared cases of the space after the magic key through a Lua
--- driver's real key path (automatic_space.cases.json). The phone keyboard and
--- the Windows driver (test_magic_key_space_vectors.ahk) replay the same file.
---
--- FEATURES & RATIONALE:
--- 1. The driver gives a world: it types keys and answers what the application
---    shows before the cursor. This module keeps what is after the cursor.
--- 2. A case a computer cannot decide is left out by its reason, never silently:
---    the count below fails when the reasons stop covering what they name.
--- ==============================================================================

local CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*"
local CURSOR = "‸"

-- The fields a computer cannot tell from another one.
local UNKNOWN_FIELDS = { address = true, site = true }
-- The text after the cursor, which no driver reads, when the rule depends on it.
local FOLLOWED = "^[ ,!)]"

--- Why a computer cannot replay a case, or nil.
--- @param case table
--- @return string|nil reason
local function left_out(case)
	if case.source == "suggestion" then return "suggestion" end
	if UNKNOWN_FIELDS[case.field] then return "field" end
	if case.after:find(FOLLOWED) then return "after" end
	return nil
end

--- @param helpers table Driver test helpers.
--- @param json table Shared JSON codec.
--- @param shared_root string Absolute shared source directory.
--- @param with_world function (options, body): runs body(world) in a fresh world.
---   options { enabled, language, field, trigger, replacement (nil: ★ repeats a letter) };
---   world { type(char), space(), enter(), backspace(), left(), right() }, each
---   answering the text before the cursor.
return function(helpers, json, shared_root, with_world)
	local handle = assert(io.open(shared_root .. "/tests/corpus/hotstrings/automatic_space.cases.json", "rb"))
	local corpus = json.decode(handle:read("*a"))
	handle:close()

	local reasons = { suggestion = 0, field = 0, after = 0 }
	helpers.describe("the space after the magic key: the shared cases", function()
		for _, vector in ipairs(corpus.vectors) do
			local case = {}
			for name, value in pairs(corpus.defaults) do case[name] = value end
			for name, value in pairs(vector) do case[name] = value end
			-- A null `written` decodes to an absent member: no hotstring matches.
			if vector.name:find("repeats a letter", 1, true) then case.written = nil end
			local reason = left_out(case)
			if reason then
				reasons[reason] = reasons[reason] + 1
			else
				helpers.it("(automatic-space) " .. case.name, function()
					with_world({ enabled = case.enabled, language = case.language, field = case.field,
						trigger = case.typed .. "★", replacement = case.written }, function(world)
						local after = case.after
						for char in (case.before .. case.typed):gmatch(CODEPOINT) do world.type(char) end
						for _, step in ipairs(case.steps) do
							local key, shown = step[1], nil
							if key == "left" then
								local before = world.text()
								after = before:match(CODEPOINT .. "$") .. after
								shown = world.left()
							elseif key == "right" then
								local moved = after:match("^" .. CODEPOINT)
								after = after:sub(#moved + 1)
								shown = world.right(moved)
							elseif key == "space" or key == "enter" or key == "backspace" then
								shown = world[key]()
							else
								shown = world.type(key)
							end
							helpers.assert_eq(shown .. CURSOR .. after, step[2], case.name .. ", " .. key)
						end
					end)
				end)
			end
		end
		helpers.it("(automatic-space) every reason to leave a case out still has one", function()
			for reason, count in pairs(reasons) do helpers.assert_true(count > 0, reason .. " leaves nothing out") end
		end)
	end)
end
