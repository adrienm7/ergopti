--- common/hotstrings/engine/matcher/answers/quick_answers/number_draws.lua

--- ==============================================================================
--- MODULE: Draws (shared)
--- DESCRIPTION:
--- Answers « 2d6 = », « pile ou face = » and « nombre au hasard entre 1 et 10 = »
--- (quick_answers/numbers.lua).
---
--- FEATURES & RATIONALE:
--- 1. A draw is made when it is answered, never for a reading that is left aside.
--- 2. Each one comes from `draw`, which the tests replace.
--- ==============================================================================

local M = {}

local HostZone = require("core.timing.host_zone")
local Parts = require("hotstrings.engine.matcher.answers.quick_answers.number_parts")

local DECIMAL, HEX = 10, 16

-- The draws of Park and Miller: nobody bets on these.
local MODULUS, MULTIPLIER = 2147483647, 48271
local _state = nil

local THROWN = Parts.shape({ codes = 1 }, "dice")
local COUNTED = Parts.shape({ numbers = 1, fewest = 0 }, "dice")
local COIN = Parts.shape({}, "coin")
local RANGE = Parts.shape({ numbers = 2, fewest = 0, bases = 2 }, "random", "from", "to", "of")

--- Draws a whole number from 1 to `most`.
function M.draw(most)
	if _state == nil then
		-- Where a table stands in memory is another place at each start.
		local place = tonumber((tostring({}):match("(%x+)$")), HEX) or 0
		_state = (HostZone.now() + place) % (MODULUS - 1) + 1
	end
	_state = _state * MULTIPLIER % MODULUS
	return _state % most + 1
end

--- How many dice are thrown and their sides, nil when none is.
local function thrown_dice(asked, rule)
	local code = asked.codes[1] and asked.codes[1].code.dice
	if code and Parts.fits(asked, THROWN) then return code[1], code[2] end
	if not asked.has.dice or not Parts.fits(asked, COUNTED) then return nil end
	return asked.numbers[1] and asked.numbers[1].value or 1, rule.default_sides
end

local function is_between(value, least, most) return value % 1 == 0 and value >= least and value <= most end

--- « 2d6 », « dé », « lancer 2 dés ».
function M.dice(asked, prepared)
	local rule = prepared.rule
	local count, sides = thrown_dice(asked, rule)
	if count == nil or not is_between(count, 1, rule.most_dice) or not is_between(sides, 2, rule.most_sides) then return nil end
	return function(_, draw)
		local sum, thrown = 0, {}
		for index = 1, count do
			thrown[index] = draw(sides)
			sum = sum + thrown[index]
		end
		return string.format("%.0f", sum), count > 1 and table.concat(thrown, " + ") or nil
	end
end

--- « pile ou face ».
function M.coin(asked, prepared)
	local sides = prepared.words.sides
	if not asked.has.coin or not Parts.fits(asked, COIN) then return nil end
	return function(_, draw) return sides[draw(#sides)] end
end

--- The two ends of a draw, the smaller first.
local function range_of(numbers, rule)
	local first, last = 1, rule.default_draw
	if #numbers == 1 then last = numbers[1].value end
	if #numbers == 2 then first, last = numbers[1].value, numbers[2].value end
	return math.min(first, last), math.max(first, last)
end

--- « nombre au hasard entre 1 et 10 ».
function M.random(asked, prepared)
	if not asked.has.random or not Parts.fits(asked, RANGE) then return nil end
	for _, named in ipairs(asked.bases) do
		-- « nombre » is also how a number is written.
		if named.base ~= DECIMAL then return nil end
	end
	local first, last = range_of(asked.numbers, prepared.rule)
	if first % 1 ~= 0 or last % 1 ~= 0 or first == last or last - first >= MODULUS - 1 then return nil end
	return function(_, draw)
		return string.format("%.0f", first + draw(last - first + 1) - 1), string.format("%.0f → %.0f", first, last)
	end
end

return M
