--- tests/unit/ai/engine/remote/test_entry_names_mutation.lua

--- ==============================================================================
--- MODULE: API Entry Names Pins
--- DESCRIPTION:
--- Pins the branches of _shared/ai/engine/api/entry_names.lua that the shared
--- vectors leave open: non-string addresses, scheme and userinfo stripping, the
--- order suffix past two and the separation of name and host when counting.
--- ==============================================================================

local helpers = require("tests.helpers")

local EntryNames = require("ai.engine.api.entry_names")

--- @return table entry One resolved entry.
local function entry(provider, model, base_url)
	return { provider = provider, model = model, base_url = base_url }
end





-- ============================================
-- ============================================
-- ======= 1/ Host ============================
-- ============================================
-- ============================================

helpers.describe("entry_names.host", function()
	local rows = {
		{ "git+ssh.x-1://h.example/v1", "h.example" },
		{ "h.example/redirect/http://other.example", "h.example" },
		{ "https://h.example/a@b", "h.example" },
		{ "https://h.example?u=a@b", "h.example" },
		{ "https://h.example#a@b", "h.example" },
		{ "https://h.example#frag", "h.example" },
		{ "https://user:secret@H.Example:8443/v1", "h.example:8443" },
		{ "\t https://h.example \n", "h.example" },
		{ "https://", "" },
		{ "/only/a/path", "" },
	}
	for _, row in ipairs(rows) do
		helpers.it("reads the host of " .. string.format("%q", row[1]), function()
			helpers.assert_eq(EntryNames.host(row[1]), row[2])
			helpers.assert_eq(select("#", EntryNames.host(row[1])), 1)
		end)
	end

	helpers.it("names no host for a value that is not a string", function()
		helpers.assert_eq(EntryNames.host(nil), "")
		helpers.assert_eq(EntryNames.host(42), "")
		helpers.assert_eq(EntryNames.host({}), "")
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Names ===========================
-- ============================================
-- ============================================

helpers.describe("entry_names.names", function()
	helpers.it("counts the order past two at one host", function()
		local url = "https://h.example/v1"
		helpers.assert_eq(EntryNames.names({ entry("p", "m", url), entry("p", "m", url), entry("p", "m", url) }),
			{ "p/m (h.example)", "p/m (h.example, 2)", "p/m (h.example, 3)" })
	end)

	helpers.it("numbers entries without any address from the second one", function()
		helpers.assert_eq(EntryNames.names({ entry("p", "m"), entry("p", "m"), entry("p", "m") }),
			{ "p/m", "p/m (2)", "p/m (3)" })
	end)

	helpers.it("orders each host and each name on its own", function()
		helpers.assert_eq(EntryNames.names({
			entry("p", "m", "http://a"), entry("p", "n", "http://a"), entry("p", "m", ""),
			entry("p", "n", "http://a"), entry("p", "m", "http://a"),
		}), { "p/m (a)", "p/n (a)", "p/m", "p/n (a, 2)", "p/m (a, 2)" })
	end)

	helpers.it("never mixes a model with the start of another entry's host", function()
		helpers.assert_eq(EntryNames.names({
			entry("p", "m", "x"), entry("p", "m", "x"), entry("p", "mx"), entry("p", "mx"),
		}), { "p/m (x)", "p/m (x, 2)", "p/mx", "p/mx (2)" })
	end)

	helpers.it("keeps the same model of two providers plain", function()
		helpers.assert_eq(EntryNames.names({ entry("a", "m", "http://h"), entry("b", "m", "http://h") }),
			{ "a/m", "b/m" })
	end)

	helpers.it("never reads a stored name and leaves the entries untouched", function()
		local entries = { { provider = "p", model = "m", base_url = "http://h", name = "typed" } }
		helpers.assert_eq(EntryNames.names(entries), { "p/m" })
		helpers.assert_eq(entries, { { provider = "p", model = "m", base_url = "http://h", name = "typed" } })
	end)
end)
