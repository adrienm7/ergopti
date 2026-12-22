--- hotstrings/engine/template/chooser.lua

--- ==============================================================================
--- MODULE: Template Choices And Category Draws (macOS)
--- DESCRIPTION:
--- Runs the template entries that do not render their own text: an entry with several
--- results in choose mode shows them in a list at the caret, `{palette:#category}`
--- opens the palette on a category, and `{random:#category}` draws one of its
--- hotstrings at once. The expander hands over how to replace the trigger and how to
--- type back the key it holds (hotstrings/engine/expander/expander.lua).
---
--- FEATURES & RATIONALE:
--- 1. The trigger is erased only when the chosen text is typed. Closing the window, a
---    refused value or a focus that did not come back types the held key alone, so the
---    line is exactly what the user typed.
--- 2. The key that fired the entry stays held while the window is open: an Enter given
---    to a chat would send the message before the choice.
--- 3. A refusal (an empty category) is found before any window opens.
--- ==============================================================================

local Draws = require("hotstrings.engine.template.draws")
local Logger = require("core.logger.engine.logger")

local M = {}

local LOG = "hotstrings.engine.template.chooser"

--- Nothing to remember: the user picked the text.
local function picked() end

--- Whether an entry needs this module.
--- @param compiled table A compiled entry.
--- @return boolean
function M.handles(compiled)
	return compiled.draw ~= nil or compiled.pick == "choose"
end

--- Opens a window and settles the trigger once it closed.
--- @param host table See `M.run`.
--- @param open function (chosen, cancelled) -> boolean opened.
--- @param type_out function (choice) Types the choice, with the trigger erased.
--- @return boolean consumed
local function wait_for(host, open, type_out)
	local function settle(action)
		return function(choice)
			if not host.resume() then
				Logger.warn(LOG, "A template hotstring was cancelled: the focus did not come back to its field.")
				return
			end
			action(choice)
		end
	end
	if open(settle(type_out), settle(host.type_back)) then
		host.forget()
		return true
	end
	Logger.warn(LOG, "A template hotstring was not expanded: its list could not open.")
	return false
end

--- Shows the results of an entry and types the one chosen.
local function choose(host, compiled, palette)
	local lines = host.executor.lines(compiled)
	return wait_for(host, function(chosen, cancelled)
		return palette.choose({ lines = lines, chosen = chosen, cancelled = cancelled })
	end, function(index)
		local result = compiled.results[index]
		host.executor.resolve(result, function(rendered)
			if not rendered.ok then return host.type_back() end
			if not host.wanted() then
				Logger.warn(LOG, "A template hotstring was cancelled while its values were read.")
				return
			end
			host.replace(rendered, host.executor.is_private(result), picked)
		end)
	end)
end

--- Types a hotstring of a category: one drawn, or the one picked in the palette.
local function draw(host, compiled, palette)
	local entries, records = palette.catalogue()
	local rows = Draws.matching(entries, records, compiled.draw.category)
	if #rows == 0 then return host.executor.refuse(Draws.EMPTY, compiled.draw.category) end
	local function type_record(record, typed)
		return host.replace(Draws.rendered(record, host.vocabulary()), record.is_private == true, typed)
	end
	if compiled.draw.from == "random" then
		local row, typed = Draws.take(compiled, rows, host.random)
		return type_record(records[row.id], typed)
	end
	return wait_for(host, function(chosen, cancelled)
		return palette.open({ catalogue = { entries = rows, records = records }, chosen = chosen, cancelled = cancelled })
	end, function(record) type_record(record, picked) end)
end

--- Runs an entry `handles` names.
--- @param compiled table A compiled entry.
--- @param host table { executor, random, vocabulary = fn() -> send_keys.json,
---   replace = fn(rendered, private, typed) -> boolean: the trigger becomes the text;
---   type_back = fn(): the held key alone; forget = fn(): the matcher's buffer;
---   resume = fn() -> boolean: whether the field has the focus again;
---   wanted = fn() -> boolean: nothing happened since `resume`;
---   palette = { catalogue, open, choose } (hotstrings/ui/hotstring_palette.lua) }
--- @return boolean consumed Whether the key that fired the entry is consumed.
function M.run(compiled, host)
	if compiled.draw then return draw(host, compiled, host.palette) end
	return choose(host, compiled, host.palette)
end

return M
