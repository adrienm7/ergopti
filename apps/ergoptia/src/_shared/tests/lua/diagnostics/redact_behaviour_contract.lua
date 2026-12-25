--- _shared/tests/lua/diagnostics/redact_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Diagnostics Redaction Behaviour
--- DESCRIPTION:
--- Adds to the shared redaction vectors what a sentence cannot show: which of
--- the 256 bytes each rule accepts at each place, every length at its limit, the
--- order of the passes, the refusals, and the work kept from one call to the next.
---
--- FEATURES & RATIONALE:
--- 1. The rules are a small document of this file, so a limit is one or two
---    characters away from every text and the shipped data can change freely.
--- 2. bytes_where() asks the module about each byte value and returns those it
---    accepts: the expected sets are written as plain ranges.
--- ==============================================================================

local THIS_FILE = "redact_behaviour_contract.lua"

--- A private copy of one module, the package cache left as it was found: the
--- macOS helpers have no such loader.
--- @param name string Dotted module name.
--- @return any
local function fresh_module(name)
	local cached = package.loaded[name]
	package.loaded[name] = nil
	local ok, result = pcall(require, name)
	package.loaded[name] = cached
	if not ok then error(result, 0) end
	return result
end

--- Builds the rules of this file.
--- @param changes table|nil Fields to replace.
--- @return table
local function rules_with(changes)
	local rules = {
		home_placeholder = "~", account_placeholder = "<user>", secret_placeholder = "<secret>",
		email_placeholder = "<email>", config_placeholder = "<config>", config_name_placeholder = "<name>",
		foreign_home_markers = { "/home/" }, shared_profile_names = { "public" }, path_name_max_words = 3,
		config_known_names = { "Logs" }, min_account_name_length = 3, bearer_min_length = 2,
		token_prefixes = { { prefix = "T#", charset = "alnum", min_length = 1 } },
		secret_keys = { "pin" }, secret_value_min_length = 2,
	}
	for key, value in pairs(changes or {}) do rules[key] = value end
	return rules
end

--- Returns the byte values a predicate accepts, in order.
--- @param accepts function(char) → boolean
--- @return string
local function bytes_where(accepts)
	local out = {}
	for value = 0, 255 do
		local char = string.char(value)
		if accepts(char) then out[#out + 1] = char end
	end
	return table.concat(out)
end

--- Writes out ranges of bytes, given as two-character strings, in byte order.
--- @param ... string "az" for a to z, "__" for one character.
--- @return string
local function ranges(...)
	local included = {}
	for _, range in ipairs({ ... }) do
		for value = range:byte(1), range:byte(2) do included[value] = true end
	end
	return bytes_where(function(char) return included[char:byte()] == true end)
end

local WORD = ranges("09", "AZ", "__", "az")
local PATH = ranges("--", "..", "09", "AZ", "__", "az")

--- Returns every byte that is not in a set.
--- @param set string
--- @return string
local function all_but(set)
	return bytes_where(function(char) return not set:find(char, 1, true) end)
end

--- The tokens, URL credentials and bearer credentials.
local function credential_cases(helpers, Redact, redact, raises)
	helpers.describe("redaction behaviour: tokens", function()
		helpers.it("accepts exactly the bytes of each charset", function()
			for charset, expected in pairs({ alnum = ranges("09", "AZ", "az"), word = WORD,
				word_dash = ranges("--", "09", "AZ", "__", "az"), jwt = PATH }) do
				local changes = { token_prefixes = { { prefix = "T#", charset = charset, min_length = 1 } } }
				helpers.assert_eq(bytes_where(function(char) return redact("T#" .. char, nil, changes) == "<secret>" end),
					expected, charset)
			end
		end)

		helpers.it("needs its whole length and a start that no word byte precedes", function()
			local changes = { token_prefixes = { { prefix = "T#", charset = "alnum", min_length = 3 } } }
			helpers.assert_eq(redact("T#ab T#abc T#abcd.", nil, changes), "T#ab <secret> <secret>.")
			helpers.assert_eq(bytes_where(function(char) return redact(char .. "T#a") ~= char .. "<secret>" end), WORD)
		end)

		helpers.it("compares the prefix exactly and applies every prefix", function()
			local changes = { token_prefixes = { { prefix = "T#", charset = "alnum", min_length = 1 },
				{ prefix = "U#", charset = "alnum", min_length = 1 } } }
			helpers.assert_eq(redact("t#a T#a U#a", nil, changes), "t#a <secret> <secret>")
		end)

		helpers.it("refuses a charset it does not know and blames the caller", function()
			local changes = { token_prefixes = { { prefix = "T#", charset = "hex", min_length = 1 } } }
			raises(THIS_FILE, function() Redact.apply("T#a", rules_with(changes)) end, "redact: unknown charset hex")
		end)
	end)

	helpers.describe("redaction behaviour: URL credentials", function()
		helpers.it("accepts exactly the bytes of a credential", function()
			-- A password holds any byte but a space, a quote and what starts the path, query or fragment
			helpers.assert_eq(bytes_where(function(char) return redact("x://" .. char .. "@h") == "x://<secret>@h" end),
				all_but("\t\n\v\f\r \"/\\?#"))
		end)

		helpers.it("needs a credential in front of the @", function()
			helpers.assert_eq(redact("x://@h y://ab z://ab/c"), "x://@h y://ab z://ab/c")
		end)
	end)

	helpers.describe("redaction behaviour: bearer credentials", function()
		helpers.it("accepts exactly the bytes of a token", function()
			helpers.assert_eq(bytes_where(function(char) return redact("bearer " .. char .. char) == "bearer <secret>" end),
				ranges("++", "--", "..", "//", "09", "==", "AZ", "__", "az", "~~"))
		end)

		helpers.it("needs spaces or tabs, the whole length and a whole word, in any case", function()
			helpers.assert_eq(redact("BEARER \t ab; Bearer a; bearer=ab bearer ,abc"),
				"BEARER \t <secret>; Bearer a; bearer=ab bearer ,abc")
			helpers.assert_eq(bytes_where(function(char) return redact("bearer" .. char .. "ab") == "bearer" .. char .. "<secret>" end),
				"\t ")
			helpers.assert_eq(bytes_where(function(char) return redact(char .. "bearer ab") ~= char .. "bearer <secret>" end), WORD)
		end)
	end)
end

--- The key and value secrets and the e-mail addresses.
local function secret_cases(helpers, redact)
	helpers.describe("redaction behaviour: key and value secrets", function()
		helpers.it("ends an unquoted value at exactly these bytes", function()
			helpers.assert_eq(bytes_where(function(char) return redact("pin=ab" .. char .. "cd") == "pin=<secret>" .. char .. "cd" end),
				"\t\n\v\f\r \"&'),;}")
		end)

		helpers.it("needs a whole key", function()
			-- An underscore only prefixes the key (DOOR_PIN), it does not end another word
			helpers.assert_eq(bytes_where(function(char) return redact(char .. "pin=ab") ~= char .. "pin=<secret>" end),
				ranges("09", "AZ", "az"))
			helpers.assert_eq(redact("pins=ab pin_=ab pin4=ab"), "pins=ab pin_=ab pin4=ab")
		end)

		helpers.it("accepts one quote and spaces on both sides of the separator, and keeps them", function()
			helpers.assert_eq(redact("\"PIN\" \t: \t'abc' 'pin'=\"abc\""), "\"PIN\" \t: \t'<secret>' 'pin'=\"<secret>\"")
			helpers.assert_eq(bytes_where(function(char) return redact("pin" .. char .. "ab") == "pin" .. char .. "<secret>" end), ":=")
			helpers.assert_eq(redact("pin\"\"=ab pin ab"), "pin\"\"=ab pin ab")
		end)

		helpers.it("counts the value in characters, not in bytes", function()
			helpers.assert_eq(redact("pin=a pin=é pin=À pin=¿ pin=€ pin=😀"), "pin=a pin=é pin=À pin=¿ pin=€ pin=😀")
			helpers.assert_eq(redact("pin=éa pin=€€ pin=ab"), "pin=<secret> pin=<secret> pin=<secret>")
			helpers.assert_eq(redact("pin=\127\127 pin=\192\192"), "pin=<secret> pin=<secret>")
			helpers.assert_eq(redact("pin="), "pin=")
		end)
	end)

	helpers.describe("redaction behaviour: e-mail addresses", function()
		helpers.it("accepts exactly the bytes of a local part and of a domain", function()
			helpers.assert_eq(bytes_where(function(char) return redact(char .. "@b.cd") == "<email>" end),
				ranges("%%", "++", "--", "..", "09", "AZ", "__", "az", "\128\255"))
			helpers.assert_eq(bytes_where(function(char) return redact("a@" .. char .. "b.cd") == "<email>" end),
				ranges("--", "..", "09", "AZ", "az"))
		end)

		helpers.it("needs a host and a top-level label of two letters", function()
			helpers.assert_eq(redact("a@b.c a@.cd a@b.c1 a@b.1c a@bcd @b.cd"), "a@b.c a@.cd a@b.c1 a@b.1c a@bcd @b.cd")
			helpers.assert_eq(redact("a@b.cd a@b.x.CD a@b.cde"), "<email> <email> <email>")
		end)

		helpers.it("leaves the dots and dashes that end the sentence", function()
			helpers.assert_eq(redact("a@b.cd. a@b.cd-- a@..."), "<email>. <email>-- a@...")
		end)

		helpers.it("keeps a source location, and only a colon followed by a digit makes one", function()
			helpers.assert_eq(redact("a@b.cd:1 a@b.cd: a@b.cd:x a@b.cd1"), "a@b.cd:1 <email>: <email>:x a@b.cd1")
		end)

		helpers.it("never starts an address inside the one it has just replaced", function()
			helpers.assert_eq(redact("x a@b.cd@e.fg y"), "x <email><email> y")
		end)
	end)
end

--- The home folders, of this account and of others.
local function folder_cases(helpers, redact)
	helpers.describe("redaction behaviour: other accounts' folders", function()
		helpers.it("ends a name of several words at exactly a separator, a quote or a line end", function()
			helpers.assert_eq(bytes_where(function(char) return redact("/home/ab cd" .. char) == "/home/<user>" .. char end),
				"\n\r\"'/\\")
		end)

		helpers.it("accepts exactly the bytes of a name", function()
			helpers.assert_eq(bytes_where(function(char) return redact("/home/" .. char) == "/home/<user>" end),
				ranges("--", "..", "09", "AZ", "__", "az", "\128\255"))
		end)

		helpers.it("holds at most the configured number of words", function()
			helpers.assert_eq(redact("/home/a b c/x"), "/home/<user>/x")
			helpers.assert_eq(redact("/home/a b c"), "/home/<user>")
			helpers.assert_eq(redact("/home/a b c d/x"), "/home/<user> b c d/x")
			helpers.assert_eq(redact("/home/a b/x", nil, { path_name_max_words = 1 }), "/home/<user> b/x")
			helpers.assert_eq(redact("/home/a/x", nil, { path_name_max_words = 1 }), "/home/<user>/x")
			helpers.assert_eq(redact("/home/a b/x", nil, { path_name_max_words = 2 }), "/home/<user>/x")
		end)

		helpers.it("keeps to the first word when the next ones end nowhere", function()
			helpers.assert_eq(redact("/home/ab  cd/x"), "/home/<user>  cd/x")
			helpers.assert_eq(redact("/home/ab cd, /home/ab, cd/"), "/home/<user> cd, /home/<user>, cd/")
			helpers.assert_eq(redact("/home/ab "), "/home/<user> ")
		end)

		helpers.it("stops a name at an ellipsis but not at its first bytes alone", function()
			helpers.assert_eq(redact("/home/ab…"), "/home/<user>…")
			helpers.assert_eq(redact("/home/ab…, x"), "/home/<user>…, x")
			helpers.assert_eq(redact("/home/ab\226\128\167c"), "/home/<user>")
			helpers.assert_eq(redact("/home/…"), "/home/…")
		end)

		helpers.it("keeps a shared profile and the marker's own spelling", function()
			helpers.assert_eq(redact("/HOME/Public/x /Home/Publicly/x /home//x"), "/HOME/Public/x /Home/<user>/x /home//x")
		end)

		helpers.it("applies every marker", function()
			helpers.assert_eq(redact("/home/ab/x /u/cd/x", nil, { foreign_home_markers = { "/home/", "/u/" } }),
				"/home/<user>/x /u/<user>/x")
		end)
	end)

	helpers.describe("redaction behaviour: the home folder", function()
		helpers.it("ends the home at every byte that does not continue its last name", function()
			helpers.assert_eq(bytes_where(function(char) return redact("/h/me" .. char, { home = "/h/me" }) == "~" .. char end),
				all_but(PATH))
		end)

		helpers.it("finds the three spellings of a home with mixed slashes", function()
			local context = { home = "C:\\u/me\\/" }
			helpers.assert_eq(redact("C:\\u/me|C:/u/me|C:\\u\\me|C:/u\\me", context), "~|~|~|C:/u\\me")
		end)

		helpers.it("ignores a home that is a root or not a text", function()
			for _, home in ipairs({ "/", "\\/", "", 12 }) do
				helpers.assert_eq(redact("a/b 12", { home = home }), "a/b 12")
			end
		end)

		helpers.it("folds the case only when the context says exactly true", function()
			helpers.assert_eq(redact("/H/Me /h/me", { home = "/h/me", case_insensitive = true }), "~ ~")
			helpers.assert_eq(redact("/H/Me /h/me", { home = "/h/me", case_insensitive = 1 }), "/H/Me ~")
			helpers.assert_eq(redact("/h/me", "context"), "/h/me")
		end)
	end)
end

--- The account name as a word.
local function account_cases(helpers, redact)
	helpers.describe("redaction behaviour: the account name", function()
		helpers.it("needs a whole word on both sides", function()
			helpers.assert_eq(bytes_where(function(char) return redact(char .. "bob", { user = "bob" }) ~= char .. "<user>" end), WORD)
			helpers.assert_eq(bytes_where(function(char) return redact("bob" .. char, { user = "bob" }) ~= "<user>" .. char end), WORD)
		end)

		helpers.it("needs its shortest length, counted in characters", function()
			helpers.assert_eq(redact("bo bob éé ééé", { user = "bo" }), "bo bob éé ééé")
			helpers.assert_eq(redact("bo bob éé ééé", { user = "bob" }), "bo <user> éé ééé")
			helpers.assert_eq(redact("bo bob éé ééé", { user = "éé" }), "bo bob éé ééé")
			helpers.assert_eq(redact("bo bob éé ééé", { user = "ééé" }), "bo bob éé <user>")
			helpers.assert_eq(redact("1234", { user = 1234 }), "1234")
		end)

		helpers.it("reads the name as text, never as a pattern", function()
			helpers.assert_eq(redact("axa", { user = "a.a" }), "axa")
			helpers.assert_eq(redact("a.a axa", { user = "a.a" }), "<user> axa")
		end)

		helpers.it("looks again from the next byte after a place it refused", function()
			helpers.assert_eq(redact("xa.a.a", { user = "a.a" }), "xa.<user>")
		end)
	end)
end

--- The configuration directory and the names under it.
local function directory_cases(helpers, redact)
	helpers.describe("redaction behaviour: the configuration directory", function()
		local CONTEXT = { config_dir = "/c/app" }

		helpers.it("ends the directory at every byte that does not continue its last name", function()
			helpers.assert_eq(bytes_where(function(char) return redact("/c/app" .. char, CONTEXT) == "<config>" .. char end),
				all_but(ranges("--", "..", "09", "AZ", "__", "az", "\128\255")))
		end)

		helpers.it("masks each name but the shipped ones, whatever their case, and keeps the separators", function()
			helpers.assert_eq(redact("/c/app/logs/LOGS\\mine//x/ end", CONTEXT), "<config>/logs/LOGS\\<name>//<name>/ end")
			helpers.assert_eq(redact("/c/app", CONTEXT), "<config>")
			helpers.assert_eq(redact("/c/app/", CONTEXT), "<config>/")
		end)

		helpers.it("ends a quoted name at its own quote, a separator or a line end only", function()
			helpers.assert_eq(redact("'/c/app/a, \"b\" c' d", CONTEXT), "'<config>/<name>' d")
			helpers.assert_eq(redact("\"/c/app/it's, a\" d", CONTEXT), "\"<config>/<name>\" d")
			helpers.assert_eq(bytes_where(function(char)
				return redact("'/c/app/a" .. char .. "b", CONTEXT) == "'<config>/<name>" .. char .. "b"
			end), "\n\r'")
			helpers.assert_eq(redact("in '/c/app//a, b' d", CONTEXT), "in '<config>//<name>' d")
			helpers.assert_eq(redact("'/c/app/a, b\\c, d/e, f", CONTEXT), "'<config>/<name>\\<name>/<name>")
		end)

		helpers.it("treats a name after any other byte as unquoted", function()
			helpers.assert_eq(redact("(/c/app/a, b) `/c/app/a b, c`", CONTEXT), "(<config>/<name>, b) `<config>/<name> b, c`")
			helpers.assert_eq(redact("/c/app/a b c/d", CONTEXT, { path_name_max_words = 2 }), "<config>/<name> b c/d")
		end)

		helpers.it("finds the three spellings of a directory with mixed slashes", function()
			local context = { config_dir = "C:\\c/app/\\" }
			helpers.assert_eq(redact("C:\\c/app|C:/c/app/x|C:\\c\\app\\x|C:/c\\app", context),
				"<config>|<config>/<name>|<config>\\<name>|C:/c\\app")
		end)

		helpers.it("ignores a directory that is a root or not a text", function()
			for _, dir in ipairs({ "/", "\\/", "", 12 }) do
				helpers.assert_eq(redact("a/b 12", { config_dir = dir }), "a/b 12")
			end
		end)

		helpers.it("compares its case as the context says", function()
			helpers.assert_eq(redact("/C/App/x", { config_dir = "/c/app", case_insensitive = true }), "<config>/<name>")
			helpers.assert_eq(redact("/C/App/x", CONTEXT), "/C/App/x")
		end)

		helpers.it("resolves the directory under the home again when any value it came from changes", function()
			-- The older line already holds the home placeholder in front of the directory
			local older = "~/app/x|HOME/app/x"
			helpers.assert_eq(redact(older, { home = "/h", config_dir = "/h/app" }), "<config>/<name>|HOME/app/x")
			helpers.assert_eq(redact(older, { home = "/k", config_dir = "/h/app" }), older)
			helpers.assert_eq(redact(older, { home = "/k", config_dir = "/k/app" }), "<config>/<name>|HOME/app/x")
			helpers.assert_eq(redact(older, { home = "/K", config_dir = "/k/app" }), older)
			helpers.assert_eq(redact(older, { home = "/K", config_dir = "/k/app", case_insensitive = true }),
				"<config>/<name>|HOME/app/x")
			helpers.assert_eq(redact(older, { home = "/K", config_dir = "/k/app" }), older)
			helpers.assert_eq(redact(older, { home = "/k", config_dir = "/k/app" }, { home_placeholder = "HOME" }),
				"~/app/x|<config>/<name>")
			helpers.assert_eq(redact(older, { home = "/k", config_dir = "/k/app" }), "<config>/<name>|HOME/app/x")
			helpers.assert_eq(redact(older, { home = "/k" }), older)
		end)
	end)
end

--- The order of the passes and the refusals.
local function pass_cases(helpers, Redact, redact, raises)
	helpers.describe("redaction behaviour: the order of the passes", function()
		helpers.it("removes a secret whole before any name inside it", function()
			local context = { user = "bob", home = "/h/bob" }
			helpers.assert_eq(redact("T#bob pin=bob@b.cd x://bob@h bearer bob", context),
				"<secret> pin=<secret> x://<secret>@h bearer <secret>")
		end)

		helpers.it("removes an address before the account name in it, and the home before another account's", function()
			helpers.assert_eq(redact("bob@b.cd /home/bob/x /home/al/x", { user = "bob", home = "/home/bob" }),
				"<email> ~/x /home/<user>/x")
		end)

		helpers.it("masks the directory before the home, whichever holds the other", function()
			helpers.assert_eq(redact("/c/app/me/x", { home = "/c/app/me", config_dir = "/c/app" }), "<config>/<name>/<name>")
			helpers.assert_eq(redact("/h/app/x /h/y", { home = "/h", config_dir = "/h/app" }), "<config>/<name> ~/y")
		end)
	end)

	helpers.describe("redaction behaviour: refusals", function()
		helpers.it("refuses a text or rules of the wrong type and blames the caller", function()
			raises(THIS_FILE, function() Redact.apply(12, rules_with()) end, "redact: text must be a string")
			raises(THIS_FILE, function() Redact.apply("a", "rules") end, "redact: rules must be the decoded redaction.json")
		end)

		helpers.it("refuses rules without one of their path settings", function()
			for _, changes in ipairs({ { path_name_max_words = "3" }, { path_name_max_words = 0 }, { config_placeholder = 1 },
				{ config_name_placeholder = 1 }, { config_known_names = "logs" } }) do
				raises(THIS_FILE, function() Redact.apply("a", rules_with(changes)) end,
					"redact: the rules lack the path name and configuration directory settings")
			end
		end)
	end)
end

--- The work one redaction costs and what is kept between calls.
local function work_cases(helpers, Redact, redact)
	helpers.describe("redaction behaviour: the work it counts", function()
		--- Returns the folds and rebuilds one redaction costs.
		--- @param text string
		--- @param context table|nil
		--- @param changes table|nil
		--- @return table { folds, rebuilds }
		local function cost_of(text, context, changes)
			local before = Redact.work_counts()
			redact(text, context, changes)
			local after = Redact.work_counts()
			return { after.folds - before.folds, after.rebuilds - before.rebuilds }
		end

		helpers.it("folds a text once per call and forgets it afterwards", function()
			helpers.assert_eq(cost_of("nothing here"), { 1, 0 })
			helpers.assert_eq(cost_of("nothing here"), { 1, 0 }, "the text of a finished call is not kept")
		end)

		helpers.it("folds again only a text that a pass has changed, and counts each rebuild", function()
			helpers.assert_eq(cost_of("bearer ab"), { 2, 1 })
			helpers.assert_eq(cost_of("T#a /home/ab"), { 1, 2 })
		end)

		helpers.it("searches each spelling of a folder once", function()
			-- A refused place still rebuilds the text, once for each search that meets it
			helpers.assert_eq(cost_of("/h/mex", { home = "/h/me" }), { 1, 1 })
			-- The directory is searched before and after the home pass
			helpers.assert_eq(cost_of("/c/apps", { config_dir = "/c/app" }), { 1, 2 })
		end)

		helpers.it("resolves the directory under the home once for one context", function()
			local context = { home = "/w", config_dir = "/w/app" }
			redact("first", context)
			helpers.assert_eq(cost_of("nothing here", context), { 1, 0 })
			context.home = "/v"
			redact("first", context)
			context.home = "/w"
			helpers.assert_eq(cost_of("nothing here", context), { 1, 1 }, "a changed home resolves the directory again")
			context.case_insensitive = true
			redact("first", context)
			helpers.assert_eq(cost_of("nothing here", context), { 1, 0 })
		end)

		helpers.it("counts from zero when the module loads, and answers a copy of its counts", function()
			local fresh = fresh_module("diagnostics.engine.reports.redact")
			local counts = fresh.work_counts()
			helpers.assert_eq(counts, { folds = 0, rebuilds = 0 })
			counts.folds, counts.rebuilds = 5, 5
			helpers.assert_eq(fresh.work_counts(), { folds = 0, rebuilds = 0 })
		end)
	end)
end

return function(helpers)
	local raises = require("tests.lua.diagnostics.raised_message")
	local Redact = require("diagnostics.engine.reports.redact")

	--- Redacts with the rules of this file.
	--- @param text string
	--- @param context table|nil
	--- @param changes table|nil
	--- @return string
	local function redact(text, context, changes) return Redact.apply(text, rules_with(changes), context) end

	credential_cases(helpers, Redact, redact, raises)
	secret_cases(helpers, redact)
	folder_cases(helpers, redact)
	account_cases(helpers, redact)
	directory_cases(helpers, redact)
	pass_cases(helpers, Redact, redact, raises)
	work_cases(helpers, Redact, redact)
end
