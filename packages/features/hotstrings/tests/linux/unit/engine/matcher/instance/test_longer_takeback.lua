--- tests/unit/hotstrings/engine/matcher/instance/test_longer_takeback.lua

--- ==============================================================================
--- MODULE: Taking a Shorter Hotstring's Text Back (shared)
--- DESCRIPTION:
--- A longer hotstring typed over one that already wrote: what it erases and
--- leaves, through other expansions, long chains, a full buffer and abandoned
--- attempts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Drive = require("tests.support.hotstrings.matcher_drive")

local auto, ending = Drive.auto, Drive.ending

--- The last key's edit and the line it leaves.
local function after(catalogue, text, options)
	local owner = Drive.engine(catalogue)
	local last = Drive.type(owner, text, options)
	return last, owner:current_buffer(), owner
end

local function edit(result)
	return result and (result.backspace_count .. ":" .. result.replacement) or "nothing"
end

helpers.describe("shared.matcher: each longer hotstring takes the last one back", function()
	helpers.it("erases what the screen shows at every level", function()
		local catalogue = { auto("ab", "XXXXX"), auto("abc", "Y"), auto("abcd", "Z") }
		local third, line = after(catalogue, "q abcd")
		helpers.assert_eq(edit(third), "2:Z")
		helpers.assert_eq(line, "q Z")
	end)

	helpers.it("counts what another hotstring wrote in between", function()
		local catalogue = { auto("ab", "XY"), auto("abcd", "LONG"), auto("Yc", "Z") }
		local last, line = after(catalogue, "abcd")
		helpers.assert_eq(edit(last), "3:LONG")
		helpers.assert_eq(line, "LONG")
	end)

	helpers.it("counts one that reached back before the shorter one", function()
		local catalogue = { auto("ab", "xy"), auto("abcd", "LONG"), auto("qxyc", "Z") }
		local last, line = after(catalogue, "qabcd")
		helpers.assert_eq(edit(last), "2:qLONG")
		helpers.assert_eq(line, "qLONG")
	end)

	helpers.it("still knows what was rewritten after a later, shorter edit", function()
		local catalogue = { auto("ab", "xy"), auto("abcde", "LONG"), auto("qxyc", "Z"), auto("d", "W") }
		local last, line = after(catalogue, "qabcde")
		helpers.assert_eq(edit(last), "3:qLONG")
		helpers.assert_eq(line, "qLONG")
	end)

	helpers.it("counts each key typed by hand once", function()
		local _, _, owner = after({ auto("ab", "X"), auto("abcd", "L") }, "abc")
		helpers.assert_eq(owner:hand_typed(), 3)
	end)

	helpers.it("stops at a longer one that cannot be taken back", function()
		local catalogue = { auto("ab", "X"), auto("abc", "", { action = "open" }), auto("abcd", "Y") }
		local last = after(catalogue, "abcd")
		helpers.assert_nil(last)
	end)

	helpers.it("counts an end-character one that kept its space", function()
		local catalogue = { auto("ab", "xy"), auto("abc de", "LONG"), ending("qxyc", "Z") }
		local last, line = after(catalogue, "qabc de")
		helpers.assert_eq(edit(last), "4:qLONG")
		helpers.assert_eq(line, "qLONG")
	end)

	helpers.it("keeps the word start it had when a long text had pushed it out", function()
		local catalogue = { auto("ab", string.rep("x", 300)), auto("abc", "L") }
		local _, line, owner = after(catalogue, "abc")
		helpers.assert_eq(line, "L")
		helpers.assert_eq(owner:buffer_starts_at_word_boundary(), true)
	end)
end)

helpers.describe("shared.matcher: a longer hotstring reaching before what was written", function()
	local function chain(longer)
		return { auto("ab", "c"), auto("q c", "zz"), longer }
	end
	local options = { cascade_max_arrows = 2 }

	helpers.it("types the older characters back with its own text", function()
		local last, line = after(chain(auto("abx", "L")), "q abx", options)
		helpers.assert_eq(edit(last), "3:q L")
		helpers.assert_eq(last.typed_trigger, "q abx")
		helpers.assert_eq(line, "q L")
	end)

	helpers.it("gives up when its effect cannot keep them", function()
		local last, line = after(chain(auto("abx", "", { action = "open" })), "q abx", options)
		helpers.assert_nil(last)
		helpers.assert_eq(line, "zzx")
	end)

	helpers.it("lets an action fire when nothing older has to be typed back", function()
		local catalogue = { auto("ab", "XY"), auto("abc", "", { action = "open" }) }
		local last = after(catalogue, "abc")
		helpers.assert_eq(last.action, "open")
		helpers.assert_eq(last.backspace_count, 3)
	end)
end)

helpers.describe("shared.matcher: a longer hotstring that is abandoned", function()
	local catalogue = { auto("ab", "X"), auto("abc", "Y") }

	helpers.it("does not stop the next one", function()
		local _, line = after(catalogue, "abzabc")
		helpers.assert_eq(line, "XzY")
	end)

	helpers.it("is given up once its letters no longer fit the buffer", function()
		local owner = Drive.engine(catalogue)
		Drive.type(owner, string.rep("m", 254) .. "abc")
		helpers.assert_eq(owner:current_buffer():sub(-3), "mXc")
		owner:apply_expansion({ backspace_count = 200, replacement = "" })
		Drive.type(owner, "abc")
		helpers.assert_eq(owner:current_buffer():sub(-3), "mmY")
	end)
end)
