--- hotstrings/engine/expander/local_offer.lua

--- ==============================================================================
--- MODULE: Local Offer (Linux)
--- DESCRIPTION:
--- One text the driver itself offers at the caret, in the overlay of the AI
--- predictions, that a bare Tab types: the completion of a word
--- (dictionary/engine/dictionary_layer.lua) and the result of a sum
--- (hotstrings/engine/expander/typed_sum.lua).
---
--- FEATURES & RATIONALE:
--- 1. Tab is taken only while the overlay shows this very offer: the AI, or
---    another owner, may have replaced it since.
--- 2. An offer never replaces what another owner has on screen.
--- 3. The field is judged again at Tab: one that turned private since the offer
---    keeps its key.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local EvdevCodes = require("platform.input.evdev_codes")

--- Whether the press is a Tab without any modifier.
local function is_bare_tab(detail)
	if type(detail) ~= "table" or detail.code ~= EvdevCodes.KEY_TAB then return false end
	for _, held in pairs(type(detail.mods) == "table" and detail.mods or {}) do
		if held then return false end
	end
	return true
end

--- Types an offer. The line is unknown once the injector refused.
--- @param ports table As M.new.
--- @param log string As M.new.
--- @param what string As M.new.
--- @param offer table What place.show was given.
--- @param destination table The text owner captured for it.
local function type_offer(ports, log, what, offer, destination)
	local before = offer.before and offer.before()
	local called, delivery = pcall(ports.inject, offer.erase, offer.text, destination)
	if called and type(delivery) == "table" and delivery.ok == true then
		-- The field holds the text: the buffer follows it as after an expansion.
		ports.engine:apply_expansion({ backspace_count = offer.erase, replacement = offer.text })
		offer.landed(destination, before)
		return
	end
	ports.engine:reset(false, nil, nil, "gone")
	Logger.error(log, "%s not typed; the word buffer is reset: %s.", what,
		tostring(called and type(delivery) == "table" and delivery.error or delivery))
end

--- One owner's place in the overlay.
--- @param ports table { overlay = core/ui/ui/tooltip/llm or nil, prediction = the AI
---   prediction engine or nil, blocks_text = function() -> boolean, dry_run = boolean,
---   capture_text_owner = function() -> destination|nil,
---   inject = function(erase, text, destination) -> delivery, engine = the hotstring engine }
--- @param log string The logger's name of the owner.
--- @param what string What is offered, for the log.
--- @return table { show(offer), withdraw(), take(detail) }
function M.new(ports, log, what)
	for _, name in ipairs({ "blocks_text", "capture_text_owner", "inject" }) do
		if type(ports[name]) ~= "function" then error("a local offer needs the " .. name .. " port", 3) end
	end
	local current = nil
	local place = {}

	--- Whether the AI has something on screen or on its way.
	function place.ai_offers()
		return ports.prediction ~= nil and ports.prediction.has_suggestions()
	end

	--- Whether the offer is still the one on screen.
	local function is_shown()
		return current ~= nil and ports.overlay ~= nil and ports.overlay.shows(current.candidates)
	end

	--- Removes the offer from the screen, if it is still this owner's.
	function place.withdraw()
		local was_shown = is_shown()
		current = nil
		if was_shown then ports.overlay.hide() end
	end

	--- Puts an offer on screen in place of the owner's previous one.
	--- @param offer table { output = the whole text, chunks = its pieces, label = the key that
	---   takes it, erase = how many characters Tab erases, text = what it types,
	---   landed = function(destination, before) once typed, before = function() -> what it
	---   wants to know of the text just before, or nil }
	--- @return boolean shown, string|nil reason
	function place.show(offer)
		local candidates = { { to_type = offer.output, chunks = offer.chunks, shortcut_label = offer.label } }
		if not is_shown() and ports.overlay.is_showing() then
			current = nil
			return false, "overlay_busy"
		end
		if ports.overlay.show(candidates, {}) ~= true then
			current = nil
			return false, "overlay_refused"
		end
		current = { candidates = candidates, offer = offer }
		return true
	end

	--- Types the offer on screen with a bare Tab.
	--- @param detail table The key press { code, mods }.
	--- @return boolean consumed True when Tab must not reach the application.
	function place.take(detail)
		if current == nil or not is_bare_tab(detail) then return false end
		if not is_shown() or place.ai_offers() then
			current = nil
			return false
		end
		local offer = current.offer
		place.withdraw()
		if ports.blocks_text() then
			Logger.info(log, "%s withdrawn: the field no longer admits text automation.", what)
			return false
		end
		if ports.dry_run then
			Logger.info(log, "%s not typed: dry-run mode.", what)
			return true
		end
		local destination = ports.capture_text_owner()
		if not destination then
			Logger.info(log, "%s withdrawn: the typing target is unavailable.", what)
			return false
		end
		type_offer(ports, log, what, offer, destination)
		return true
	end

	return place
end

return M
