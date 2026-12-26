--- tests/unit/hotstrings/engine/dynamic/user_code/test_menu_publication.lua

--- ==============================================================================
--- MODULE: Programmable Menu Publication
--- DESCRIPTION:
--- A menu change is kept only when both the runtime adoption and the durable
--- save are acknowledged; otherwise the snapshot is restored, or retained.
--- ==============================================================================

local helpers = require("tests.helpers")
local Publication = require("hotstrings.engine.dynamic.menu_publication")

--- A native facade that records its calls; `answers` overrides each result.
local function native(answers)
	local calls = {}
	local snapshot = { name = "before" }
	local facade
	facade = {
		user_code_scope_snapshot = function() calls[#calls + 1] = "snapshot"; return answers.snapshot or snapshot end,
		user_code_scope_adopt = function(given, seconds, enabled)
			calls[#calls + 1] = "adopt"
			facade.adopted = { given, seconds, enabled }
			if answers.adopt == "error" then error("boom") end
			return answers.adopt == nil or answers.adopt
		end,
		user_code_scope_restore = function(given)
			calls[#calls + 1] = "restore"
			facade.restored = given
			if answers.restore == "error" then error("boom") end
			return answers.restore == nil or answers.restore
		end,
	}
	return facade, calls, snapshot
end

local function saver(answer)
	return function()
		if answer == "error" then error("disk") end
		return answer
	end
end

helpers.describe("programmable menu publication", function()
	helpers.it("adopts the requested interval and state, then saves", function()
		local facade, calls, snapshot = native({})
		local publication = Publication.new()
		helpers.assert_eq(publication.pending(), false)
		helpers.assert_eq(publication.commit(facade, true, 2.5, saver(true)), true)
		helpers.assert_eq(facade.adopted[1], snapshot)
		helpers.assert_eq(facade.adopted[2], 2.5)
		helpers.assert_eq(facade.adopted[3], true)
		helpers.assert_eq(table.concat(calls, " "), "snapshot adopt")
		helpers.assert_eq(publication.pending(), false)
	end)

	helpers.it("restores when the adoption or the save is not acknowledged", function()
		for _, failure in ipairs({ { {}, false }, { {}, "yes" }, { {}, "error" }, { { adopt = false }, true },
			{ { adopt = "yes" }, true }, { { adopt = "error" }, true } }) do
			local facade, calls, snapshot = native(failure[1])
			local publication = Publication.new()
			helpers.assert_eq(publication.commit(facade, false, 1, saver(failure[2])), false)
			helpers.assert_eq(calls[#calls], "restore")
			helpers.assert_eq(facade.restored, snapshot)
			helpers.assert_eq(publication.pending(), false)
		end
	end)

	helpers.it("retains a refused restore and repeats it before any new change", function()
		local answers = { restore = false }
		local facade, calls = native(answers)
		local publication = Publication.new()
		helpers.assert_eq(publication.commit(facade, true, 1, saver(false)), false)
		helpers.assert_eq(publication.pending(), true)
		helpers.assert_eq(publication.commit(facade, true, 1, saver(true)), false)
		helpers.assert_eq(calls[#calls], "restore", "nothing new is captured while the debt stands")
		answers.restore = "error"
		helpers.assert_eq(publication.commit(facade, true, 1, saver(true)), false)
		helpers.assert_eq(publication.pending(), true)
		local other = native({})
		answers.restore = true
		helpers.assert_eq(publication.commit(other, true, 1, saver(true)), false)
		helpers.assert_eq(publication.pending(), true)
		helpers.assert_eq(publication.commit(facade, true, 1, saver(true)), true)
		helpers.assert_eq(publication.pending(), false)
	end)

	helpers.it("changes nothing without the three native ports or a snapshot", function()
		for _, name in ipairs({ "user_code_scope_snapshot", "user_code_scope_adopt", "user_code_scope_restore" }) do
			local facade, calls = native({})
			facade[name] = nil
			helpers.assert_eq(Publication.new().commit(facade, true, 1, saver(true)), false, name)
			helpers.assert_eq(#calls, 0, name)
		end
		for _, snapshot in ipairs({ "text", function() error("boom") end }) do
			local facade, calls = native({})
			facade.user_code_scope_snapshot = type(snapshot) == "function" and snapshot or function() return snapshot end
			local publication = Publication.new()
			helpers.assert_eq(publication.commit(facade, true, 1, saver(true)), false)
			helpers.assert_eq(publication.pending(), false)
			helpers.assert_eq(#calls, 0)
		end
	end)
end)
