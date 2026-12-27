--- tests/unit/shortcuts/actions/test_open_target_wrapping.lua

--- ==============================================================================
--- MODULE: Wrapping, punctuation and paths around a selected target
--- DESCRIPTION:
--- What copy_selected_path strips before it opens a selection (spaces, quotes,
--- brackets, sentence punctuation), and how it reads paths, file URIs,
--- registry keys and schemes.
--- ==============================================================================

local helpers = require("tests.helpers")
local OpenTarget = require("shortcuts.engine.open_target")

local ENV = { HOME = "/home/ana", DIR = "/srv/data", EMPTY = "", NUMBER = 4 }

--- @param text any
--- @return table
local function classify(text)
	return OpenTarget.classify(text, function(name) return ENV[name] end)
end

--- @param text string
--- @param kind string
--- @param target string
--- @param reason string|nil
local function is(text, kind, target, reason)
	local got = classify(text)
	helpers.assert_eq(got.kind, kind, text)
	helpers.assert_eq(got.target, target, text)
	helpers.assert_eq(got.reason, reason, text)
end

--- @param text string
local function searches(text) is(text, "search", text) end

helpers.describe("open target: what surrounds the target", function()
	helpers.it("answers empty for nothing, blanks or a non-string", function()
		for _, text in ipairs({ "", "   \t\r\n", "\194\160\226\128\175\226\128\139\239\187\191" }) do
			is(text, "empty", "")
		end
		is(nil, "empty", "")
		is(12, "empty", "")
	end)

	helpers.it("trims Unicode spaces from both ends, repeated and mixed with blanks", function()
		for _, space in ipairs({ "\194\160", "\226\128\175", "\226\128\139", "\239\187\191" }) do
			is(space .. space .. " a.org " .. space .. space, "url", "https://a.org")
		end
	end)

	helpers.it("searches a text holding a line break, even a link", function()
		is("a.org\nb.org", "search", "a.org\nb.org")
		is("a.org\rb.org", "search", "a.org\rb.org")
	end)

	helpers.it("removes each pair of quotes and brackets, nested", function()
		for _, pair in ipairs({
			{ "\"", "\"" }, { "'", "'" }, { "`", "`" }, { "<", ">" }, { "(", ")" }, { "[", "]" },
			{ "\226\128\156", "\226\128\157" }, { "\226\128\152", "\226\128\153" },
			{ "\226\128\158", "\226\128\156" }, { "\194\171", "\194\187" },
		}) do
			is(pair[1] .. " a.org " .. pair[2], "url", "https://a.org")
		end
		is("\"((a.org))\"", "url", "https://a.org")
		is("[[a.org]]", "url", "https://a.org")
	end)

	helpers.it("keeps a pair that does not wrap the whole text", function()
		searches("(a.org/x(y)")
		searches("(/tmp/a) (b)")
		searches("[/tmp/a] [b]")
		searches("\"/tmp/a\" \"b\"")
		searches("<a.org/x>y>")
		searches("<a.org/<y>")
		searches("'a b'")
	end)

	helpers.it("keeps a quote pair whose inside holds one of its marks", function()
		searches("<<a.org>>")
		searches("\194\171\194\171notes.txt\194\187")
		searches("\194\171\194\187notes.txt\194\187")
	end)

	helpers.it("searches lines of a registry key as text", function()
		searches("HKCU\\a\nb")
	end)

end)

helpers.describe("open target: the punctuation around it", function()
	helpers.it("drops the punctuation a sentence leaves", function()
		for _, mark in ipairs({ ".", ",", ";", ":", "!", "?", "\226\128\166" }) do
			is("a.org" .. mark, "url", "https://a.org")
		end
		is("a.org?!.,", "url", "https://a.org")
		is("http://a.org/x.", "url", "http://a.org/x")
	end)

	helpers.it("drops only a closing bracket the target never opened", function()
		is("http://a.org/x)", "url", "http://a.org/x")
		is("http://a.org/x]", "url", "http://a.org/x")
		is("http://a.org/x}", "url", "http://a.org/x")
		is("http://a.org/x_(y)", "url", "http://a.org/x_(y)")
		is("http://a.org/x_[y]", "url", "http://a.org/x_[y]")
		is("http://a.org/x_{y}", "url", "http://a.org/x_{y}")
		is("http://a.org/(x)).", "url", "http://a.org/(x)")
	end)

	helpers.it("keeps the first reading when the cleaned one is of another kind", function()
		is("file:///c:", "unsupported", "file:///c:", "windows_only")
	end)

	helpers.it("keeps the exact path beside the cleaned one", function()
		local got = classify("/tmp/report.")
		helpers.assert_eq(got.target, "/tmp/report")
		helpers.assert_eq(got.exact_path, "/tmp/report.")
		helpers.assert_eq(classify("/tmp/report").exact_path, nil)
		helpers.assert_eq(classify("a.org.").exact_path, nil)
	end)
end)

helpers.describe("open target: paths", function()
	helpers.it("expands the home folder and variables", function()
		is("~", "path", "/home/ana")
		is("~/a b", "path", "/home/ana/a b")
		is("$HOME", "path", "/home/ana")
		is("$DIR/x", "path", "/srv/data/x")
		is("${DIR}/x", "path", "/srv/data/x")
		searches("~ana")
		searches("$DIR-x")
		searches("$1")
	end)

	helpers.it("keeps the text of a variable it cannot read", function()
		is("$UNKNOWN/x", "path", "$UNKNOWN/x")
		is("$EMPTY/x", "path", "$EMPTY/x")
		is("$NUMBER", "path", "$NUMBER")
		helpers.assert_eq(OpenTarget.classify("~/x").target, "~/x")
		helpers.assert_eq(OpenTarget.classify("$HOME/x", "not a function").target, "$HOME/x")
	end)

	helpers.it("opens an absolute path, not a double slash or a control character", function()
		is("/", "path", "/")
		searches("//server/x")
		searches("/tmp/a\1b")
		searches("/tmp/a\127b")
	end)

	helpers.it("decodes a file URI into the path it names", function()
		is("file:///tmp/a%20b%C3%a9%zz", "path", "/tmp/a b\195\169%zz")
		is("FILE:/tmp/x", "path", "/tmp/x")
		is("file://localhost/tmp/x", "path", "/tmp/x")
		is("file://LocalHost/tmp/x", "path", "/tmp/x")
		is("file:///cc:/x", "path", "/cc:/x")
		is("file://server/share", "url", "file://server/share")
		searches("file:relative")
		searches("file:///tmp/a b")
	end)

	helpers.it("leaves a file URI that decodes to a control character as a link", function()
		for _, escape in ipairs({ "%00", "%01", "%09", "%1F", "%7F" }) do
			is("file:///tmp/a" .. escape, "url", "file:///tmp/a" .. escape)
		end
	end)

	helpers.it("reports a Windows drive in a file URI as Windows only", function()
		is("file:///C:/x", "unsupported", "file:///C:/x", "windows_only")
	end)

	helpers.it("reports Windows drive and variable paths as Windows only", function()
		for _, text in ipairs({
			"C:", "c:\\x", "C:/x y", "%APPDATA%", "%APPDATA%\\x", "%APPDATA%/x", "%ProgramFiles(x86)%",
		}) do
			is(text, "unsupported", text, "windows_only")
		end
		for _, forbidden in ipairs({ "<", ">", "\"", "|", "?", "*", ":" }) do
			searches("C:\\a" .. forbidden .. "b")
		end
		searches("%APPDATA%x")
		searches("%1%")
	end)

	helpers.it("turns a network share into an smb: address", function()
		is("\\\\server\\my share\\x", "url", "smb://server/my%20share/x")
		for _, forbidden in ipairs({ "<", ">", "\"", "|", "?", "*" }) do
			searches("\\\\server\\a" .. forbidden .. "b")
		end
		searches("\\\\\\server")
	end)
end)

helpers.describe("open target: registry keys", function()
	helpers.it("reports every root spelling under its full name", function()
		for short, full in pairs({
			HKCR = "HKEY_CLASSES_ROOT", HKCU = "HKEY_CURRENT_USER", HKLM = "HKEY_LOCAL_MACHINE",
			HKU = "HKEY_USERS", HKCC = "HKEY_CURRENT_CONFIG",
		}) do
			is(short .. "\\Soft", "unsupported", full .. "\\Soft", "windows_only")
			is(short:lower(), "unsupported", full, "windows_only")
			is(full .. "\\Soft", "unsupported", full .. "\\Soft", "windows_only")
		end
	end)

	helpers.it("accepts Regedit and PowerShell prefixes, a colon and trailing backslashes", function()
		for _, prefix in ipairs({ "Microsoft.PowerShell.Core\\Registry::", "Registry::", "Computer\\", "Ordinateur\\" }) do
			is(prefix .. "HKCU\\Soft", "unsupported", "HKEY_CURRENT_USER\\Soft", "windows_only")
		end
		is("HKCU:\\Soft\\\\", "unsupported", "HKEY_CURRENT_USER\\Soft", "windows_only")
		is("HKCU:", "unsupported", "HKEY_CURRENT_USER", "windows_only")
		searches("HKCU:Soft")
		searches("HKCUx\\Soft")
		searches("HKCU/Soft")
	end)
end)

helpers.describe("open target: schemes", function()
	helpers.it("opens a scheme followed by // and something", function()
		is("ht://a", "url", "ht://a")
		is("svn+ssh.x-y://a/b", "url", "svn+ssh.x-y://a/b")
		searches("http://")
		searches("x://host/p?q")
		searches("http://a\1b")
		searches("http://a b")
	end)

	helpers.it("opens the schemes written without //, with a value", function()
		for _, scheme in ipairs({ "mailto", "tel", "sms", "callto", "sip", "xmpp", "magnet", "news" }) do
			is(scheme .. ":x1", "url", scheme .. ":x1")
			is(scheme:upper() .. ":x1", "url", scheme:upper() .. ":x1")
		end
		searches("mailto:")
		searches("nothing:x1")
	end)

	helpers.it("never opens a script scheme", function()
		for _, scheme in ipairs({ "javascript", "vbscript", "data", "JavaScript" }) do
			searches(scheme .. "://x")
			searches(scheme .. ":alert(1)")
		end
	end)

	helpers.it("reports the Windows shell schemes as Windows only", function()
		for _, text in ipairs({ "ms-settings:", "ms-settings:network", "shell:startup", "Shell:Common Startup" }) do
			is(text, "unsupported", text, "windows_only")
		end
		searches("shell:")
		searches("Shell: a sentence")
		searches("ms-settings:a b")
		searches("ms-settings:-x")
		for _, forbidden in ipairs({ "\"", "<", ">", "|" }) do
			searches("shell:a" .. forbidden .. "b")
		end
	end)
end)

helpers.describe("open target: published constants", function()
	helpers.it("names every kind it can answer", function()
		helpers.assert_eq(OpenTarget.KINDS,
			{ "url", "path", "registry", "search", "file_name", "unsupported", "empty" })
	end)

	helpers.it("searches with an https engine that takes the text at its end", function()
		helpers.assert_eq(OpenTarget.DEFAULT_SEARCH_URL, "https://www.google.com/search?q=")
	end)
end)
