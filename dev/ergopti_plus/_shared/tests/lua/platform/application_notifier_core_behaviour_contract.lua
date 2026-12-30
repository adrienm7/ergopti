--- _shared/tests/lua/platform/application_notifier_core_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Application Notification Captions Behaviour
--- DESCRIPTION:
--- Pins what the shared caption dispatcher hands to a native port: the bare
--- label the title composer receives, the untouched arguments and every returned
--- value, and the refusal of a missing port.
--- ==============================================================================

return function(helpers)
	local Core = require("platform.focus.application_notifier_core")

	--- Runs one caption callback over a composer that brackets what it receives.
	--- @param label any The caption label.
	--- @param decoration any The caption decoration.
	--- @return string caption
	local function caption_of(label, decoration)
		local notifier = Core.new(function(caption) return caption(label, decoration) end,
			function(bare) return "<" .. bare .. ">" end)
		return notifier.send()
	end

	helpers.describe("application notifier core", function()
		helpers.it("composes the label behind its decoration", function()
			helpers.assert_eq(caption_of("Saved", nil), "<Saved>")
			helpers.assert_eq(caption_of("Saved", "⚠ "), "<⚠ Saved>")
			helpers.assert_eq(caption_of("Saved", ""), "<Saved>")
		end)

		helpers.it("composes an empty label when the label is not text", function()
			helpers.assert_eq(caption_of(nil, nil), "<>")
			helpers.assert_eq(caption_of(12, nil), "<>")
			helpers.assert_eq(caption_of(nil, "⚠ "), "<⚠ >")
		end)

		helpers.it("ignores a decoration that is not text", function()
			helpers.assert_eq(caption_of("Saved", 7), "<Saved>")
			helpers.assert_eq(caption_of("Saved", true), "<Saved>")
		end)

		helpers.it("hands every argument over and returns every value, nils included", function()
			local seen
			local notifier = Core.new(function(caption, ...)
				seen = { count = select("#", ...), first = (select(1, ...)), third = (select(3, ...)),
					caption = type(caption) }
				return "sent", nil, false
			end, function(bare) return bare end)
			local count = select("#", notifier.send("body", nil, "options"))
			local first, second, third = notifier.send("body", nil, "options")
			helpers.assert_eq(seen, { count = 3, first = "body", third = "options", caption = "function" })
			helpers.assert_eq(count, 3)
			helpers.assert_eq(first, "sent")
			helpers.assert_eq(second, nil)
			helpers.assert_eq(third, false)
		end)

		helpers.it("refuses a missing dispatcher or composer by name", function()
			-- Some interpreters prefix an assert message with its position: compare what follows.
			local ok, err = pcall(Core.new, nil, function() end)
			helpers.assert_eq(ok, false)
			helpers.assert_eq((err:gsub("^.-:%d+: ", "")), "application notification dispatcher is required")
			ok, err = pcall(Core.new, function() end, "compose")
			helpers.assert_eq(ok, false)
			helpers.assert_eq((err:gsub("^.-:%d+: ", "")), "application caption composer is required")
		end)
	end)
end
