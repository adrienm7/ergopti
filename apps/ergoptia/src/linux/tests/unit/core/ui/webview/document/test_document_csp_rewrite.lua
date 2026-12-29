--- tests/unit/core/ui/webview/document/test_document_csp_rewrite.lua

--- ==============================================================================
--- MODULE: Generated Document CSP Rewrite (Linux)
--- DESCRIPTION:
--- The exact policy text and the tag rewriting of a generated document: source
--- policies removed, one policy injected, scripts marked with the nonce.
--- ==============================================================================

local helpers = require("tests.helpers")
local Csp = require("core.ui.engine.webview.document_csp")

local function policy(sources)
	return "default-src 'none'; base-uri 'none'; connect-src 'self' file:; font-src 'self' data:; "
		.. "form-action 'none'; frame-src 'none'; img-src 'self' data: blob: file:; media-src 'none'; "
		.. "object-src 'none'; script-src " .. sources .. "; style-src 'unsafe-inline'; worker-src 'none'"
end

local function meta(sources)
	return '<meta http-equiv="Content-Security-Policy" content="' .. policy(sources) .. '" />'
end

helpers.describe("generated document policy", function()
	helpers.it("publishes the exact directives for a script source list", function()
		helpers.assert_eq(Csp.policy("x y"), policy("x y"))
	end)

	helpers.it("shows pictures of the web in the page that asks for them alone", function()
		local open = Csp.apply("<!doctype html><html lang=\"fr\" data-remote-pictures><head></head>")
		helpers.assert_true(open:find("img-src 'self' data: blob: file: https:;", 1, true) ~= nil, open)
		helpers.assert_true(open:find("connect-src 'self' file:;", 1, true) ~= nil, "and asks nothing itself")
		local closed = Csp.apply("<html><head></head><p data-remote-pictures>")
		helpers.assert_nil(closed:find("https:", 1, true))
	end)

	helpers.it("injects after the first head only", function()
		local out, err = Csp.apply('<head lang="fr"><head>a')
		helpers.assert_nil(err)
		helpers.assert_eq(out, '<head lang="fr">' .. meta("'unsafe-inline'") .. "<head>a")
	end)

	helpers.it("removes each source policy however it is written, and no other meta", function()
		local source = "<head><meta charset=\"utf-8\">"
			.. "<meta http-equiv='content-security-policy' content='a'>\n\t"
			.. "<META>"
			.. "<meta  content=\"b\"  http-equiv = \"Content-Security-Policy\" />  "
			.. "<p>x</p><meta name=\"v\">"
		local out = Csp.apply(source)
		-- The lower-case header name is kept: browsers accept it, the source
		-- pages write the canonical spelling.
		helpers.assert_eq(out, "<head>" .. meta("'unsafe-inline'") .. "<meta charset=\"utf-8\">"
			.. "<meta http-equiv='content-security-policy' content='a'>\n\t<META><p>x</p><meta name=\"v\">")
	end)

	helpers.it("removes a single-quoted canonical policy", function()
		local out = Csp.apply("<head><meta http-equiv='Content-Security-Policy' content='a'><b>")
		helpers.assert_eq(out, "<head>" .. meta("'unsafe-inline'") .. "<b>")
	end)

	helpers.it("marks every script with a nonce of the CSP alphabet", function()
		local nonce = "Az09+/=_-"
		local out, err = Csp.apply('<head></head><script>1</script><script src="a"></script><scripts', nonce)
		helpers.assert_nil(err)
		helpers.assert_eq(out, "<head>" .. meta("'nonce-" .. nonce .. "'") .. '</head><script nonce="' .. nonce
			.. '">1</script><script nonce="' .. nonce .. '" src="a"></script><scripts')
	end)

	helpers.it("rewrites a tag that opens the document", function()
		helpers.assert_eq(Csp.apply("<meta http-equiv='Content-Security-Policy' content='a'><head>"),
			"<head>" .. meta("'unsafe-inline'"))
		helpers.assert_eq(Csp.apply("<script></script><head>", "ab"),
			'<script nonce="ab"></script><head>' .. meta("'nonce-ab'"))
	end)

	helpers.it("leaves scripts untouched without a nonce", function()
		helpers.assert_eq(Csp.apply("<head><script>1</script>"), "<head>" .. meta("'unsafe-inline'") .. "<script>1</script>")
	end)

	helpers.it("names what it refuses", function()
		for _, html in ipairs({ 3, false, {} }) do
			local out, err = Csp.apply(html)
			helpers.assert_nil(out)
			helpers.assert_eq(err, "document is not a string")
		end
		local out, err = Csp.apply(nil)
		helpers.assert_nil(out)
		helpers.assert_eq(err, "document is not a string")
		out, err = Csp.apply("<html><body>")
		helpers.assert_nil(out)
		helpers.assert_eq(err, "document has no <head> element")
		for _, nonce in ipairs({ "", "a b", 'a"', "a'", "a;", "é", 7, false }) do
			out, err = Csp.apply("<head>", nonce)
			helpers.assert_nil(out, "nonce " .. tostring(nonce))
			helpers.assert_eq(err, "nonce is not a CSP base64 value")
		end
	end)
end)
