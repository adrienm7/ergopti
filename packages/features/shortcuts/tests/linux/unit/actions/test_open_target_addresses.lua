--- tests/unit/shortcuts/actions/test_open_target_addresses.lua

--- ==============================================================================
--- MODULE: Selected addresses are told apart from text
--- DESCRIPTION:
--- The limits of what copy_selected_path recognizes as an address: IPv4 octets
--- and ports, IPv6 groups, localhost, mail addresses, host labels and top-level
--- domains, and the line between a domain and a file name.
--- ==============================================================================

local helpers = require("tests.helpers")
local OpenTarget = require("shortcuts.engine.open_target")

--- @param text string
--- @param target string The address that opens.
local function opens(text, target)
	local got = OpenTarget.classify(text)
	helpers.assert_eq(got.kind, "url", text)
	helpers.assert_eq(got.target, target, text)
end

--- @param text string Searched as typed.
local function searches(text)
	local got = OpenTarget.classify(text)
	helpers.assert_eq(got.kind, "search", text)
	helpers.assert_eq(got.target, text, text)
end

--- @param text string
local function is_file_name(text)
	local got = OpenTarget.classify(text)
	helpers.assert_eq(got.kind, "file_name", text)
	helpers.assert_eq(got.target, text, text)
end

helpers.describe("open target: IPv4, ports and localhost", function()
	helpers.it("accepts octets up to 255 and three digits", function()
		opens("255.255.255.255", "http://255.255.255.255")
		opens("0.0.0.0", "http://0.0.0.0")
		for _, text in ipairs({ "256.1.1.1", "1.256.1.1", "1.1.256.1", "1.1.1.256", "0001.1.1.1", "1.1.1.0001" }) do
			searches(text)
		end
	end)

	helpers.it("accepts ports from 1 to 65535, five digits at most", function()
		opens("10.0.0.1:1", "http://10.0.0.1:1")
		opens("10.0.0.1:65535", "http://10.0.0.1:65535")
		opens("10.0.0.1:00080", "http://10.0.0.1:00080")
		searches("10.0.0.1:0")
		searches("10.0.0.1:65536")
		searches("10.0.0.1:000080")
	end)

	helpers.it("accepts a path, a query or a fragment after the host or port, nothing else", function()
		opens("10.0.0.1/a", "http://10.0.0.1/a")
		opens("10.0.0.1?q=1", "http://10.0.0.1?q=1")
		opens("10.0.0.1#top", "http://10.0.0.1#top")
		opens("10.0.0.1:80/a", "http://10.0.0.1:80/a")
		opens("10.0.0.1:80?q", "http://10.0.0.1:80?q")
		searches("10.0.0.1abc")
		searches("10.0.0.1:80abc")
		searches("10.0.0.1/a b")
	end)

	helpers.it("knows localhost in any case, but not a longer word", function()
		opens("localhost", "http://localhost")
		opens("LocalHost:8080/x", "http://LocalHost:8080/x")
		searches("localhostx")
		searches("localhost:0")
	end)
end)

helpers.describe("open target: IPv6", function()
	helpers.it("accepts full and compressed addresses", function()
		for _, text in ipairs({
			"::", "::1", "1::", "1:2:3:4:5:6:7:8", "1:2:3:4:5:6:7::", "::2:3:4:5:6:7:8",
			"ffff::abcd", "FE80::1", "1:2::7:8", "::ffff:255.255.255.255", "::ffff:10.0.0.0",
			"::1.2.3.0",
		}) do
			opens(text, "http://[" .. text .. "]")
		end
		opens("[::1]:80/a", "http://[::1]:80/a")
		opens("[::]:80", "http://[::]:80")
	end)

	helpers.it("searches malformed groups and colons", function()
		for _, text in ipairs({
			"a:b", "1:2:3", "1:2:3:4:5:6:7", "1:2:3:4:5:6:7:8:9", "1::2::3", "1:::2",
			"1:2:3:4::5:6:7:8", ":1:2:3:4:5:6:7", ":1::2", ":::1",
			"12345::", "::fffff", "1:2:3:4:5:6:7:g", "::g", "[1::2:]:80", "[1:2:3:4:5:6:7:]:80",
		}) do
			searches(text)
		end
		searches("[abc]:80")
		searches("[::1]x")
		searches("[::1]:0")
	end)

	helpers.it("searches a dotted tail that is not an IPv4 address", function()
		for _, text in ipairs({
			"::ffff:256.0.0.1", "::ffff:1.256.0.1", "::ffff:1.0.256.1", "::ffff:1.0.0.256",
			"::ffff:1.2.3.04", "::ffff:01.2.3.4", "::ffff:1.2.3", "1.2::", "::ffff:1.2.3.4.5",
		}) do
			searches(text)
		end
	end)
end)

helpers.describe("open target: mail addresses and domain names", function()
	helpers.it("turns a mail address into mailto:", function()
		opens("a.b+c%d_e-f@example.org", "mailto:a.b+c%d_e-f@example.org")
		searches("a@localhost")
		searches("@example.org")
		searches("a@example.org b")
	end)

	helpers.it("opens a domain over https", function()
		opens("a.co", "https://a.co")
		opens("my-site.example.org", "https://my-site.example.org")
		opens("example.org:443/x?y#z", "https://example.org:443/x?y#z")
		opens("example.xn--p1ai", "https://example.xn--p1ai")
		opens("example.XN--P1AI", "https://example.XN--P1AI")
		opens(string.rep("a", 63) .. ".org", "https://" .. string.rep("a", 63) .. ".org")
	end)

	helpers.it("searches what is not a host name", function()
		for _, text in ipairs({
			"hello", "a..org", "-a.org", "a-.org", "a.b", "a.x1", "example.org:0", "example.org/a b",
			string.rep("a", 64) .. ".org", "exa_mple.org",
		}) do
			searches(text)
		end
	end)

	helpers.it("takes a single name.ext with a known extension as a file name", function()
		is_file_name("notes.txt")
		is_file_name("NOTES.TXT")
		opens("notes.txt/x", "https://notes.txt/x")
		opens("www.example.md", "https://www.example.md")
		opens("WWW.example.md", "https://WWW.example.md")
	end)

	helpers.it("takes a name that is no host as a file name when its extension is known", function()
		is_file_name("my_notes.txt")
		is_file_name("_.TXT")
		is_file_name("a.c")
		for _, text in ipairs({
			"a_b.nope", ".txt", "a b_.txt", "a_/b.txt", "a_\\b.txt", "a_:b.txt", "a_*b.txt",
			"a_?b.txt", "a_\"b.txt", "a_<b.txt", "a_>b.txt", "a_|b.txt", "a_\1b.txt",
		}) do
			searches(text)
		end
	end)

	helpers.it("knows every file extension", function()
		for extension in ([[txt pdf doc docx xls xlsx ppt pptx odt ods odp rtf csv tsv md json toml yaml
			yml xml ini cfg conf log bak tmp html htm php js ts py lua ahk sh bat cmd ps1 c h cpp hpp cs
			java go rb swift kt sql db sqlite ipynb epub png jpg jpeg gif bmp svg webp heic tif tiff ico
			mp3 wav flac ogg m4a mp4 mkv avi mov wmv webm zip 7z rar tar gz tgz bz2 xz iso dmg pkg deb
			rpm msi exe dll lnk keylayout]]):gmatch("%S+") do
			is_file_name("report." .. extension)
		end
	end)
end)

helpers.describe("open target: a file URI naming another host", function()
	helpers.it("opens it as a URL, percent escapes included", function()
		opens("file://server/a%01", "file://server/a%01")
	end)

	helpers.it("never opens one holding a raw control byte, as on Windows", function()
		for _, text in ipairs({ "file://server/a\1", "file://server/a\127b", "file://ser\2ver/a" }) do
			searches(text)
		end
	end)
end)
