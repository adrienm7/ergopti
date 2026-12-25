--- tests/unit/layouts/engine/test_xkb_rmlvo_sources.lua

--- ==============================================================================
--- MODULE: Session Layout Names, the odd spellings of each source
--- DESCRIPTION:
--- The names these parsers answer reach a shell command and compile the only
--- keymap of an LTS session, so each case is one text a desktop, a person's
--- editor or a stale setting leaves behind, with the whole descriptor it must
--- give: a name outside XKB's alphabet never gets through, an unusable layout
--- answers nil so the next source is asked, and an unusable variant or option
--- list falls back to the layout's default instead of losing the layout.
--- ==============================================================================

local helpers = require("tests.helpers")

local Rmlvo = require("layouts.engine.xkb_rmlvo")
local unpack = table.unpack or unpack

--- Runs a table of cases { name, args, expected descriptor or nil }.
local function run(parse, source, cases)
	for _, case in ipairs(cases) do
		helpers.it(case[1], function()
			local expected = case[3]
			if expected ~= nil then
				expected = { layout = expected[1], variant = expected[2], options = expected[3], source = source }
			end
			helpers.assert_eq(parse(unpack(case[2], 1, 2)), expected)
		end)
	end
end

helpers.describe("xkb_rmlvo: GNOME sources, odd spellings", function()
	run(Rmlvo.parse_gnome, "gnome", {
		{ "reads a tuple printed with spaces", { "[( 'xkb' , 'fr' )]", "[]" }, { "fr", "", "" } },
		{ "trims the names", { "[('xkb', ' fr + oss ')]", "['  caps:escape ']" }, { "fr", "oss", "caps:escape" } },
		{ "drops a variant outside the XKB alphabet", { "[('xkb', 'fr+oss;reboot')]", nil }, { "fr", "", "" } },
		{ "drops a variant with a second plus", { "[('xkb', 'fr+oss+x')]", nil }, { "fr", "", "" } },
		{ "refuses a layout outside the XKB alphabet", { "[('xkb', 'fr;reboot')]", nil }, nil },
		{ "refuses a layout that only starts well", { "[('xkb', 'fr$(id)+oss')]", nil }, nil },
		{ "refuses an empty layout", { "[('xkb', '')]", nil }, nil },
		{ "keeps dashes and underscores", { "[('xkb', 'my_lay-out+a_b-c')]", "['a_b-c:d-e_f']" },
			{ "my_lay-out", "a_b-c", "a_b-c:d-e_f" } },
		{ "drops options outside the XKB alphabet, keeping the layout",
			{ "[('xkb', 'fr')]", "['caps:escape', 'x;reboot']" }, { "fr", "", "" } },
		{ "answers nil for sources that were not read", { nil, nil }, nil },
		{ "answers nil when only IBus engines are listed", { "[('ibus', 'mozc-jp')]", nil }, nil },
	})
end)

helpers.describe("xkb_rmlvo: kxkbrc, odd spellings", function()
	run(Rmlvo.parse_kxkbrc, "kxkbrc", {
		{ "reads only the [Layout] section",
			{ "[Other]\nLayoutList=de\nUse=false\n[Layout]\nLayoutList=fr\nUse=true\n[Next]\nLayoutList=us\nUse=false\n" },
			{ "fr", "", "" } },
		{ "takes no Use from another section", { "[Other]\nUse=true\n[Layout]\nLayoutList=fr\n" }, nil },
		{ "takes no list from before the first section", { "LayoutList=de\nUse=true\n" }, nil },
		{ "accepts spaces around the section, the key and the value",
			{ "  [Layout]  \n  LayoutList = fr , us \n Use = true \n VariantList = oss ,\n Options = caps:escape \n" },
			{ "fr", "oss", "caps:escape" } },
		{ "reads a last line without a line feed", { "[Layout]\nLayoutList=fr\nUse=true" }, { "fr", "", "" } },
		{ "skips an empty first layout slot", { "[Layout]\nUse=true\nLayoutList= , fr\n" }, { "fr", "", "" } },
		{ "answers nil for an empty list", { "[Layout]\nUse=true\nLayoutList=\n" }, nil },
		{ "answers nil when the list is absent", { "[Layout]\nUse=true\n" }, nil },
		{ "ignores a line that sets nothing", { "[Layout]\n# LayoutList=de\n\nUse=true\nLayoutList=fr\n" }, { "fr", "", "" } },
	})
end)

helpers.describe("xkb_rmlvo: localectl, odd spellings", function()
	run(Rmlvo.parse_localectl, "localectl", {
		{ "skips an empty first layout slot", { "X11 Layout: , fr\nX11 Options:  caps:escape \n" }, { "fr", "", "caps:escape" } },
		{ "refuses a layout that is only separators", { "X11 Layout: ,\n" }, nil },
		{ "answers nil when nothing was read", { nil }, nil },
	})
end)

helpers.describe("xkb_rmlvo: keyboard defaults, odd spellings", function()
	run(Rmlvo.parse_keyboard_defaults, "keyboard-defaults", {
		{ "reads bare words and their trailing comment",
			{ "  XKBLAYOUT=fr # chosen\nXKBVARIANT=oss\nXKBOPTIONS=caps:escape" }, { "fr", "oss", "caps:escape" } },
		{ "keeps a hash glued to a bare word, which then names no layout", { "XKBLAYOUT=fr#x\n" }, nil },
		{ "keeps the earlier value over a quote that never closes",
			{ 'XKBLAYOUT="fr"\nXKBLAYOUT="us\n' }, { "fr", "", "" } },
		{ "keeps the earlier value over text glued to the closing quote",
			{ 'XKBLAYOUT="fr"\nXKBLAYOUT="us"x\n' }, { "fr", "", "" } },
		{ "reads a comment one space after the closing quote", { 'XKBLAYOUT="fr" #x\n' }, { "fr", "", "" } },
		{ "reads a quote of the other kind as part of the value", { "XKBLAYOUT=\"fr'\"\n" }, nil },
		{ "takes the first layout with its own variant slot",
			{ 'XKBLAYOUT="fr,us"\nXKBVARIANT="oss,intl"\n' }, { "fr", "oss", "" } },
		{ "skips the blank slots before the first layout", { 'XKBLAYOUT=", ,fr"\n' }, { "fr", "", "" } },
		{ "lets a later empty value clear an earlier one",
			{ 'XKBLAYOUT="fr"\nXKBVARIANT="oss"\nXKBVARIANT=""\n' }, { "fr", "", "" } },
		{ "answers nil for an empty layout", { 'XKBLAYOUT=""\nXKBVARIANT="oss"\n' }, nil },
		{ "answers nil when the file sets no layout", { "BACKSPACE=guess\n" }, nil },
		{ "answers nil when nothing was read", { nil }, nil },
	})
end)

helpers.describe("xkb_rmlvo: the environment and the command", function()
	helpers.it("reads the process environment by default", function()
		local saved = os.getenv
		local values = { XKB_DEFAULT_LAYOUT = " fr ", XKB_DEFAULT_OPTIONS = "caps:escape" }
		os.getenv = function(name) return values[name] end
		local ok, found = pcall(Rmlvo.from_env)
		os.getenv = saved
		helpers.assert_true(ok, found)
		helpers.assert_eq(found, { layout = "fr", variant = "", options = "caps:escape", source = "env" })
	end)

	helpers.it("leaves an absent variant and options out of the command, and keeps both when set", function()
		helpers.assert_eq(Rmlvo.compile_command({ layout = "de" }),
			"/usr/bin/xkbcli compile-keymap --layout de 2>/dev/null")
		helpers.assert_eq(Rmlvo.compile_command({ layout = "fr", variant = "oss", options = "a:b,c:d" }),
			"/usr/bin/xkbcli compile-keymap --layout fr --variant oss --options a:b,c:d 2>/dev/null")
	end)
end)
