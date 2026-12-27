--- _shared/dictionary/engine/words/rules.lua

--- ==============================================================================
--- MODULE: Words In Context, Rules (Shared)
--- DESCRIPTION:
--- The numbers of context.toml the engine decides with (Rules.java). The file
--- has only tables of whole numbers, lists of words and inline tables of
--- strengths, so this reads those and refuses a missing number instead of
--- guessing one.
--- ==============================================================================

local M = {}
local Rules = {}
Rules.__index = Rules

--- How much an aid does; the user's choice, beside its own switch.
M.STRENGTHS = { quiet = true, normal = true, eager = true }

local function trim(text)
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Java's String.split on one character: the empty texts at the end are dropped.
local function split(text, sign)
	local out = {}
	local from = 1
	while true do
		local at = text:find(sign, from, true)
		if not at then
			out[#out + 1] = text:sub(from)
			break
		end
		out[#out + 1] = text:sub(from, at - 1)
		from = at + 1
	end
	while #out > 0 and out[#out] == "" do out[#out] = nil end
	return out
end
M.split = split

--- Reads context.toml.
--- @param toml string
--- @return table
function M.new(toml)
	local self = setmetatable({ values = {} }, Rules)
	local values = self.values
	local tbl = ""
	for raw in (toml .. "\n"):gmatch("([^\n]*)\n") do
		local line = trim(raw)
		if line ~= "" and line:sub(1, 1) ~= "#" then
			if line:sub(1, 1) == "[" then
				tbl = line:sub(2, -2)
			else
				local equals = line:find("=", 1, true)
				if not equals then error("context.toml: « " .. line .. " »", 2) end
				local key = tbl .. "." .. trim(line:sub(1, equals - 1))
				local value = trim(line:sub(equals + 1))
				if value:sub(1, 1) ~= "{" then
					values[key] = value
				else
					for _, pair in ipairs(split(value:sub(2, -2), ",")) do
						local sides = split(pair, "=")
						values[key .. "." .. trim(sides[1])] = trim(sides[2])
					end
				end
			end
		end
	end
	return self
end

function Rules:text(key)
	local value = self.values[key]
	if value == nil then error("context.toml: " .. key .. " is missing", 2) end
	return value
end

--- A whole number, for instance « ranking.fallback_cost »; with a strength, the number it stands for.
--- @param key string
--- @param strength string|nil
--- @return integer
function Rules:number(key, strength)
	local text = self:text(strength and (key .. "." .. strength) or key)
	local value = text:match("^[+-]?%d+$") and tonumber(text)
	if not value then error("context.toml: " .. key .. " is no whole number", 2) end
	return math.floor(value)
end

--- A whole number a language may leave out, 0 then.
function Rules:number_if_any(key)
	return self.values[key] ~= nil and self:number(key) or 0
end

--- Whether a number is given for a strength.
function Rules:has(key, strength)
	return self.values[key .. "." .. strength] ~= nil
end

--- A list of words, for instance « languages.fr.stock_names ».
--- @return table
function Rules:list(key)
	local list = self:text(key)
	local inside = list:sub(2, -2):gsub('"', ""):gsub(" ", "")
	if inside == "" then return {} end
	return split(inside, ",")
end

--- A list of texts that may hold spaces, empty when a language leaves it out.
--- @return table
function Rules:texts(key)
	if self.values[key] == nil then return {} end
	local list = trim(self:text(key))
	local inside = trim(list:sub(2, -2))
	if inside == "" then return {} end
	local texts = split(inside, ",")
	for i = 1, #texts do texts[i] = (trim(texts[i]):gsub('"', "")) end
	return texts
end

--- What stands before an apostrophe as a word of its own in a language.
function Rules:elisions(language)
	return self:list("languages." .. language .. ".elisions")
end

--- What a dot shortens without ending the sentence, in every language and in this one.
function Rules:shortened(language)
	local all = {}
	for _, text in ipairs(self:texts("sentence.shortened")) do all[#all + 1] = text end
	for _, text in ipairs(self:texts("languages." .. language .. ".shortened")) do all[#all + 1] = text end
	return all
end

return M
