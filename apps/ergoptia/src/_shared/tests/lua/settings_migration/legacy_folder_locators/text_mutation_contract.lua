--- _shared/tests/lua/settings_migration/legacy_folder_locators/text_mutation_contract.lua

--- ==============================================================================
--- MODULE: Legacy Folder Locators Text Contract
--- DESCRIPTION:
--- After the folders moved, the text that names them must follow. Compares the
--- exact paths.toml text written for each spelling a user may have, and the exact
--- file operations of its publication under every refusal.
--- ==============================================================================

local helpers

local Migration = require("settings.engine.migration.legacy_folder_migration_core")
local fixture = require("tests.lua.settings_migration.legacy_folder_locators.fixture")
local KEY, FILE, BACKUP, FILE_STAGE = fixture.KEY, fixture.FILE, fixture.BACKUP, fixture.FILE_STAGE
local BACKUP_STAGE, OLD_TEXT, NEW_TEXT, REWRITES = fixture.BACKUP_STAGE, fixture.OLD_TEXT, fixture.NEW_TEXT, fixture.REWRITES
local files_fixture, error_of = fixture.files_fixture, fixture.error_of





--- Rewrites one text with the default rule, or with the given one(s).
local function rewrite(text, rule, ...)
	rule = rule or {}
	return Migration.rewrite_paths_text(text, { {
		key = rule.key or KEY, old = rule.old or { "/h/old" }, new = rule.new or "/h/new",
		under = rule.under, renamed = rule.renamed }, ... })
end

--- The value a text holds after its rewrite, or nil when nothing changed.
local function rewritten_value(value, rule)
	local text = rewrite(KEY .. ' = "' .. value .. '"\n', rule)
	if text == nil then return nil end
	return (assert(text:match('^ConfigDirPath = "(.*)"\n$'), text))
end





-- =====================================
-- =====================================
-- ======= 1/ Reading paths.toml =======
-- =====================================
-- =====================================

--- The value of `Key` spelled as `source` on its line.
local function value_of(source) return Migration.paths_value("Key = " .. source, "Key") end

--- Registers the cases of "reading paths.toml".
local function cases_reading_paths_toml()
	helpers.it("returns the first assignment of the key, whatever surrounds it", function()
		local text = '# Key = "comment"\n\nOther = "o"\n\t Key="first" # note\nKey = "second"\n'
		helpers.assert_eq(Migration.paths_value(text, "Key"), "first")
		helpers.assert_eq(Migration.paths_value(text, "Other"), "o")
		helpers.assert_eq(Migration.paths_value(text, "Absent"), nil)
		helpers.assert_eq(Migration.paths_value("", "Key"), nil)
		helpers.assert_eq(Migration.paths_value('Key = ""', "Key"), "", "an empty value is a value")
		helpers.assert_eq(error_of(Migration.paths_value, nil, "Key"), "paths.toml text must be a string")
	end)

	helpers.it("reads bare and quoted keys", function()
		helpers.assert_eq(Migration.paths_value('a-b_9 = "v"', "a-b_9"), "v")
		helpers.assert_eq(Migration.paths_value('"Key" = "v"', "Key"), "v")
		helpers.assert_eq(Migration.paths_value("  'Key'\t=\t'v'", "Key"), "v")
		helpers.assert_eq(Migration.paths_value('"K\\u0065y" = "v"', "Key"), "v")
		helpers.assert_eq(Migration.paths_value('"Key = "v"', "Key"), nil, "an unclosed key")
		helpers.assert_eq(Migration.paths_value('Key "v"', "Key"), nil, "no equals sign")
	end)

	helpers.it("decodes every escape of a basic string and none of a literal one", function()
		helpers.assert_eq(value_of([["a\b\t\n\f\r\"\\z"]]), 'a\b\t\n\f\r"\\z')
		helpers.assert_eq(value_of([['a\b\\"z' # 'x']]), [[a\b\\"z]])
		helpers.assert_eq(value_of([["a" # "b"]]), "a")
		helpers.assert_eq(value_of("''"), "")
	end)

	helpers.it("reads no value where the boot reader refuses one", function()
		for _, source in ipairs({ "5", "", "bare", 'bare"',  '"open', "'open", "'", '"', '"end\\', [["\q"]], [["\x41"]],
			[["\u00G1"]], [["\u 041"]], [["\u41"]], [["\U0041"]] }) do
			helpers.assert_eq(value_of(source), nil, source)
		end
	end)

	helpers.it("decodes a code point to its UTF-8 bytes at every length", function()
		local cases = {
			{ [["\u0000"]], "\0" }, { [["\u0001"]], "\1" }, { [["\u007F"]], "\127" }, { [["\u0080"]], "\194\128" },
			{ [["\u00e9"]], "\195\169" }, { [["\u07FF"]], "\223\191" }, { [["\u0800"]], "\224\160\128" },
			{ [["\u20AC"]], "\226\130\172" }, { [["\uD7FF"]], "\237\159\191" }, { [["\uE000"]], "\238\128\128" },
			{ [["\uFFFF"]], "\239\191\191" }, { [["\U00010000"]], "\240\144\128\128" },
			{ [["\U0001F600"]], "\240\159\152\128" }, { [["\U0003FFFF"]], "\240\191\191\191" },
			{ [["\U00040000"]], "\241\128\128\128" }, { [["\U0010FFFF"]], "\244\143\191\191" },
			{ [["\u0041\U00000042C"]], "ABC" },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(value_of(case[1]), case[2], case[1]) end
		for _, refused in ipairs({ [["\uD800"]], [["\uDC00"]], [["\uDFFF"]], [["\U00110000"]], [["\UFFFFFFFF"]] }) do
			helpers.assert_eq(value_of(refused), nil, refused)
		end
	end)
end





-- =====================================
-- =====================================
-- ======= 2/ Rewriting its text =======
-- =====================================
-- =====================================

--- Registers the cases of "rewriting the text" (part 1 of 2).
local function cases_rewriting_the_text_1()
	helpers.it("changes the one value and keeps every other byte", function()
		local before = "# head\r\n\n\t " .. KEY .. '\t=  "/h/old//" # "/h/old"\r\nLogsDirPath = "/h/old"\n[t]\nx = 1'
		local after = "# head\r\n\n\t " .. KEY .. '\t=  "/h/new//" # "/h/old"\r\nLogsDirPath = "/h/old"\n[t]\nx = 1'
		helpers.assert_eq(rewrite(before), after)
		helpers.assert_eq({ rewrite(before) }, { after }, "one result")
		helpers.assert_eq(rewrite("'" .. KEY .. "'='/h/old'"), "'" .. KEY .. "'='/h/new'")
		helpers.assert_eq(error_of(Migration.rewrite_paths_text, nil, {}), "paths.toml text must be a string")
	end)

	helpers.it("returns nothing when nothing names an old folder", function()
		for _, text in ipairs({ "", "\n", KEY .. ' = ""\n', KEY .. ' = "/h/new"\n', "Other = \"/h/old\"\n",
			"# " .. KEY .. ' = "/h/old"\n', KEY .. ' = "/h/old\n' }) do
			helpers.assert_eq(rewrite(text), nil, text)
		end
	end)

	helpers.it("tells the old folder, a folder below it and a sibling apart", function()
		helpers.assert_eq(rewritten_value("/h/old"), "/h/new")
		helpers.assert_eq(rewritten_value("/h/old/"), "/h/new/")
		helpers.assert_eq(rewritten_value("/h/old/x"), "/h/new/x")
		helpers.assert_eq(rewritten_value("/h/old/x/y//"), "/h/new/x/y//")
		helpers.assert_eq(rewritten_value("/h/oldx"), nil)
		helpers.assert_eq(rewritten_value("/h/older/x"), nil)
		helpers.assert_eq(rewritten_value("/h/old.bak"), nil)
		helpers.assert_eq(rewritten_value("/h/ol"), nil)
		helpers.assert_eq(rewritten_value("/g/old/x"), nil)
		helpers.assert_eq(rewritten_value("/h"), nil)
	end)

	helpers.it("matches any old spelling and ignores the trailing separators of a rule", function()
		local rule = { old = { "/h/one/", "~/two" }, new = "/h/new/" }
		helpers.assert_eq(rewritten_value("/h/one", rule), "/h/new")
		helpers.assert_eq(rewritten_value("~/two/", rule), "/h/new/")
		helpers.assert_eq(rewritten_value("~/two/x", rule), "/h/new/x")
		helpers.assert_eq(rewritten_value("/h/three", rule), nil)
	end)

	helpers.it("sends the old folder to the default and a folder below it where it went", function()
		local rule = { under = "/h/bak/old/" }
		helpers.assert_eq(rewritten_value("/h/old", rule), "/h/new")
		helpers.assert_eq(rewritten_value("/h/old/mine/", rule), "/h/bak/old/mine/")
	end)

	helpers.it("reads the root folder as no old folder of its own", function()
		helpers.assert_eq(rewritten_value("", { old = { "/" } }), nil, "an empty value is the default")
		helpers.assert_eq(rewritten_value("/x", { old = { "/" } }), nil, "every path lies below the root")
	end)

	helpers.it("renames a custom folder only when its last name is the old one", function()
		local rule = { old = {}, renamed = { from = "Old", to = "New" } }
		local cases = {
			["/data/Old"] = "/data/New", ["/data/Old/"] = "/data/New/", ["/Old"] = "/New",
			["/data/Old/New"] = "/data/New", ["/data/Old/New/"] = "/data/New/", ["/Old/Old"] = "/Old/New",
		}
		for value, expected in pairs(cases) do helpers.assert_eq(rewritten_value(value, rule), expected, value) end
		for _, value in ipairs({ "/data/Old/logs", "/data/Older", "/data/BigOld", "/data/New", "/data/Old/New/New",
			"/New", "New", "Old", "/", "" }) do
			helpers.assert_eq(rewritten_value(value, rule), nil, "kept: " .. value)
		end
	end)
end

--- Registers the cases of "rewriting the text" (part 2 of 2).
local function cases_rewriting_the_text_2()
	helpers.it("applies the first rule of a key that knows its value", function()
		local later = { key = KEY, old = { "/h/old", "/h/kept" }, new = "/h/later" }
		helpers.assert_eq(rewrite(KEY .. ' = "/h/old"', nil, later), KEY .. ' = "/h/new"')
		helpers.assert_eq(rewrite(KEY .. ' = "/h/kept"', nil, later), KEY .. ' = "/h/later"')
		helpers.assert_eq(rewrite(KEY .. ' = "/h/kept"', { old = { "/h/kept" }, new = "/h/kept" }, later), nil,
			"a rule that keeps the value settles it")
		helpers.assert_eq(rewrite(KEY .. ' = "/h/old"\nLogs = "/h/old/l"\n', nil,
			{ key = "Logs", old = { "/h/old" }, new = "/l" }), KEY .. ' = "/h/new"\nLogs = "/l/l"\n')
	end)

	helpers.it("escapes a new value for the kind of string it replaces", function()
		local basic = KEY .. ' = "/h/old"'
		helpers.assert_eq(rewrite(basic, { new = 'aXu"b\\c' }), KEY .. [[ = "aXu\"b\\c"]])
		helpers.assert_eq(rewrite(basic, { new = "\b\t\n\f\r\1\127é" }), KEY .. [[ = "\b\t\n\f\r\u0001\u007Fé"]])
		local literal = KEY .. " = '/h/old'"
		helpers.assert_eq(rewrite(literal, { new = 'a"b\\c' }), KEY .. [[ = 'a"b\c']])
		helpers.assert_eq(rewrite(literal, { new = "/o'neil" }), KEY .. [[ = "/o'neil"]])
		helpers.assert_eq(rewrite(literal, { new = "/a\tb" }), KEY .. [[ = "/a\tb"]])
	end)
end





-- ======================================
-- ======================================
-- ======= 3/ Publishing the file =======
-- ======================================
-- ======================================

--- Publishes the standard rewrite through the fixture's ports.
local function publish_text(f) return Migration.rewrite_paths_file(FILE, REWRITES, ".bak", f.ports) end

--- Registers the cases of "publishing paths.toml".
local function cases_publishing_paths_toml()
	helpers.it("publishes the backup first, then the file, through clean stages", function()
		local f = files_fixture({ [FILE] = OLD_TEXT, [FILE_STAGE] = "stale", [BACKUP_STAGE] = "stale" })
		helpers.assert_eq(publish_text(f), "rewritten")
		helpers.assert_eq(f.files, { [FILE] = NEW_TEXT, [BACKUP] = OLD_TEXT })
		helpers.assert_eq(f.operations, {
			"remove " .. BACKUP_STAGE, "write " .. BACKUP_STAGE, "rename " .. BACKUP_STAGE .. " " .. BACKUP,
			"remove " .. FILE_STAGE, "write " .. FILE_STAGE, "replace " .. FILE_STAGE .. " " .. FILE })
	end)

	helpers.it("writes nothing for an absent, unreadable or already current file", function()
		local f = files_fixture({})
		helpers.assert_eq(publish_text(f), "absent")
		helpers.assert_eq(f.operations, {})
		f = files_fixture({ [FILE] = OLD_TEXT }, { ["read " .. FILE] = true })
		helpers.assert_eq(publish_text(f), "read_failed")
		helpers.assert_eq(f.operations, {})
		f = files_fixture({ [FILE] = NEW_TEXT })
		helpers.assert_eq(publish_text(f), "unchanged")
		helpers.assert_eq(f.operations, {})
	end)

	helpers.it("reuses the backup of an interrupted boot and never replaces another", function()
		local f = files_fixture({ [FILE] = OLD_TEXT, [BACKUP] = OLD_TEXT })
		helpers.assert_eq(publish_text(f), "rewritten")
		helpers.assert_eq(f.files, { [FILE] = NEW_TEXT, [BACKUP] = OLD_TEXT })
		helpers.assert_eq(f.operations,
			{ "remove " .. FILE_STAGE, "write " .. FILE_STAGE, "replace " .. FILE_STAGE .. " " .. FILE })
		f = files_fixture({ [FILE] = OLD_TEXT, [BACKUP] = "mine" })
		helpers.assert_eq(publish_text(f), "backup_taken")
		helpers.assert_eq(f.files, { [FILE] = OLD_TEXT, [BACKUP] = "mine" })
		helpers.assert_eq(f.operations, {})
	end)

	helpers.it("leaves the file as it was, and no stage, after each refusal", function()
		local cases = {
			{ "write " .. BACKUP_STAGE, "backup_refused", { [FILE] = OLD_TEXT } },
			{ "rename " .. BACKUP_STAGE .. " " .. BACKUP, "backup_refused", { [FILE] = OLD_TEXT } },
			{ "write " .. FILE_STAGE, "write_refused", { [FILE] = OLD_TEXT, [BACKUP] = OLD_TEXT } },
			{ "replace " .. FILE_STAGE .. " " .. FILE, "write_refused", { [FILE] = OLD_TEXT, [BACKUP] = OLD_TEXT } },
		}
		for _, case in ipairs(cases) do
			local f = files_fixture({ [FILE] = OLD_TEXT }, { [case[1]] = true })
			helpers.assert_eq(publish_text(f), case[2], case[1])
			helpers.assert_eq(f.files, case[3], case[1])
		end
	end)
end




--- Registers the contract on a driver's test helpers.
--- @param test_helpers table The driver's helpers module.
return function(test_helpers)
	helpers = test_helpers
	helpers.describe("legacy folder locators: reading paths.toml", function()
		cases_reading_paths_toml()
	end)
	helpers.describe("legacy folder locators: rewriting the text", function()
		cases_rewriting_the_text_1()
		cases_rewriting_the_text_2()
	end)
	helpers.describe("legacy folder locators: publishing paths.toml", function()
		cases_publishing_paths_toml()
	end)
end
