--- _shared/tests/lua/core_ui/webview_page_contract.lua

--- ==============================================================================
--- MODULE: Webview Page Assembly Contract
--- DESCRIPTION:
--- What a window's opening does to its page before showing it: the interface
--- strings it carries, encoded once per catalogue, and its security policy,
--- written tag by tag. Both drivers replay these cases.
---
--- ROOT CAUSE ENCODED:
--- 1. Every opening encoded all interface strings again, 43 to 47 ms for the
---    same bytes, and copied the page twice character by character to change a
---    few tags, 25 ms for 1.6 MB.
--- ==============================================================================

local M = {}

--- The strings of one statement, and how many encodings were needed so far.
local function register_seed_case(helpers)
	helpers.it("(webview-page) encodes the strings once for the same ones, and again for any difference", function()
		local Json = require("core.text.engine.json")
		local Seed = require("core.ui.engine.webview.i18n_seed")
		local encode, encoded = Json.encode, 0
		Json.encode = function(value, ...)
			-- The encoder calls itself for each string of the catalogue.
			if type(value) == "table" then encoded = encoded + 1 end
			return encode(value, ...)
		end
		local ok, err = pcall(function()
			local function expect(strings, statement, encodings)
				helpers.assert_eq(Seed.statement(strings), "window._i18n_strings=" .. statement .. ";")
				helpers.assert_eq(encoded, encodings, "encodings after " .. statement)
			end
			expect({ page = "one", other = "x" }, '{"other":"x","page":"one"}', 1)
			expect({ other = "x", page = "one" }, '{"other":"x","page":"one"}', 1)
			expect({ page = "two", other = "x" }, '{"other":"x","page":"two"}', 2)
			expect({ page = "two" }, '{"page":"two"}', 3)
			expect({ page = "two", added = "</script>" }, '{"added":"\\u003c/script>","page":"two"}', 4)
			local kept = { page = "three" }
			expect(kept, '{"page":"three"}', 5)
			kept.page = "changed in place"
			expect(kept, '{"page":"changed in place"}', 6)
			helpers.assert_eq(Seed.statement({}), nil, "an empty catalogue is refused even after a full one")
			helpers.assert_eq(Seed.statement(nil), nil)
			expect(kept, '{"page":"changed in place"}', 6)
		end)
		Json.encode = encode
		if not ok then error(err, 0) end
	end)
end

local function register_policy_case(helpers)
	local Csp = require("core.ui.engine.webview.document_csp")
	local OLD = '<meta http-equiv="Content-Security-Policy" content="old">'

	helpers.it("(webview-page) replaces each policy and marks each script, whatever surrounds them", function()
		local policy = '<meta http-equiv="Content-Security-Policy" content="' .. Csp.policy("'nonce-ab12='") .. '" />'
		local cases = {
			{ "<head>" .. OLD .. "\n  <script>1</script></head>", "<head>" .. policy .. '<script nonce="ab12=">1</script></head>' },
			{ '<html><head lang="fr"><script src="a.js"></script><script>2</script>' .. OLD,
				'<html><head lang="fr">' .. policy .. '<script nonce="ab12=" src="a.js"></script><script nonce="ab12=">2</script>' },
			{ '<head><meta charset="utf-8">' .. OLD .. OLD, "<head>" .. policy .. '<meta charset="utf-8">' },
			-- Text that only starts like a tag is text.
			{ "<head>a <meta b <script", "<head>" .. policy .. "a <meta b <script" },
			{ "<head>no tag at all", "<head>" .. policy .. "no tag at all" },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(Csp.apply(case[1], "ab12="), case[2]) end
	end)

	helpers.it("(webview-page) authorises inline scripts without a nonce, and refuses what it cannot secure", function()
		local open_policy = '<meta http-equiv="Content-Security-Policy" content="' .. Csp.policy("'unsafe-inline'") .. '" />'
		helpers.assert_eq(Csp.apply("<head>" .. OLD .. "<script>1</script>"), "<head>" .. open_policy .. "<script>1</script>")
		helpers.assert_eq(Csp.apply("<script>1</script>", "ab12="), nil, "a page without a head")
		helpers.assert_eq(Csp.apply("<head><script>1</script>", 'a"b'), nil, "a nonce that would close its attribute")
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("webview page assembly", function()
		register_seed_case(helpers)
		register_policy_case(helpers)
	end)
end

return M
