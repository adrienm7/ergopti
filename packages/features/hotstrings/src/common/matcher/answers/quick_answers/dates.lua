--- common/hotstrings/engine/matcher/answers/quick_answers/dates.lua

--- ==============================================================================
--- MODULE: Questions About Days (shared)
--- DESCRIPTION:
--- Answers « dans 3 semaines = », « 25/12 - aujourd'hui = », « lundi prochain = »,
--- « numéro de semaine = » and « né le 12/03/1990 = » from the parts that
--- date_parts.lua joins, whatever their order.
---
--- FEATURES & RATIONALE:
--- 1. A day is written in full with its name, « vendredi 22 janvier 2027 »: a wrong
---    reading shows at once. A number of days comes with the days it was counted
---    between.
--- 2. « 25 décembre » alone asks for nothing, and gives nothing: a question says what
---    it wants, « quel jour », « dans », « jusqu'à », « - ».
--- 3. The number of a week is the one of ISO 8601, with its Monday and its Sunday.
--- ==============================================================================

local M = {}

local Civil = require("core.timing.engine.civil")
local Days = require("hotstrings.engine.matcher.answers.quick_answers.date_days")
local Parts = require("hotstrings.engine.matcher.answers.quick_answers.date_parts")

local KIND = Parts.KIND
local MINUTES_PER_DAY = 1440

-- The form a number takes repeats every hundred, from a hundred on.
local HUNDRED = 100

-- The lists of words that say which of several a day is.
local SHIFTS = { next = 1, last = -1, this = 0 }

-- Where the sign before a length of time takes it.
local SIGNS = { plus = 1, minus = -1 }





-- =======================
-- =======================
-- ======= 1/ Data =======
-- =======================
-- =======================

--- The entries of each name of a language: the lists of date_words.json, then CLDR's names.
local function names_of(language, rule)
	local words, names = language.words, language.names
	local entries = {}
	local function add(list, entry_of)
		for name, value in pairs(list or {}) do entries[#entries + 1] = { name = name, entry = entry_of(value) } end
	end
	local function valued(kind) return function(value) return { kind = kind, rank = 0, value = value } end end
	for _, mark in ipairs(rule.marks) do
		for _, name in ipairs(words[mark]) do entries[#entries + 1] = { name = name, entry = { kind = mark, rank = 0 } } end
	end
	for list, shift in pairs(SHIFTS) do
		for _, name in ipairs(words[list]) do entries[#entries + 1] = { name = name, entry = valued(KIND.SHIFT)(shift) } end
	end
	for _, from in ipairs({ words, names }) do
		for list, kind in pairs(rule.lists) do add(from[list], valued(kind)) end
		add(from.spans, function(span) return { kind = KIND.SPAN, rank = 0, count = span[1], value = span[2] } end)
	end
	for _, from in ipairs({ words, names }) do
		add(from.weekday_phrases, function(phrase)
			return { kind = KIND.WEEKDAY, rank = 0, value = phrase[1], shift = phrase[2], is_in_week = names.phrases_name_the_week }
		end)
	end
	add(words.named, function(text)
		local month, day = text:match("^(%d+)-(%d+)$")
		return { kind = KIND.NAMED, rank = 0, month = tonumber(month), day = tonumber(day) }
	end)
	for _, name in ipairs(language.ones) do entries[#entries + 1] = { name = name, entry = valued("number")(1) } end
	return entries
end

--- Puts the words of the days into the lexicon.
--- @param rule table Of date_words.json.
--- @param languages table For each language read { words, names, glued, fillers, ones }, the
---   user's first.
--- @return table prepared For M.meaning.
function M.prepare(lexicon, rule, languages)
	local says, seen = {}, {}
	for _, language in ipairs(languages) do
		language.typed = {}
		for _, one in ipairs(names_of(language, rule)) do
			local entry = one.entry
			local key = lexicon:key(one.name)
			says[key], language.typed[one.name] = true, true
			-- The same word may be said by two lists, and is one reading.
			local id = table.concat({ key, entry.kind, tostring(entry.value), tostring(entry.shift), tostring(entry.month) }, "|")
			if not seen[id] then
				seen[id] = true
				lexicon:add_name(one.name, entry, false, language.glued)
			end
		end
	end
	for mark, signs in pairs(rule.signs) do
		for _, sign in ipairs(signs) do lexicon:add(sign, { kind = mark, rank = 0 }) end
	end
	-- A word that says something is never read as saying nothing.
	for _, language in ipairs(languages) do
		local silent = {}
		for _, word in ipairs(language.fillers) do
			if not says[lexicon:key(word)] then silent[#silent + 1] = word end
		end
		-- « är » is said like « år », a year, once its accent is gone, and the Polish « w » like a
		-- week in English: each stays a word for nothing.
		for _, word in ipairs(language.words.fillers) do
			if not language.typed[word] then silent[#silent + 1] = word end
		end
		lexicon:add_fillers(silent)
	end
	return { rule = rule, words = languages[1].words, names = languages[1].names }
end





-- =========================
-- =========================
-- ======= 2/ Answer =======
-- =========================
-- =========================

--- Writes a day as the language does.
--- @param pattern string "full", with the day of the week, or "long".
local function written_day(prepared, day, pattern)
	local shown = prepared.names.shown
	local year, month, of_month = Civil.civil_from_days(day)
	local signs = { EEEE = shown.weekdays[Civil.weekday_of(day) + 1], MMMM = shown.months[month], M = tostring(month),
		d = of_month == 1 and prepared.words.first or tostring(of_month), y = tostring(year) }
	local written = {}
	for index, part in ipairs(shown[pattern]) do written[index] = signs[part] or part end
	return table.concat(written)
end

--- Writes a length of time, « 50 semaines 6 jours ».
local function written_span(prepared, parts)
	local counts, written = prepared.names.counts, {}
	for index, part in ipairs(parts) do
		local at = part.count < HUNDRED and part.count or HUNDRED + part.count % HUNDRED
		local form = tonumber(counts.plural:sub(at + 1, at + 1)) + 1
		written[index] = counts[part.unit][form]:gsub("{0}", tostring(part.count))
	end
	return table.concat(written, " ")
end

--- The days of two dates, each without a year found from the other.
--- @return number|nil first, number|nil second
local function both_days(parts, today)
	local one, other = parts.days[1], parts.days[2]
	-- « 25/12 - aujourd'hui »: the second is the sooner one.
	if parts.marks.minus then one, other = other, one end
	local is_open = not (one.relative or one.year or one.shift)
	local is_settled = other.relative or other.year
	local first, second
	if is_open and is_settled then
		second = Days.resolve(other, today, nil, 1)
		first = second and Days.resolve(one, today, second, -1)
	else
		first = Days.resolve(one, today, nil, 1)
		second = first and Days.resolve(other, today, not other.shift and first or nil, 1)
	end
	return first, second
end

--- What is counted between two days.
local function counted(prepared, first, second, unit)
	if first == nil or second == nil then return nil end
	if first > second then first, second = second, first end
	return written_span(prepared, Days.between(first, second, prepared.rule.spent[unit or "day"])),
		written_day(prepared, first, "long") .. " → " .. written_day(prepared, second, "long")
end

--- The number of a week, with its days.
local function week_number(prepared, day)
	local monday, sunday = Days.week_of(day)
	local week = Civil.iso_week(Civil.civil_from_days(day))
	return tostring(week), written_day(prepared, monday, "long") .. " → " .. written_day(prepared, sunday, "long")
end

--- An age, « 36 ans », in months and days before the first birthday.
local function age(prepared, parts, today)
	local birth = parts.days[1]
	if #parts.days ~= 1 or #parts.spans > 0 or not birth.year then return nil end
	local day = Days.resolve(birth, today, nil, -1)
	if day == nil or day > today then return nil end
	local spent = Days.between(day, today, prepared.rule.spent.year)
	return written_span(prepared, spent[1].unit == "year" and { spent[1] } or spent), written_day(prepared, day, "long")
end

--- Where a length of time goes from a day, when a word says it.
--- @return number|nil 1, -1 or nil when nothing says it or two words say otherwise.
local function direction(marks, date)
	local ahead, ago = marks.after, marks.before
	-- « 3 semaines plus tard » says from no day.
	if date == nil then ahead, ago = marks.ahead, marks.ago
	elseif date.relative and not (ahead or ago) then ahead, ago = marks.ahead, marks.ago end
	if (ahead or false) == (ago or false) then return nil end
	return ahead and 1 or -1
end

--- The day a length of time away.
local function moved_day(parts, today)
	local date = parts.days[1]
	if #parts.days > 1 or parts.unit or parts.marks.count or parts.marks.age then return nil end
	local said, day = direction(parts.marks, date), today
	if date then day = Days.resolve(date, today, nil, 1) end
	for _, span in ipairs(parts.spans) do
		local sign = SIGNS[span.sign] or said
		if day == nil or sign == nil then return nil end
		day = Days.moved(day, sign * span.count, span.unit)
	end
	return day
end

--- Whether the day of the week said with a date is its own: « lundi 25 décembre 2027 » is none.
local function are_said_right(parts)
	for _, date in ipairs(parts.days) do
		if date.weekday_said and date.year and date.month then
			local day = Days.resolve(date, 0, nil, 1)
			if day == nil or Civil.weekday_of(day) ~= date.weekday_said then return false end
		end
	end
	return true
end

--- Whether one of these words was said.
local function says(marks, ...)
	for _, name in ipairs({ ... }) do
		if marks[name] then return true end
	end
	return false
end

--- Whether a question about one day asks how far it is.
local function is_distance(marks, date, unit)
	-- « jusqu'à lundi » is said in any sentence, « jusqu'au 25 décembre » asks.
	if date.month and says(marks, "until", "since", "count") then return true end
	if marks.count and unit then return true end
	return (marks.count or unit ~= nil) and says(marks, "until", "since", "before", "to", "ago", "ahead")
end

--- What a question about one day and no length of time asks.
local function one_day(prepared, parts, today)
	local marks, date, unit = parts.marks, parts.days[1], parts.unit
	local day = Days.resolve(date, today, nil, says(marks, "since", "ago", "after") and -1 or 1)
	if day == nil then return nil end
	if marks.week or unit == "week" and not says(marks, "count", "until", "since", "before", "ago", "ahead") then
		return week_number(prepared, day)
	end
	if is_distance(marks, date, unit) then
		if date.relative == 0 or marks.between then return nil end
		return counted(prepared, today, day, unit)
	end
	local is_asked = marks.which or date.relative or date.shift
	if not is_asked or unit and unit ~= "day" then return nil end
	return written_day(prepared, day, "full"), nil
end

--- The day a length of time leads to, and the one it was counted from.
local function away(prepared, parts, today)
	local day, date = moved_day(parts, today), parts.days[1]
	if day == nil then return nil end
	if parts.marks.week then return week_number(prepared, day) end
	return written_day(prepared, day, "full"),
		date and not date.relative and written_day(prepared, Days.resolve(date, today, nil, 1), "long") or nil
end

--- What a question about two days asks.
local function two_days(prepared, parts, today)
	local marks = parts.marks
	local is_counted = parts.unit or says(marks, "minus", "between", "until", "since", "to", "count")
	if not is_counted or marks.week or marks.plus then return nil end
	local first, second = both_days(parts, today)
	return counted(prepared, first, second, parts.unit)
end

--- « semaine prochaine »: the number of a week no day is said of.
local function whole_week(prepared, parts, today)
	if #parts.days + #parts.spans > 0 or not (parts.marks.week or parts.unit == "week") then return nil end
	return week_number(prepared, Days.moved(today, parts.weeks, "week"))
end

--- What a question asks.
--- @return string|nil answer, string|nil shown The days it was counted between or from.
local function answer_of(prepared, parts, today)
	local marks, days = parts.marks, #parts.days
	if not are_said_right(parts) then return nil end
	if marks.age then return age(prepared, parts, today) end
	if parts.weeks then return whole_week(prepared, parts, today) end
	if #parts.spans > 0 then return away(prepared, parts, today) end
	if days == 2 then return two_days(prepared, parts, today) end
	if days == 1 then return one_day(prepared, parts, today) end
	if days > 2 or parts.unit then return nil end
	if marks.week then return week_number(prepared, today) end
	return marks.which and written_day(prepared, today, "full") or nil
end

--- What the items ask, already answered: two readings that give one answer are one.
--- @param clock table Of times.lua's SYSTEM_CLOCK.
--- @return table|nil meaning { id, rank, answer, shown }
function M.meaning(items, prepared, clock)
	local instant = clock.now()
	local today = Civil.floor_div(instant + clock.offset_at(instant), MINUTES_PER_DAY)
	local parts = Parts.read(items, prepared.rule, today, prepared.names.day_first)
	if parts == nil then return nil end
	local answer, shown = answer_of(prepared, parts, today)
	-- « après-demain » is one word before it is « après » and « demain ».
	return answer and { id = answer .. "|" .. tostring(shown), rank = #items, answer = answer, shown = shown } or nil
end

return M
