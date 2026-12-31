--- common/metrics/engine/view/widgets/widget_host.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, What The Language Provides (Shared)
--- DESCRIPTION:
--- The few operations on numbers, texts and lists the engine of the widgets needs and
--- that Lua and AutoHotkey each do their own way. codegen-widgets.cjs reads the
--- annotations here to check them, then calls the functions of the same names in
--- windows/metrics/engine/view/widgets/widget_host.ahk. A list counts from 1.
--- ==============================================================================

local M = {}

local Texts = nil

--- @param stored string
--- @return string
local function as_stored(stored)
	return stored
end

-- What only the system knows; each hands its own.
local System = { shortcut = as_stored, application = as_stored }

--- Hands where the texts of the interface come from.
--- @param get function|nil (key) -> text; nil for none any more.
M.set_texts = function(get)
	Texts = get
end

--- Hands what the system knows of shortcuts and of applications.
--- @param shortcut function|nil (stored) -> text
--- @param application function|nil (stored) -> text
M.set_system = function(shortcut, application)
	System = { shortcut = shortcut or as_stored, application = application or as_stored }
end

--- A screen whose lengths are logical pixels already, as macOS and GTK give them.
--- @param name string
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @return table { name, zoom in percent, area }
M.screen = function(name, x, y, w, h)
	return { name = name, zoom = 100, area = { x = x, y = y, w = w, h = h } }
end

--- A quotient without its remainder, of two numbers that are not negative.
--- @param number integer
--- @param by integer
--- @return integer
function M.divide(number, by)
	return math.floor(number / by)
end

--- A number as text, no separator in it.
--- @param number integer
--- @return string
function M.digits(number)
	return ("%d"):format(number)
end

--- A shortcut as it is stored (« cmd+shift+c »), written for this system.
--- @param stored string
--- @return string
function M.shortcut(stored)
	return System.shortcut(stored)
end

--- The name of an application as the user knows it, from the one it is stored under.
--- @param stored string
--- @return string
function M.application(stored)
	return System.application(stored)
end

--- A text of the interface.
--- @param key string
--- @return string
function M.text(key)
	return assert(Texts, "desktop widgets: nobody gave the texts")(key)
end

--- A text with each {name} replaced: names and values follow one another.
--- @param text string
--- @param pairs_of list<string>
--- @return string
function M.fill(text, pairs_of)
	for i = 1, #pairs_of, 2 do
		local value = pairs_of[i + 1]:gsub("%%", "%%%%")
		text = text:gsub("{" .. pairs_of[i] .. "}", value)
	end
	return text
end

--- A number that is not negative from its text, or minus one when the text is none.
--- @param text string
--- @return integer
function M.to_number(text)
	if #text > 15 or not text:match("^%d+$") then return -1 end
	return math.floor(tonumber(text))
end

--- @param text string
--- @param separator string One character.
--- @return list<string>
function M.split(text, separator)
	local out = {}
	for part in (text .. separator):gmatch("([^" .. separator .. "]*)" .. separator) do out[#out + 1] = part end
	return out
end

--- @param parts list<string>
--- @param separator string
--- @return string
function M.join(parts, separator)
	return table.concat(parts, separator)
end

--- A text as JSON writes it, between quotes.
--- @param text string
--- @return string
function M.quote(text)
	return '"' .. text:gsub('[%z\1-\31"\\\127]', function(char) return ("\\u%04x"):format(char:byte()) end) .. '"'
end

--- A number written with the separator of thousands of the language.
--- @param number integer
--- @param thousand string A thousand as the language writes it: what is between its 1 and its zeros separates.
--- @return string
function M.grouped(number, thousand)
	local separator = thousand:match("^1(.*)000$")
	local text = ("%d"):format(number)
	local out = {}
	for part in text:reverse():gmatch("%d%d?%d?") do table.insert(out, 1, part:reverse()) end
	return table.concat(out, separator)
end

--- @param list list<T>
--- @param at integer
--- @return T
function M.item(list, at)
	return assert(list[at], "desktop widgets: no such place in a list")
end

--- @param list list<T>
--- @param at integer
function M.remove(list, at)
	table.remove(list, at)
end

--- @param list list<T>
--- @param item T
function M.add(list, item)
	list[#list + 1] = item
end

return M
