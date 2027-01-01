--- common/hotstrings/engine/matcher/answers/quick_answers/number_amounts.lua

--- ==============================================================================
--- MODULE: Percentages and Amounts (shared)
--- DESCRIPTION:
--- Answers « de 80 à 100 en % = », « 18 sur 24 en % = », « 15 % de remise sur 80 = »,
--- « 100 HT en TTC = » and « 84 pour 3 personnes = » (quick_answers/numbers.lua).
---
--- FEATURES & RATIONALE:
--- 1. Where the order decides, the offer shows what was read: « 18 / 24 », « 80 → 100 »,
---    « 20 %, France ».
--- 2. An amount keeps the money it was typed with, where it was typed.
--- ==============================================================================

local M = {}

local Parts = require("hotstrings.engine.matcher.answers.quick_answers.number_parts")

local PERCENT = 100
-- Amounts and percentages are written with two decimals at most.
local CENTS = 100
-- A rate under this many tenths is said in tenths, « 8折 », and the others in hundredths.
local TENTHS = 10

local CHANGE = Parts.shape({ numbers = 2 }, "change", "share", "from", "to")
local FRACTION = Parts.shape({ numbers = 1 }, "share")
local SHARE = Parts.shape({ numbers = 2 }, "share", "of", "among")
local RATIO = Parts.shape({ numbers = 2 }, "ratio", "share", "of", "among", "to")
local DISCOUNT = Parts.shape({ numbers = 1, percent = true }, "discount", "of", "among", "from", "to")
local TENTHS_OFF = Parts.shape({ numbers = 2 }, "tenth", "paid_tenths", "discount", "of", "among")
local TAX = Parts.shape({ numbers = 1, percent = "maybe" },
	"vat", "added", "removed", "net", "gross", "of", "to", "from", "plus")
local BILL = Parts.shape({ numbers = 2, percent = "maybe" }, "people", "split", "tip", "of", "to", "plus")
local DIVIDED_BILL = Parts.shape({ numbers = 1 }, "people", "split")





-- ==========================
-- ==========================
-- ======= 1/ Writing =======
-- ==========================
-- ==========================

--- Writes a number, with two decimals at most.
--- @param is_money boolean|nil Whether the two are always written once there is one.
local function written(value, decimal, is_money)
	local cents = math.floor(math.abs(value) * CENTS + 0.5)
	local text = string.format("%.0f", math.floor(cents / CENTS))
	local rest = cents % CENTS
	if rest > 0 then
		local digits = string.format("%02d", rest)
		text = text .. decimal .. (is_money and digits or (digits:gsub("0$", "")))
	end
	return (value < 0 and cents > 0 and "−" or "") .. text
end

local function written_percent(prepared, value, decimal)
	return (prepared.words.percent:gsub("{0}", (written(value, decimal):gsub("%%", "%%%%"))))
end

--- Writes an amount with the money it was typed with.
local function written_amount(number, value, decimal)
	local text = written(value, decimal, true)
	if not number.sign then return text end
	return number.is_sign_first and number.sign .. text or text .. " " .. number.sign
end





-- ==============================
-- ==============================
-- ======= 2/ Percentages =======
-- ==============================
-- ==============================

--- « de 80 à 100 en % », « augmentation 80 → 100 ».
function M.change(asked, prepared)
	local has = asked.has
	if not Parts.fits(asked, CHANGE) or not (has.change or has.share and has.to) then return nil end
	local first, second = Parts.in_order(asked.numbers, "to")
	if first.value <= 0 or second.value < 0 then return nil end
	return function(decimal)
		local value = (second.value - first.value) / first.value * PERCENT
		return (value > 0 and "+" or "") .. written_percent(prepared, value, decimal),
			written(first.value, decimal) .. " → " .. written(second.value, decimal)
	end
end

--- The part and the whole of a share, nil when the question asks for none.
local function part_and_whole(asked)
	local has, first, second = asked.has, asked.numbers[1], asked.numbers[2]
	if has.share and Parts.fits(asked, FRACTION) then
		-- « 18/24 en % », « 0,75 en % »
		local is_part = first.typed and first.typed:find("/", 1, true) or first.value % 1 ~= 0
		return is_part and first.value or nil, 1
	end
	if not (has.share and Parts.fits(asked, SHARE) or has.ratio and Parts.fits(asked, RATIO)) then return nil end
	-- « 80の20は何% »: the whole is said before the word.
	if first.after == "among" then return second.value, first.value end
	local part, whole = Parts.in_order(asked.numbers, "of")
	return part.value, whole.value
end

--- « 18 sur 24 en % », « quel % de 24 est 18 », « 18/24 en % ».
function M.share(asked, prepared)
	local part, whole = part_and_whole(asked)
	if part == nil or whole == 0 then return nil end
	return function(decimal)
		return written_percent(prepared, part / whole * PERCENT, decimal),
			#asked.numbers == 2 and written(part, decimal) .. " / " .. written(whole, decimal) or nil
	end
end

--- What is taken off an amount, in percent, and the amount; nil when nothing is.
local function taken_off(asked)
	local has, first, second = asked.has, asked.numbers[1], asked.numbers[2]
	-- « solde -40 % »
	if has.discount and Parts.fits(asked, DISCOUNT) then return math.abs(asked.percent.value), first end
	if not (has.paid_tenths or has.tenth) or not Parts.fits(asked, TENTHS_OFF) then return nil end
	if first.after == "tenth" or first.after == "paid_tenths" then first, second = second, first end
	-- « 3割 » are thirty percent, and « 85折 » eighty-five.
	local percent = second.value < TENTHS and second.value * TENTHS or second.value
	return has.paid_tenths and PERCENT - percent or percent, first
end

--- « 15 % de remise sur 80 », « 299打8折 ».
function M.discount(asked, prepared)
	local percent, amount = taken_off(asked)
	if percent == nil or percent <= 0 or percent > PERCENT then return nil end
	return function(decimal)
		return written_amount(amount, amount.value * (1 - percent / PERCENT), decimal),
			written(amount.value, decimal) .. " − " .. written_percent(prepared, percent, decimal)
	end
end





-- ==========================
-- ==========================
-- ======= 3/ Amounts =======
-- ==========================
-- ==========================

--- What an amount is multiplied by where both sides of the tax are named.
--- @param is_asked_last boolean Whether what is asked ends the question, as in Chinese.
local function between_sides(asked, rate, is_asked_last)
	local at = asked.numbers[1].at
	local net, is_net_asked = Parts.mark_at(asked, "net")
	local gross, is_gross_asked = Parts.mark_at(asked, "gross")
	if is_net_asked == is_gross_asked then
		-- The one that touches the amount is its own.
		is_net_asked, is_gross_asked = math.abs(net - at) > 1, math.abs(gross - at) > 1
	end
	if is_net_asked == is_gross_asked then
		-- « 不含税5000元含税多少 »
		if not is_asked_last then return nil end
		is_gross_asked = gross > net
	end
	return is_gross_asked and 1 + rate or 1 / (1 + rate)
end

--- What an amount is multiplied by where one side of the tax is named.
local function from_side(asked, rate)
	local has = asked.has
	-- « combien de TVA sur 340 HT »
	local vat = Parts.mark_at(asked, "vat")
	if vat and vat < asked.numbers[1].at then return has.net and rate or rate / (1 + rate) end
	-- « 100 HT, TVA 5,5 % »: the other one is asked for.
	local _, is_asked = Parts.mark_at(asked, has.net and "net" or "gross")
	return (has.net ~= nil) == is_asked and 1 / (1 + rate) or 1 + rate
end

--- What the amount of a question about a tax is multiplied by.
--- @param is_asked_last boolean As between_sides.
local function tax_factor(asked, rate, is_asked_last)
	local has = asked.has
	if has.added or has.plus and has.vat then return 1 + rate end
	if has.removed then return 1 / (1 + rate) end
	if has.net and has.gross then return between_sides(asked, rate, is_asked_last) end
	if has.net or has.gross then return from_side(asked, rate) end
	return rate
end

--- Whether a question is one about a tax.
local function asks_tax(has, percent)
	if has.vat or has.added or has.removed then return true end
	return has.net and (has.gross or percent) or has.gross and percent
end

--- The rate a question gives, taken out of its numbers.
local function typed_rate(asked)
	if asked.percent then return asked.percent.value end
	local second = asked.numbers[2]
	-- « 96 TTC en HT, TVA 5,5 »
	if #asked.numbers ~= 2 or second.before ~= "vat" then return nil end
	table.remove(asked.numbers)
	return second.value
end

--- « 100 HT en TTC », « TVA de 100 », « 120 TTC en HT à 5,5 % ».
function M.tax(asked, prepared)
	local typed, usual = typed_rate(asked), prepared.words.vat_rate
	if not Parts.fits(asked, TAX) or not asks_tax(asked.has, typed) then return nil end
	local rate = typed or usual and usual.percent
	local factor = rate and tax_factor(asked, rate / PERCENT, prepared.words.asked_last)
	if factor == nil then return nil end
	local amount = asked.numbers[1]
	return function(decimal)
		local shown = written_percent(prepared, rate, decimal)
		return written_amount(amount, amount.value * factor, decimal), typed and shown or shown .. ", " .. usual.country
	end
end

--- How many people share, and what.
local function shares_of(asked)
	local numbers, has = asked.numbers, asked.has
	if #numbers == 1 then return numbers[1], 1 end
	local amount, count = numbers[1], numbers[2]
	if amount.after == "people" and count.after ~= "people" or has.people and count.sign and not amount.sign then
		amount, count = count, amount
	end
	return amount, count.value
end

--- Whether a question shares an amount, with a tip or without.
local function asks_bill(asked)
	local has = asked.has
	if not (has.people or has.split) or (asked.percent ~= nil) ~= (has.tip ~= nil) then return false end
	if Parts.fits(asked, BILL) then return true end
	-- « 84/3 personnes »
	return has.people and Parts.fits(asked, DIVIDED_BILL) and (asked.numbers[1].typed or ""):find("/", 1, true) ~= nil
end

--- « 84 pour 3 personnes », « addition 84 à 3 avec 10 % de pourboire ».
function M.bill(asked, prepared)
	if not asks_bill(asked) then return nil end
	local amount, count = shares_of(asked)
	if count % 1 ~= 0 or count < 1 or count > prepared.rule.most_people then return nil end
	local total = amount.value * (1 + (asked.percent and asked.percent.value or 0) / PERCENT)
	return function(decimal)
		return written_amount(amount, total / count, decimal), count > 1 and written(total, decimal, true) .. " / " .. count or nil
	end
end

return M
