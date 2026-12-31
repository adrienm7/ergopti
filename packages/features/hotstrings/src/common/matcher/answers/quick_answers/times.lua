--- common/hotstrings/engine/matcher/answers/quick_answers/times.lua

--- ==============================================================================
--- MODULE: Hours Of Other Places (shared)
--- DESCRIPTION:
--- Answers « heure New York = » and « 15 h Paris à New York = » from the parts
--- that quick_answers/lexicon.lua found, whatever their order.
---
--- FEATURES & RATIONALE:
--- 1. An hour alone beside one place is the hour there: « 15 h à New York » gives the
---    hour here. « vers », « heure de » or « ici » say otherwise.
--- 2. A city many countries have is the largest; the offer names its country.
--- 3. The names of the places are read only once a question holds a word of the
---    hour: an ordinary « = » reads the short list of those words.
--- ==============================================================================

local M = {}

local Civil = require("core.timing.engine.civil")
local HostZone = require("core.timing.host_zone")
local Lexicon = require("hotstrings.engine.matcher.answers.quick_answers.lexicon")
local Zones = require("hotstrings.engine.matcher.answers.quick_answers.zones")

local MINUTES_PER_HOUR, MINUTES_PER_DAY, SECONDS_PER_MINUTE = 60, 1440, 60
local NOON = 12
local NUMBER = Lexicon.KIND.NUMBER

-- How many words a name holds at most: a Chinese or a Japanese sign is one.
local LONGEST_NAME = 12
-- What is left of a word without its ending is no shorter, in letters.
local SHORTEST_STEM = 2
-- What a clock asked for costs beside an hour: « 15 h en heure de New York » is one word.
local ASKED_COST = 0.5

-- What an item of a question about the hour is, beside the numbers.
local KIND = { PLACE = "place", HERE = "here", TO = "to", AT = "at", CLOCK = "clock", HOURS = "hours",
	MINUTES = "minutes", COLON = "colon", HALF = "half", NAMED = "named", PAST = "past" }

-- What places.json says of a place.
local ZONE, COUNTRY = 1, 2

-- The lists of time_words.json that hold a word of the hour.
local LISTS = { to = KIND.TO, at = KIND.AT, here = KIND.HERE, clock = KIND.CLOCK, hours = KIND.HOURS, minutes = KIND.MINUTES }
local TELLING = { "clock", "hours", "noon", "midnight" }
local COLON = ":"





-- =======================
-- =======================
-- ======= 1/ Data =======
-- =======================
-- =======================

--- The first tokens of the words that tell a question about the hour.
local function telling_of(lexicon, languages)
	local telling = { [COLON] = true }
	local function tell(words)
		for _, word in ipairs(words) do telling[lexicon:key(word):match("^%S+")] = true end
	end
	for _, language in ipairs(languages) do
		for _, list in ipairs(TELLING) do tell(language.words[list]) end
		tell(language.names.hours.am)
		tell(language.names.hours.pm)
		tell(language.words.am)
		tell(language.words.pm)
	end
	return telling
end

--- Puts the words of the hour into the lexicon.
local function add_words(lexicon, language)
	local words, hours = language.words, language.names.hours
	local says = {}
	for list, kind in pairs(LISTS) do
		for _, word in ipairs(words[list]) do
			says[word] = true
			lexicon:add(word, { kind = kind, rank = 0 })
		end
	end
	-- A word that says something is never read as saying nothing.
	for _, fillers in ipairs({ language.fillers, words.fillers }) do
		local silent = {}
		for _, word in ipairs(fillers) do
			if not says[word] then silent[#silent + 1] = word end
		end
		lexicon:add_fillers(silent)
	end
	for word, minutes in pairs(words.past) do lexicon:add(word, { kind = KIND.PAST, rank = 0, value = minutes }) end
	for _, word in ipairs(words.noon) do lexicon:add(word, { kind = KIND.NAMED, rank = 0, value = NOON }) end
	for _, word in ipairs(words.midnight) do lexicon:add(word, { kind = KIND.NAMED, rank = 0, value = 0 }) end
	for value, lists in pairs({ [0] = { hours.am, words.am }, [NOON] = { hours.pm, words.pm } }) do
		for _, list in ipairs(lists) do
			for _, word in ipairs(list) do lexicon:add(word, { kind = KIND.HALF, rank = 0, value = value }) end
		end
	end
end

--- How many letters a text holds.
local function utf8_size(text)
	local _, count = text:gsub("[^\128-\191]", "")
	return count
end

--- The spellings a word of a question may have in a name: as typed, without the word glued
--- before it, « בטוקיו », and with the end its name has, « w Londynie ».
local function spellings_of(word, languages)
	local spellings, letters = { word }, utf8_size(word)
	for _, language in ipairs(languages) do
		for _, glued in ipairs(language.glued or {}) do
			if #word > #glued and word:sub(1, #glued) == glued then spellings[#spellings + 1] = word:sub(#glued + 1) end
		end
		for ending, name_endings in pairs(language.endings) do
			if #word > #ending and letters - utf8_size(ending) >= SHORTEST_STEM and word:sub(-#ending) == ending then
				for _, name_ending in ipairs(name_endings) do spellings[#spellings + 1] = word:sub(1, -#ending - 1) .. name_ending end
			end
		end
	end
	return spellings
end

--- The finder of the places (lexicon.lua's add_finder).
--- @param data table places.json.
local function finder_of(data, languages)
	local finder = {}
	local entries, words = {}, nil

	local function entry_of(key)
		entries[key] = entries[key] or { kind = KIND.PLACE, id = key, rank = 0 }
		return entries[key]
	end

	local function key_of(name)
		for _, language in ipairs(languages) do
			if language.names.index[name] then return language.names.index[name] end
		end
		return nil
	end

	function finder.find(tokens, at, found)
		local signed = data.signs[tokens[at].typed]
		if signed then found(1, entry_of(signed)) end
		-- Every spelling of the words so far.
		local names, seen = { "" }, {}
		for length = 1, LONGEST_NAME do
			local token = tokens[at + length - 1]
			if token == nil or token.number then return end
			local longer = {}
			for _, spelling in ipairs(spellings_of(token.fold, languages)) do
				for _, name in ipairs(names) do longer[#longer + 1] = (name == "" and "" or name .. " ") .. spelling end
			end
			names = longer
			for _, name in ipairs(names) do
				local key = key_of(name)
				if key and not seen[length .. key] then
					seen[length .. key] = true
					found(length, entry_of(key))
				end
			end
		end
	end

	function finder.each_word(with)
		if words == nil then
			words = {}
			for _, language in ipairs(languages) do
				for name in pairs(language.names.index) do
					for word in name:gmatch("%S+") do words[word] = true end
				end
			end
		end
		for word in pairs(words) do with(word) end
	end

	function finder.has_word(word)
		if data.signs[word:upper()] then return true end
		finder.each_word(function() end)
		for _, spelling in ipairs(spellings_of(word, languages)) do
			if words[spelling] then return true end
		end
		return false
	end

	return finder
end

--- What the questions about the hour need, its places read when `lexicon` is asked.
--- @param read_places function() -> places.json.
--- @param lexicon table Without a word yet.
--- @param languages table For each language read { words, names, glued, fillers }, the user's first.
--- @return table rule { telling, lexicon }
function M.prepare(read_places, lexicon, languages)
	local rule = { languages = languages, telling = telling_of(lexicon, languages), is_place_first = languages[1].words.place_first }
	for _, language in ipairs(languages) do
		add_words(lexicon, language)
		-- The names are looked up as they are folded, « київ » as « киів ».
		language.endings = {}
		for ending, name_endings in pairs(language.words.endings) do
			local folded = {}
			for index, name_ending in ipairs(name_endings) do folded[index] = lexicon:key(name_ending) end
			language.endings[lexicon:key(ending)] = folded
		end
	end
	lexicon:add(COLON, { kind = KIND.COLON, rank = 0 })
	--- The lexicon with the places in it.
	function rule.lexicon()
		if rule.places == nil then
			local data = read_places()
			rule.zones, rule.places = data.zones, data.places
			lexicon:add_finder(finder_of(data, languages))
		end
		return lexicon
	end
	return rule
end

--- Whether a question holds a word of the hour.
function M.is_asked(rule, tokens)
	for _, token in ipairs(tokens) do
		if rule.telling[token.fold] then return true end
	end
	return false
end





-- ==========================
-- ==========================
-- ======= 2/ Meaning =======
-- ==========================
-- ==========================

local function kind_at(items, at) return items[at] and items[at].kind end

--- The hour or the minutes a number is typed as: « 9 », « 09 », never « 9,5 ».
local function whole(item, limit, digits)
	if item == nil or item.kind ~= NUMBER or not (item.typed or ""):match(digits) then return nil end
	return item.value < limit and item.value or nil
end

--- The hours and the minutes of « 15:30 », « 15 h 30 min » from their first number.
--- @return number|nil hours, number minutes, number at Past them, boolean is_told Whether a
---   sign says that they are an hour.
local function digits_at(items, at)
	-- « 15.30 Uhr »
	local hours, minutes = (items[at].typed or ""):match("^(%d%d?)%.(%d%d)$")
	if hours then return tonumber(hours), tonumber(minutes), at + 1, false end
	hours = whole(items[at], 24, "^%d%d?$")
	if hours == nil then return nil, 0, at, false end
	local sign = kind_at(items, at + 1)
	if sign ~= KIND.COLON and sign ~= KIND.HOURS then return hours, 0, at + 1, false end
	minutes = whole(items[at + 2], MINUTES_PER_HOUR, "^%d%d$")
	if minutes == nil then return sign == KIND.HOURS and hours or nil, 0, at + 2, true end
	at = at + 3
	if kind_at(items, at) == KIND.MINUTES then at = at + 1 end
	return hours, minutes, at, true
end

-- What reads one hour: { items, at, half, is_told }, at moved past what it takes.
local Hour = {}
Hour.__index = Hour

--- Moves past an item of this kind.
--- @return any|nil value That of the item, true when it has none; nil when none stands here.
function Hour:takes(kind)
	if kind_at(self.items, self.at) ~= kind then return nil end
	self.at = self.at + 1
	return self.items[self.at - 1].value or true
end

function Hour:take_half() self.half = self.half or self:takes(KIND.HALF) or nil end

function Hour:take_sign() self.is_told = self:takes(KIND.HOURS) ~= nil or self.is_told end

--- The hour of the day that « 3 » is in the half it is said with.
--- @return number|nil
function Hour:of_day(hours)
	if self.half == nil then return self.is_told and hours < 24 and hours or nil end
	if hours > NOON or hours == 0 then return nil end
	return hours % NOON + self.half
end

--- @return table|nil hour { minute, is_halved }
function Hour:read()
	-- « 下午3点 », « kl 15 »
	self:take_half()
	self:take_sign()
	self:take_half()
	local named = self.half == nil and not self.is_told and self:takes(KIND.NAMED)
	if named then return { minute = named * MINUTES_PER_HOUR } end
	if kind_at(self.items, self.at) ~= NUMBER then return nil end
	local hours, minutes, after, is_signed = digits_at(self.items, self.at)
	if hours == nil or minutes >= MINUTES_PER_HOUR then return nil end
	self.at, self.is_told = after, self.is_told or is_signed
	self:take_sign()
	-- « 15 h et demie », « 3時半 »
	local past = minutes == 0 and self:takes(KIND.PAST)
	if past then self.is_told, minutes = true, past end
	self:take_half()
	hours = self:of_day(hours)
	return hours and { minute = hours * MINUTES_PER_HOUR + minutes, is_halved = self.half ~= nil }
end

--- The places and the hour of a question.
--- @return table|nil parts { hour, hour_at, asks, places = array of { id, link, at, is_asked } }
local function parts_of(items)
	local parts, at, link, is_asked = { places = {} }, 1, nil, false
	while items[at] do
		local item, kind = items[at], items[at].kind
		if kind == KIND.TO or kind == KIND.AT then
			-- « à l'heure de » says more than the « à » before it.
			link, at = link == KIND.TO and link or kind, at + 1
		elseif kind == KIND.PLACE or kind == KIND.HERE then
			table.insert(parts.places, { id = item.id, is_here = kind == KIND.HERE, link = link, at = at, is_asked = is_asked })
			link, at, is_asked = nil, at + 1, false
		elseif kind == KIND.CLOCK then
			-- « 15 h, heure de Paris » says whose hour it is, and « 15 h à Paris, quelle heure à
			-- New York » asks for one.
			is_asked = at ~= parts.hour_end or #parts.places > 0
			parts.asks, link, at = true, nil, at + 1
		else
			local reader = setmetatable({ items = items, at = at, is_told = false }, Hour)
			local hour = reader:read()
			if hour == nil or parts.hour then return nil end
			parts.hour, parts.hour_at, parts.hour_end, link, at = hour, at, reader.at, nil, reader.at
			is_asked = false
		end
	end
	return parts
end

--- « Paris 15 h New York »: which place the hour between two is of; nothing says it, but
--- « à » before one of them.
--- @return table|nil from, table|nil to
local function ends_around(parts, first, second, is_place_first)
	if first.link and not second.link then return second, first end
	-- « Seattle à 18 h d'ici » may be either.
	if second.link and not first.link then return not second.is_here and first or nil, second end
	if is_place_first then return first, second end
	return parts.asks and first.link and second or nil, first
end

--- Which of two places the hour is of.
--- @param is_place_first boolean Whether the language names the place before its hour.
--- @return table|nil from, table|nil to From is nil when nothing says it.
local function ends_of(parts, is_place_first)
	local first, second = parts.places[1], parts.places[2]
	if (first.link == KIND.TO) ~= (second.link == KIND.TO) then
		if first.link == KIND.TO then return second, first end
		return first, second
	end
	if first.is_asked ~= second.is_asked then
		if first.is_asked then return second, first end
		return first, second
	end
	if first.at < parts.hour_at and second.at > parts.hour_at then return ends_around(parts, first, second, is_place_first) end
	-- « à New York Paris 15 h »: the hour touches its place.
	if second.at < parts.hour_at and first.link and not second.link then return second, first end
	return first, second
end

--- What one place is asked for: the hour it is there, that of an hour of here, or here at
--- an hour of it.
--- @return table|nil from, table|nil to A side is here where it is nil; both when it is nothing.
local function ends_of_one(parts, place)
	if place.is_here or not (parts.hour or parts.asks) then return nil, nil end
	if parts.hour == nil or place.link == KIND.TO then return nil, place end
	return place, nil
end

--- What two places are asked for.
--- @return table|nil from, table|nil to As ends_of_one.
local function ends_of_two(parts, is_place_first)
	if parts.hour == nil then return nil, nil end
	local from, to = ends_of(parts, is_place_first)
	if from == nil or from.id == to.id then return nil, nil end
	return from, to
end

--- The meaning of an hour of `from` asked in `to`.
local function described(parts, from, to)
	local is_double = parts.hour and parts.asks and #parts.places == 1
	return { id = table.concat({ parts.hour and parts.hour.minute or "now", from or "here", to or "here" }, " "),
		rank = 0, cost = is_double and ASKED_COST or 0, hour = parts.hour, from = from, to = to }
end

--- What the items ask.
--- @return table|nil meaning { id, rank, cost, hour, from, to } A side is here where it is nil.
--- @param rule table Of M.prepare.
function M.meaning(items, rule)
	local parts = parts_of(items)
	local count = parts and #parts.places or 0
	local from, to
	if count == 1 then from, to = ends_of_one(parts, parts.places[1])
	elseif count == 2 then from, to = ends_of_two(parts, rule.is_place_first) end
	if from == nil and to == nil then return nil end
	return described(parts, from and from.id, to and to.id)
end





-- =========================
-- =========================
-- ======= 3/ Answer =======
-- =========================
-- =========================

--- The clock of the computer.
M.SYSTEM_CLOCK = {
	--- @return number minutes Since 1970 in UTC.
	now = function() return Civil.floor_div(HostZone.now(), SECONDS_PER_MINUTE) end,
	--- @param instant number Minutes since 1970 in UTC.
	--- @return number minutes East of UTC.
	offset_at = function(instant)
		local wall = HostZone.local_fields(instant * SECONDS_PER_MINUTE)
		return Civil.days_from_civil(wall.year, wall.month, wall.day) * MINUTES_PER_DAY + wall.hour * MINUTES_PER_HOUR + wall.min
			- instant
	end,
}

--- Writes an hour as the language does.
local function written_hour(minute, is_halved, hours)
	local hour, minutes = Civil.floor_div(minute, MINUTES_PER_HOUR), minute % MINUTES_PER_HOUR
	local twelve = hour % NOON
	local signs = {
		HH = string.format("%02d", hour), H = tostring(hour), h = tostring(twelve == 0 and NOON or twelve), K = tostring(twelve),
		mm = string.format("%02d", minutes), a = hour < NOON and hours.shown.am or hours.shown.pm,
	}
	local written = {}
	for index, part in ipairs(is_halved and hours.half_pattern or hours.pattern) do written[index] = signs[part] or part end
	return table.concat(written)
end

--- How the offer names a place: « New York, États-Unis ».
local function name_of(rule, key)
	local place = rule.places[key]
	if place == nil then return rule.languages[1].words.here[1] end
	local function named(id)
		for _, language in ipairs(rule.languages) do
			if language.names.names[id] then return language.names.names[id] end
		end
		return id
	end
	local country = place[COUNTRY]
	return named(key) .. (country and ", " .. named(country) or "")
end

--- The hour asked for.
--- @param clock table Of M.SYSTEM_CLOCK.
--- @return string answer « 09:00 », « 01:00 (demain) »
--- @return string shown The places read: « Paris, France → New York, États-Unis ».
function M.answer(meaning, rule, clock)
	local function offsets(key)
		local place = rule.places[key]
		if place == nil then return clock.offset_at end
		return function(instant) return Zones.offset_at(rule.zones[place[ZONE]], instant) end
	end
	local from, to = offsets(meaning.from), offsets(meaning.to)
	local instant = clock.now()
	local today = Civil.floor_div(instant + from(instant), MINUTES_PER_DAY)
	if meaning.hour then instant = Zones.instant_of(today * MINUTES_PER_DAY + meaning.hour.minute, from) end
	local wall = instant + to(instant)
	local hours = rule.languages[1].names.hours
	local day = Civil.floor_div(wall, MINUTES_PER_DAY)
	local answer = written_hour(wall - day * MINUTES_PER_DAY, meaning.hour and meaning.hour.is_halved, hours)
	if day ~= today then answer = answer .. " (" .. hours.days[tostring(day - today)] .. ")" end
	if meaning.hour == nil then return answer, name_of(rule, meaning.to) end
	return answer, name_of(rule, meaning.from) .. " → " .. name_of(rule, meaning.to)
end

-- What the Windows port reads in time_words.json; a test holds the two together.
M.RULE = { longest_name = LONGEST_NAME, shortest_stem = SHORTEST_STEM, asked_cost = ASKED_COST, telling = TELLING }

return M
