--- tests/unit/ai/engine/remote/test_model_listing_mutation.lua

--- ==============================================================================
--- MODULE: API Model Listing Plan Pins
--- DESCRIPTION:
--- Pins the bounds, the supported formats, the id filter and every branch of
--- the row plan of _shared/ai/engine/api/model_listing.lua beyond the shared
--- corpus.
--- ==============================================================================

local helpers = require("tests.helpers")

local Listing = require("ai.engine.api.model_listing")

local PENDING = "model_browser.hint_api_listing_pending"
local REFUSED = "model_browser.hint_api_listing_refused"
local UNAVAILABLE = "model_browser.hint_api_listing_unavailable"

--- @return table rows { model, listed } rows in the given order.
local function rows(listed, ...)
	local out = {}
	for index, id in ipairs({ ... }) do out[index] = { model = id, listed = listed } end
	return out
end





-- ============================================
-- ============================================
-- ======= 1/ Bounds and ids ==================
-- ============================================
-- ============================================

helpers.describe("model_listing bounds and ids", function()
	helpers.it("publishes its bounds and hint keys", function()
		helpers.assert_eq(Listing.MAX_MODELS, 200)
		helpers.assert_eq(Listing.MAX_ID_LENGTH, 200)
		helpers.assert_eq(Listing.MAX_ENTRIES, 16)
		helpers.assert_eq(Listing.HINTS, { pending = PENDING, refused = REFUSED, unavailable = UNAVAILABLE })
	end)

	helpers.it("supports exactly the four listing formats", function()
		for _, format in ipairs({ "openai", "anthropic", "gemini", "perplexity_agent" }) do
			helpers.assert_eq(Listing.supported(format), true, format)
		end
		for _, format in ipairs({ "decisions", "backboard", "ollama", "OpenAI", "" }) do
			helpers.assert_eq(Listing.supported(format), false, format)
		end
		helpers.assert_eq(Listing.supported(nil), false)
	end)

	helpers.it("accepts an id up to the length bound", function()
		helpers.assert_eq(Listing.valid_id("a"), true)
		helpers.assert_eq(Listing.valid_id("org/model:v1.2"), true)
		helpers.assert_eq(Listing.valid_id(string.rep("x", 200)), true)
		helpers.assert_eq(Listing.valid_id(string.rep("x", 201)), false)
	end)

	helpers.it("refuses empty, spaced, control and non-string ids", function()
		for _, id in ipairs({ "", "a b", " a", "a ", "a\tb", "a\nb", "a\1b", "a\127b" }) do
			helpers.assert_eq(Listing.valid_id(id), false, string.format("%q", id))
		end
		helpers.assert_eq(Listing.valid_id(nil), false)
		helpers.assert_eq(Listing.valid_id(7), false)
		helpers.assert_eq(Listing.valid_id({ "a" }), false)
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Listing answers =================
-- ============================================
-- ============================================

helpers.describe("model_listing.model_ids", function()
	helpers.it("returns only the ids on success", function()
		local ids, reason = Listing.model_ids("openai", { data = { { id = "b" }, { id = "a" } } })
		helpers.assert_eq(ids, { "a", "b" })
		helpers.assert_nil(reason)
	end)

	helpers.it("returns an empty list for an empty answer", function()
		helpers.assert_eq(Listing.model_ids("openai", { data = {} }), {})
	end)

	helpers.it("reports an unsupported format before reading the body", function()
		local ids, reason = Listing.model_ids("backboard", nil)
		helpers.assert_nil(ids)
		helpers.assert_eq(reason, "unsupported")
	end)

	helpers.it("reports a body without a list as unreadable", function()
		for _, body in ipairs({ "text", 3, false, {}, { data = "x" }, { models = { { name = "m" } } } }) do
			local ids, reason = Listing.model_ids("openai", body)
			helpers.assert_nil(ids)
			helpers.assert_eq(reason, "unreadable")
		end
		local ids, reason = Listing.model_ids("openai", nil)
		helpers.assert_nil(ids)
		helpers.assert_eq(reason, "unreadable")
	end)

	helpers.it("reads models for gemini and data for the other formats", function()
		local body = { data = { { id = "from-data" } }, models = { { name = "from-models" } } }
		helpers.assert_eq(Listing.model_ids("gemini", body), { "from-models" })
		for _, format in ipairs({ "openai", "anthropic", "perplexity_agent" }) do
			helpers.assert_eq(Listing.model_ids(format, body), { "from-data" }, format)
		end
		local ids, reason = Listing.model_ids("gemini", { data = {} })
		helpers.assert_nil(ids)
		helpers.assert_eq(reason, "unreadable")
	end)

	helpers.it("prefers the id and falls back to the name when the id is not text", function()
		helpers.assert_eq(Listing.model_ids("openai", { data = {
			{ id = "the-id", name = "the-name" },
			{ id = {}, name = "null-id" },
			{ id = 4, name = "numeric-id" },
			{ name = "no-id" },
			"a-bare-string",
			{},
		} }), { "no-id", "null-id", "numeric-id", "the-id" })
	end)

	helpers.it("strips one leading models/ for gemini only", function()
		local items = { { name = "models/a" }, { name = "models/models/b" }, { name = "x/models/c" },
			{ name = "models/" }, { name = "models-d" } }
		helpers.assert_eq(Listing.model_ids("gemini", { models = items }),
			{ "a", "models-d", "models/b", "x/models/c" })
		helpers.assert_eq(Listing.model_ids("openai", { data = { { id = "models/a" } } }), { "models/a" })
	end)

	helpers.it("deduplicates after stripping the prefix", function()
		helpers.assert_eq(Listing.model_ids("gemini", { models = { { name = "models/a" }, { name = "a" } } }), { "a" })
	end)

	helpers.it("keeps exactly the first MAX_MODELS ids in sorted order", function()
		for _, count in ipairs({ 199, 200, 201, 260 }) do
			local data = {}
			for index = count, 1, -1 do data[#data + 1] = { id = string.format("m%03d", index) } end
			local ids = Listing.model_ids("openai", { data = data })
			local kept = math.min(count, 200)
			helpers.assert_eq(#ids, kept, "count " .. count)
			helpers.assert_eq(ids[1], "m001")
			helpers.assert_eq(ids[kept], string.format("m%03d", kept))
		end
	end)
end)





-- ============================================
-- ============================================
-- ======= 3/ Name parts ======================
-- ============================================
-- ============================================

helpers.describe("model_listing.name_parts", function()
	local cases = {
		{ "p/m", "m", "p", "" },
		{ "p/m (h)", "m", "p", " (h)" },
		{ "p/m (h, 2)", "m", "p", " (h, 2)" },
		{ "prov/a.b-c+d (h)", "a.b-c+d", "prov", " (h)" },
		{ "p/axb", "a.b", "p/axb", "" },
		{ "p/mx", "m", "p/mx", "" },
		{ "p/m ", "m", "p/m ", "" },
		{ "p/m(h)", "m", "p/m(h)", "" },
		{ "p/m x", "m", "p/m x", "" },
		{ "/m", "m", "", "" },
		{ "p-m", "m", "p-m", "" },
		{ "p/ (h)", "", "p/ (h)", "" },
	}
	for _, case in ipairs(cases) do
		helpers.it(string.format("splits %q around %q", case[1], case[2]), function()
			local base, suffix = Listing.name_parts(case[1], case[2])
			helpers.assert_eq(base, case[3])
			helpers.assert_eq(suffix, case[4])
		end)
	end

	helpers.it("keeps the whole name when the model is not a string", function()
		for _, model in ipairs({ false, 5, {} }) do
			local base, suffix = Listing.name_parts("p/5", model)
			helpers.assert_eq(base, "p/5")
			helpers.assert_eq(suffix, "")
		end
		local base, suffix = Listing.name_parts("p/m", nil)
		helpers.assert_eq(base, "p/m")
		helpers.assert_eq(suffix, "")
	end)

	helpers.it("requires a name", function()
		local err = helpers.assert_throws(function() Listing.name_parts(nil, "m") end)
		helpers.assert_contains(tostring(err), "api_model_listing.name_parts requires a name")
	end)
end)





-- ============================================
-- ============================================
-- ======= 4/ Row plan ========================
-- ============================================
-- ============================================

helpers.describe("model_listing.plan", function()
	helpers.it("requires an entry view", function()
		local err = helpers.assert_throws(function() Listing.plan(nil, nil) end)
		helpers.assert_contains(tostring(err), "api_model_listing.plan requires an entry view")
	end)

	helpers.it("shows a decisions entry's one model, whatever the listing says", function()
		local view = { format = "decisions", model = "jev", default_model = "other", extras = { "x" } }
		helpers.assert_eq(Listing.plan(view, { state = "listed", ids = { "y" } }), { models = rows(false, "jev") })
		view.model = ""
		helpers.assert_eq(Listing.plan(view, nil), { models = {} })
	end)

	helpers.it("lists the provider's ids in their order, adding no default or extra", function()
		local view = { model = "b", default_model = "d", extras = { "e" } }
		helpers.assert_eq(Listing.plan(view, { state = "listed", ids = { "c", "b", "c", "bad id", "a" } }),
			{ models = rows(true, "c", "b", "a") })
	end)

	helpers.it("puts an omitted configured model first, unlisted", function()
		local plan = Listing.plan({ model = "mine" }, { state = "listed", ids = { "a" } })
		helpers.assert_eq(plan, { models = { { model = "mine", listed = false }, { model = "a", listed = true } } })
	end)

	helpers.it("draws the fallback rows: model, default, then sorted extras, each once", function()
		local extras = { "z", "def", "bad id", "a", "z", "cfg" }
		local plan = Listing.plan({ model = "cfg", default_model = "def", extras = extras }, nil)
		helpers.assert_eq(plan, { models = rows(false, "cfg", "def", "a", "z"), typed = { hint_key = UNAVAILABLE } })
		helpers.assert_eq(extras, { "z", "def", "bad id", "a", "z", "cfg" }, "the catalogue list is not reordered")
	end)

	helpers.it("ignores extras that are not a list", function()
		helpers.assert_eq(Listing.plan({ model = "m", extras = "abc" }, nil),
			{ models = rows(false, "m"), typed = { hint_key = UNAVAILABLE } })
	end)

	helpers.it("falls back when the listing is not a usable listed answer", function()
		local view = { model = "m" }
		local cases = {
			{ "not a table", "listed", UNAVAILABLE },
			{ "ids missing", { state = "listed" }, UNAVAILABLE },
			{ "ids not a list", { state = "listed", ids = "abc" }, UNAVAILABLE },
			{ "ids empty", { state = "listed", ids = {}, reason = "refused" }, UNAVAILABLE },
			{ "pending with ids", { state = "pending", ids = { "a" } }, PENDING },
			{ "pending with a reason", { state = "pending", reason = "refused" }, PENDING },
			{ "refused", { state = "failed", reason = "refused" }, REFUSED },
			{ "failed with ids", { state = "failed", reason = "refused", ids = { "a" } }, REFUSED },
			{ "unreadable", { state = "failed", reason = "unreadable" }, UNAVAILABLE },
			{ "unsupported", { state = "failed", reason = "unsupported" }, UNAVAILABLE },
			{ "a refusal without the failed state", { reason = "refused" }, UNAVAILABLE },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Listing.plan(view, case[2]), { models = rows(false, "m"), typed = { hint_key = case[3] } },
				case[1])
		end
	end)
end)
