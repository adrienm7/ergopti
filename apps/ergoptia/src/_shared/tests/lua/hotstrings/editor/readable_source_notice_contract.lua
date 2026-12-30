--- _shared/tests/lua/hotstrings/editor/readable_source_notice_contract.lua

--- ==============================================================================
--- MODULE: Damaged File Notice, Refused (shared contract)
--- DESCRIPTION:
--- When the system refuses the notice about a damaged hotstring file, the user has
--- not been told: the next load tells them again, and the file loads all the same.
--- ==============================================================================

local DAMAGED = '[_meta]\nsections_order = ["a"]\n[[a]]\n"first" = { output = "y" }\n"second" = "bad \\q"\n'

--- @param helpers table The driver's test helpers (describe/it/assert_*).
return function(helpers)
	helpers.describe("damaged hotstring file: a notice the system refuses (shared contract)", function()
		helpers.it("(damaged-notice-refused) tells again at the next load, until it is shown", function()
			local previous = {}
			local modules = { ["core.i18n.engine.i18n"] = { get = function(key) return key .. "|{1}|{2}" end },
				["hotstrings.engine.catalogue.readable_source"] = false }
			for name, double in pairs(modules) do
				previous[name] = package.loaded[name]
				package.loaded[name] = double or nil
			end
			local ok, problem = pcall(function()
				local answers, sent = { "throws", false, true }, {}
				local reading = require("hotstrings.engine.catalogue.readable_source").new({
					read = function() return DAMAGED, "ok" end,
					shipped_root = function() return nil end,
					send = function(text)
						sent[#sent + 1] = text
						local answer = table.remove(answers, 1)
						if answer == "throws" then error("no notification service") end
						return answer
					end,
				})
				for load = 1, 4 do
					local read, document, committed = reading.read(nil, "/home/u/mine.toml", function() return nil, false end)
					helpers.assert_eq({ read, committed }, { true, true }, "the file loads, whatever the notice does")
					helpers.assert_eq(#document.sections.a.entries, 1)
					helpers.assert_eq(#sent, math.min(load, 3), "load " .. load)
				end
				for _, text in ipairs(sent) do helpers.assert_eq(text, "dialog.hotstrings.lines_left_out|mine.toml|5") end
			end)
			for name in pairs(modules) do package.loaded[name] = previous[name] end
			if not ok then error(problem, 0) end
		end)
	end)
end
