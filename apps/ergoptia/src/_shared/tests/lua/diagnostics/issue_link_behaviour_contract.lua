--- _shared/tests/lua/diagnostics/issue_link_behaviour_contract.lua

--- ==============================================================================
--- MODULE: GitHub Issue Link Behaviour
--- DESCRIPTION:
--- Adds to the shared issue link vectors the invalid UTF-8 bytes, the budgets
--- at and just below the length that fits, the exact refusals and the values a
--- caller may pass in another type.
--- ==============================================================================

local THIS_FILE = "issue_link_behaviour_contract.lua"
local REPOSITORY = { owner = "o", repo = "r" }
local BASE = "https://h/o/r?template=b.yml"
local LOGIN = "https://l/?to="
local INVALID = "%EF%BF%BD"

--- Builds a small templates document.
--- @param changes table|nil Fields to replace.
--- @return table
local function templates_with(changes)
	local templates = { issue_new_url = "https://h/{owner}/{repo}", max_url_bytes = 1000, truncation_marker = "~",
		templates = { bug = { file = "b.yml", title_prefix = "[B]", fields = { "one", "two" } } } }
	for key, value in pairs(changes or {}) do templates[key] = value end
	return templates
end

--- The percent-encoding of valid and broken UTF-8.
local function encoding_cases(helpers, IssueLink)
	helpers.describe("issue link behaviour: percent-encoding", function()
		helpers.it("keeps the first and last code point of each UTF-8 length", function()
			for text, encoded in pairs({ ["\127"] = "%7F", ["\194\128"] = "%C2%80", ["\223\191"] = "%DF%BF",
				["\224\160\128"] = "%E0%A0%80", ["\239\191\191"] = "%EF%BF%BF", ["\240\144\128\128"] = "%F0%90%80%80",
				["\244\143\191\191"] = "%F4%8F%BF%BF" }) do
				helpers.assert_eq(IssueLink.percent_encode(text .. "a"), encoded .. "a")
				helpers.assert_eq(IssueLink.percent_encode(text), encoded)
			end
		end)

		helpers.it("replaces each byte that starts no code point", function()
			for _, byte in ipairs({ "\128", "\191", "\193", "\245", "\255" }) do
				helpers.assert_eq(IssueLink.percent_encode(byte .. "\128\128\128"), INVALID:rep(4))
			end
		end)

		helpers.it("replaces a truncated or broken code point and reads on after its first byte", function()
			helpers.assert_eq(IssueLink.percent_encode("\226\130"), INVALID:rep(2))
			helpers.assert_eq(IssueLink.percent_encode("\195"), INVALID)
			helpers.assert_eq(IssueLink.percent_encode("\195a"), INVALID .. "a")
			helpers.assert_eq(IssueLink.percent_encode("\195\127"), INVALID .. "%7F")
			helpers.assert_eq(IssueLink.percent_encode("\226\130a"), INVALID:rep(2) .. "a")
			helpers.assert_eq(IssueLink.percent_encode("\195\192\128"), INVALID:rep(3))
		end)

		helpers.it("encodes the text of a value that is not a string", function()
			helpers.assert_eq(IssueLink.percent_encode(12), "12")
			helpers.assert_eq(IssueLink.percent_encode(false), "false")
		end)
	end)
end

--- The order and the values of the address.
local function address_cases(helpers, IssueLink, url_of)
	helpers.describe("issue link behaviour: the URL", function()
		helpers.it("puts the template, the prefixed title and the declared fields in order", function()
			helpers.assert_eq(url_of(nil, { two = 2, one = false, title = "t", other = "x" }),
				BASE .. "&title=%5BB%5Dt&one=false&two=2")
		end)

		helpers.it("ignores an empty or non-text title, and values that are not a table", function()
			helpers.assert_eq(url_of(nil, { title = 12, one = "" }), BASE)
			helpers.assert_eq(url_of(nil, { title = "" }), BASE)
			helpers.assert_eq(url_of(nil, "values"), BASE)
			helpers.assert_eq(url_of(nil, nil), BASE)
		end)

		helpers.it("copies the owner and the repository literally, wherever they stand", function()
			local templates = templates_with({ issue_new_url = "h/{repo}/{owner}/new" })
			helpers.assert_eq(IssueLink.build_url(templates, { owner = "%1.", repo = "%0*" }, "bug"),
				"h/%0*/%1./new?template=b.yml")
			for address, base in pairs({ ["{owner}/{repo}"] = "o/r", ["{repo}/{owner}"] = "r/o" }) do
				helpers.assert_eq(IssueLink.build_url(templates_with({ issue_new_url = address }), REPOSITORY, "bug"),
					base .. "?template=b.yml")
			end
		end)
	end)
end

--- The cuts at each byte budget.
local function budget_cases(helpers, IssueLink, url_of)
	helpers.describe("issue link behaviour: the URL budgets", function()
		helpers.it("cuts at the first byte over the URL budget and not before", function()
			local whole = BASE .. "&one=abcdef"
			helpers.assert_eq(url_of({ max_url_bytes = #whole }, { one = "abcdef" }), whole)
			helpers.assert_eq(url_of({ max_url_bytes = #whole - 1 }, { one = "abcdef" }), BASE .. "&one=abcd~")
			helpers.assert_eq(url_of({ max_url_bytes = #whole - 4 }, { one = "abcdef" }), BASE .. "&one=a~")
			helpers.assert_eq(url_of({ max_url_bytes = #whole - 5 }, { one = "abcdef" }), BASE)
		end)

		helpers.it("measures the login redirect with every reserved character encoded again", function()
			local whole = BASE .. "&one=%20%20%20%20"
			-- Outside the unreserved set: ":", "/" four times, "?", "=" twice, "&", "%" four times
			local redirect = #LOGIN + #whole + 2 * 13
			local limits = { login_redirect_prefix = LOGIN, max_redirect_bytes = redirect }
			helpers.assert_eq(url_of(limits, { one = "    " }), whole)
			limits.max_redirect_bytes = redirect - 1
			helpers.assert_eq(url_of(limits, { one = "    " }), BASE .. "&one=%20%20%20~")
			limits.max_redirect_bytes = redirect - 4
			helpers.assert_eq(url_of(limits, { one = "    " }), BASE .. "&one=%20%20%20~")
			limits.max_redirect_bytes = redirect - 5
			helpers.assert_eq(url_of(limits, { one = "    " }), BASE .. "&one=%20%20~")
		end)

		helpers.it("keeps the unreserved punctuation of a redirect at one byte", function()
			local whole = BASE .. "&one=a-b.c_d~"
			local limits = { login_redirect_prefix = LOGIN, max_redirect_bytes = #LOGIN + #whole + 2 * 9 }
			helpers.assert_eq(url_of(limits, { one = "a-b.c_d~" }), whole)
		end)

		helpers.it("counts a marker's own second encoding in the redirect budget", function()
			local limits = { login_redirect_prefix = LOGIN, truncation_marker = " ",
				max_redirect_bytes = #LOGIN + #BASE + 2 * 7 + #"&one=" + 2 * 2 + 5 }
			-- Five bytes are left after "&one=": the marker alone takes them
			helpers.assert_eq(url_of(limits, { one = "abcdefgh" }), BASE)
			limits.max_redirect_bytes = limits.max_redirect_bytes + 1
			helpers.assert_eq(url_of(limits, { one = "abcdefgh" }), BASE .. "&one=a%20")
		end)

		helpers.it("gives each budget its own room when a marker weighs them differently", function()
			-- A space takes 3 bytes and 5 in the redirect; the letters of a marker take the same in both
			local function cut(value, marker, url_slack, redirect_slack)
				local whole = BASE .. "&one=" .. IssueLink.percent_encode(value)
				local _, reserved = whole:gsub("[^%w%-%._~]", "")
				return url_of({ truncation_marker = marker, login_redirect_prefix = LOGIN, max_url_bytes = #whole + url_slack,
					max_redirect_bytes = #LOGIN + #whole + 2 * reserved + redirect_slack }, { one = value })
			end
			helpers.assert_eq(cut("b ", "xyz", 0, -1), BASE .. "&one=bxyz")
			helpers.assert_eq(cut("bc ", "wxyz", 0, -1), BASE .. "&one=bwxyz")
			-- The byte the URL budget has left holds one more letter
			helpers.assert_eq(cut("bc ", "wxyz", 1, -1), BASE .. "&one=bcwxyz")
			helpers.assert_eq(cut("baaaaa", " ", -2, 0), BASE .. "&one=b%20")
			helpers.assert_eq(cut("bcaaaa", " ", -2, 1), BASE .. "&one=b%20")
			helpers.assert_eq(cut("bcaaaa", " ", -1, 1), BASE .. "&one=bc%20")
		end)

		helpers.it("drops one field after another until the address fits", function()
			helpers.assert_eq(url_of({ max_url_bytes = #BASE }, { title = "t", one = "x", two = "y" }), BASE)
		end)

		helpers.it("ends a cut field with its note, and ignores a note that is not a line", function()
			local values, budget = { one = ("a"):rep(60) }, { max_url_bytes = #BASE + #"&one=a~%0A%0Ahi" }
			helpers.assert_eq(url_of(budget, values, { one = "hi" }), BASE .. "&one=a~%0A%0Ahi")
			for _, notes in ipairs({ { one = "" }, { one = 12 }, { two = "hi" }, "notes" }) do
				helpers.assert_eq(url_of(budget, values, notes), BASE .. "&one=" .. ("a"):rep(9) .. "~")
			end
		end)

		helpers.it("leaves the first fields whole once the last one is cut", function()
			local whole = BASE .. "&one=abc&two=defgh"
			helpers.assert_eq(url_of({ max_url_bytes = #whole - 1 }, { one = "abc", two = "defgh" }),
				BASE .. "&one=abc&two=def~")
		end)
	end)
end

--- The exact refusals of a build.
local function refusal_cases(helpers, IssueLink, url_of, raises)
	helpers.describe("issue link behaviour: refusals", function()
		--- Asserts the refusal of a build.
		--- @param message string
		--- @param templates any
		--- @param repository any
		--- @param template_id any
		local function refuses(message, templates, repository, template_id)
			raises(THIS_FILE, function() IssueLink.build_url(templates, repository, template_id, { one = "x" }) end, message)
		end

		helpers.it("refuses an unknown template by its name", function()
			refuses('issue_link: unknown template "idea"', templates_with(), REPOSITORY, "idea")
			refuses('issue_link: unknown template "bug"', nil, REPOSITORY, "bug")
			refuses('issue_link: unknown template "bug"', { templates = "bug" }, REPOSITORY, "bug")
			refuses('issue_link: unknown template "bug"', { templates = { bug = "b.yml" } }, REPOSITORY, "bug")
			refuses('issue_link: unknown template "nil"', templates_with(), REPOSITORY, nil)
		end)

		helpers.it("refuses a repository without both of its names", function()
			for _, repository in ipairs({ "o/r", {}, { owner = "o" }, { repo = "r" }, { owner = "", repo = "r" },
				{ owner = "o", repo = "" }, { owner = 1, repo = "r" }, { owner = "o", repo = 1 } }) do
				refuses("issue_link: the repository needs an owner and a repo", templates_with(), repository, "bug")
			end
		end)

		helpers.it("refuses an address that lacks one of its two places", function()
			for _, address in ipairs({ "https://h/{owner}", "https://h/{repo}", "https://h" }) do
				refuses("issue_link: issue_new_url must contain {owner} and {repo}",
					templates_with({ issue_new_url = address }), REPOSITORY, "bug")
			end
		end)

		helpers.it("refuses a redirect budget without its prefix", function()
			refuses("issue_link: max_redirect_bytes needs login_redirect_prefix",
				templates_with({ max_redirect_bytes = 1000 }), REPOSITORY, "bug")
		end)

		helpers.it("gives the bytes and the budget when the template alone does not fit", function()
			helpers.assert_eq(url_of({ max_url_bytes = #BASE }, { one = "x" }), BASE)
			refuses(string.format("issue_link: %d bytes left after every cut, budget %d", #BASE, #BASE - 1),
				templates_with({ max_url_bytes = #BASE - 1 }), REPOSITORY, "bug")
			-- Seven characters of the bare address are encoded again
			local redirect = #LOGIN + #BASE + 2 * 7
			local limits = { login_redirect_prefix = LOGIN, max_redirect_bytes = redirect }
			helpers.assert_eq(url_of(limits, { one = "x" }), BASE)
			limits.max_redirect_bytes = redirect - 1
			refuses(string.format("issue_link: a %d-byte login redirect left after every cut, budget %d", redirect, redirect - 1),
				templates_with(limits), REPOSITORY, "bug")
		end)
	end)
end

--- The report cut to whole lines.
local function pasted_cases(helpers, IssueLink, raises)
	helpers.describe("issue link behaviour: the pasted report", function()
		helpers.it("returns a text at its budget unchanged, whatever its type", function()
			helpers.assert_eq(IssueLink.fit_lines("abc", 3, "~", "n"), "abc")
			helpers.assert_eq(IssueLink.fit_lines(1234, 4, "~", "n"), "1234")
		end)

		helpers.it("keeps one more line exactly when its bytes fit with the ending", function()
			local text = "aa\nbb\ncc\n" .. ("d"):rep(20)
			helpers.assert_eq(IssueLink.fit_lines(text, 13, "~", "n"), "aa\nbb\ncc\n~\n\nn")
			helpers.assert_eq(IssueLink.fit_lines(text, 12, "~", "n"), "aa\nbb\n~\n\nn")
			helpers.assert_eq(IssueLink.fit_lines(text, 10, "~", "n"), "aa\nbb\n~\n\nn")
			helpers.assert_eq(IssueLink.fit_lines(text, 9, "~", "n"), "aa\n~\n\nn")
			helpers.assert_eq(IssueLink.fit_lines(text, 7, "~", "n"), "aa\n~\n\nn")
			raises(THIS_FILE, function() IssueLink.fit_lines(text, 6, "~", "n") end,
				"issue_link: not one line fits 6 bytes with its ending")
		end)

		helpers.it("counts the fence that closes an open block", function()
			local text = "```lua\nx\n```\n" .. ("d"):rep(20)
			helpers.assert_eq(IssueLink.fit_lines(text, 17, "~", "n"), "```lua\nx\n```\n~\n\nn")
			helpers.assert_eq(IssueLink.fit_lines("```lua\nxx\n" .. text, 18, "~", "n"), "```lua\nxx\n```\n~\n\nn")
			raises(THIS_FILE, function() IssueLink.fit_lines("```lua\nxx\n" .. text, 17, "~", "n") end,
				"issue_link: not one line fits 17 bytes with its ending")
		end)

		helpers.it("never keeps an opening fence alone, and keeps a closed block closed once", function()
			local text = "a\n```\n" .. ("d"):rep(20)
			helpers.assert_eq(IssueLink.fit_lines(text, 20, "~", "n"), "a\n~\n\nn")
			helpers.assert_eq(IssueLink.fit_lines("z\n" .. text, 20, "~", "n"), "z\na\n~\n\nn")
			raises(THIS_FILE, function() IssueLink.fit_lines("```\n" .. ("d"):rep(20), 20, "~", "n") end,
				"issue_link: not one line fits 20 bytes with its ending")
			helpers.assert_eq(IssueLink.fit_lines("```\nx\n```\nb\n" .. ("d"):rep(20), 16, "~", "n"),
				"```\nx\n```\nb\n~\n\nn")
		end)

		helpers.it("treats backticks inside a line as text", function()
			helpers.assert_eq(IssueLink.fit_lines("a ```\nb\n" .. ("d"):rep(20), 12, "~", "n"), "a ```\nb\n~\n\nn")
		end)
	end)
end

return function(helpers)
	local raises = require("tests.lua.diagnostics.raised_message")
	local IssueLink = require("diagnostics.engine.reports.issue_link")

	--- Builds the URL of the small document.
	--- @param changes table|nil
	--- @param values any
	--- @param notes any
	--- @return string
	local function url_of(changes, values, notes)
		return IssueLink.build_url(templates_with(changes), REPOSITORY, "bug", values, notes)
	end

	encoding_cases(helpers, IssueLink)
	address_cases(helpers, IssueLink, url_of)
	budget_cases(helpers, IssueLink, url_of)
	refusal_cases(helpers, IssueLink, url_of, raises)
	pasted_cases(helpers, IssueLink, raises)
end
