--- tests/unit/platform/input/devices/test_keysym_alphabet.lua

--- ==============================================================================
--- MODULE: Keysym Names Without libxkbcommon
--- DESCRIPTION:
--- A machine without libxkbcommon still types: the built-in names cover ASCII,
--- the whole Latin-1 block and the signs European layouts put on a key. Each
--- name is compared with the character a person reads on that key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keysym = helpers.fresh_module("platform.input.keysym")
Keysym._set_xkb_for_test(false)

-- One "name character" pair per word group, as the protocol names them.
local ASCII = [[
exclam ! quotedbl " numbersign # dollar $ percent % ampersand & apostrophe ' quoteright '
parenleft ( parenright ) asterisk * plus + comma , minus - period . slash /
colon : semicolon ; less < equal = greater > question ? at @
bracketleft [ backslash \ bracketright ] asciicircum ^ underscore _ grave ` quoteleft `
braceleft { bar | braceright } asciitilde ~
]]

local LATIN_SIGNS = [[
exclamdown ¡ cent ¢ sterling £ currency ¤ yen ¥ brokenbar ¦ section § diaeresis ¨
copyright © ordfeminine ª guillemotleft « notsign ¬ registered ® macron ¯ degree °
plusminus ± twosuperior ² threesuperior ³ acute ´ mu µ paragraph ¶ periodcentered ·
cedilla ¸ onesuperior ¹ masculine º guillemotright » onequarter ¼ onehalf ½
threequarters ¾ questiondown ¿ multiply × division ÷
]]

local LATIN_LETTERS = [[
Agrave À Aacute Á Acircumflex Â Atilde Ã Adiaeresis Ä Aring Å AE Æ Ccedilla Ç
Egrave È Eacute É Ecircumflex Ê Ediaeresis Ë Igrave Ì Iacute Í Icircumflex Î Idiaeresis Ï
ETH Ð Ntilde Ñ Ograve Ò Oacute Ó Ocircumflex Ô Otilde Õ Odiaeresis Ö Oslash Ø
Ugrave Ù Uacute Ú Ucircumflex Û Udiaeresis Ü Yacute Ý THORN Þ ssharp ß
agrave à aacute á acircumflex â atilde ã adiaeresis ä aring å ae æ ccedilla ç
egrave è eacute é ecircumflex ê ediaeresis ë igrave ì iacute í icircumflex î idiaeresis ï
eth ð ntilde ñ ograve ò oacute ó ocircumflex ô otilde õ odiaeresis ö oslash ø
ugrave ù uacute ú ucircumflex û udiaeresis ü yacute ý thorn þ ydiaeresis ÿ
]]

local EUROPEAN = [[
EuroSign € OE Œ oe œ Ydiaeresis Ÿ Scaron Š scaron š Zcaron Ž zcaron ž
leftsinglequotemark ‘ rightsinglequotemark ’ leftdoublequotemark “ rightdoublequotemark ”
ellipsis … endash – emdash — dagger † permille ‰ minutes ′ seconds ″
]]

--- Checks every pair of a list and returns how many there were.
local function check(pairs_text)
	local count = 0
	for name, char in pairs_text:gmatch("(%S+) (%S+)") do
		helpers.assert_eq(Keysym.to_char(name), char, "the character of " .. name)
		count = count + 1
	end
	return count
end

helpers.describe("keysym names: the built-in alphabet", function()
	helpers.it("knows every ASCII sign by its name", function()
		-- 32 signs, and the two former names of the quotes.
		helpers.assert_eq(check(ASCII), 34)
		helpers.assert_eq(Keysym.to_char("space"), " ")
	end)

	helpers.it("knows the whole Latin-1 block", function()
		-- 96 characters, less the two no reader can see.
		helpers.assert_eq(check(LATIN_SIGNS) + check(LATIN_LETTERS), 94)
		helpers.assert_eq(Keysym.to_char("nobreakspace"), "\194\160")
		helpers.assert_eq(Keysym.to_char("hyphen"), "\194\173", "the soft hyphen, not the minus sign")
	end)

	helpers.it("knows the signs European layouts add", function()
		helpers.assert_eq(check(EUROPEAN), 19)
	end)

	helpers.it("reads every digit and unaccented letter as itself", function()
		for char in ("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"):gmatch(".") do
			helpers.assert_eq(Keysym.to_char(char), char)
		end
		for _, neighbour in ipairs({ "/", ":", "@", "[", "`", "{" }) do
			helpers.assert_eq(Keysym.to_char(neighbour), nil, neighbour .. " is no keysym name")
		end
	end)

	helpers.it("builds its names once, not at each character", function()
		Keysym.to_char("a")
		local encode, encoded = string.char, 0
		string.char = function(...) encoded = encoded + 1; return encode(...) end
		local ok, char = pcall(Keysym.to_char, "z")
		string.char = encode
		helpers.assert_eq({ ok, char }, { true, "z" })
		helpers.assert_eq(encoded, 1, "only the asked character is encoded")
	end)
end)

helpers.describe("keysym names: what is not a name", function()
	helpers.it("has no character for anything but a name", function()
		for _, value in ipairs({ "", 0x61, true, {}, "NoSymbol", "é" }) do
			helpers.assert_eq(Keysym.to_char(value), nil, "no character for " .. tostring(value))
		end
		helpers.assert_eq(Keysym.to_char(nil), nil)
	end)

	helpers.it("reads the Unicode spellings only when they are whole", function()
		local spellings = {
			{ "U41", "A" }, { "U20ac", "€" }, { "U1F600", "\240\159\152\128" },
			{ "0x1000041", "A" }, { "0x010020AC", "€" }, { "0x101F600", "\240\159\152\128" },
			{ "U20ACx", nil }, { "xU20AC", nil }, { "U", "U" }, { "0x10020acz", nil }, { "z0x10020ac", nil },
			{ "0x110FFFF", "\244\143\191\191" }, { "0x1110000", nil },
			-- A dead key, and the volume key, whose number only starts alike.
			{ "0xfe51", nil }, { "0x1008ff11", nil },
		}
		for index = 1, #spellings do
			helpers.assert_eq(Keysym.to_char(spellings[index][1]), spellings[index][2], spellings[index][1])
		end
	end)
end)

helpers.describe("keysym names: UTF-8", function()
	helpers.it("uses the shortest form at both ends of every length", function()
		local edges = {
			{ 0x00, "\0" }, { 0x7F, "\127" },
			{ 0x80, "\194\128" }, { 0x7FF, "\223\191" },
			{ 0x800, "\224\160\128" }, { 0xFFFF, "\239\191\191" },
			{ 0x10000, "\240\144\128\128" }, { 0x10FFFF, "\244\143\191\191" },
			-- Every byte of the longest form carries its own six bits.
			{ 0x5D7C3, "\241\157\159\131" },
			-- The first code point whose first byte changes.
			{ 0x3FFFF, "\240\191\191\191" }, { 0x40000, "\241\128\128\128" },
		}
		for _, edge in ipairs(edges) do
			helpers.assert_eq(Keysym.utf8_encode(edge[1]), edge[2], string.format("U+%04X", edge[1]))
		end
	end)

	helpers.it("encodes nothing that is not a code point", function()
		for _, value in ipairs({ -1, -0.5, 1 / 0, "65", "x", true, {} }) do
			helpers.assert_eq(Keysym.utf8_encode(value), nil, "no encoding for " .. tostring(value))
		end
		helpers.assert_eq(Keysym.utf8_encode(nil), nil)
	end)
end)
