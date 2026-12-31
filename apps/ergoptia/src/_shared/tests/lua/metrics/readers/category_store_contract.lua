--- _shared/tests/lua/metrics/readers/category_store_contract.lua

--- ==============================================================================
--- MODULE: App Category Store Refusals Contract
--- DESCRIPTION:
--- The reason given for each document or edit the category store refuses, and
--- how an empty store is written and the values its two drivers share.
--- app_category_store_corpus.lua replays the shared vectors.
--- ==============================================================================

local M = {}

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
function M.register(helpers)
	local Store = require("metrics.engine.apps.category_store")
	local function answering(document)
		return Store.decode("text", function() return document end)
	end
	local function refused(reason, ...)
		local value, given = ...
		helpers.assert_true(not value, reason)
		helpers.assert_eq(given, reason)
	end

	helpers.describe("app category store refusals (metrics-categories)", function()
		helpers.it("(metrics-categories) holds the values both drivers read", function()
			helpers.assert_eq(Store.LEGACY_SCORE_PREFIX, "app_score.")
			helpers.assert_eq(Store.DEFAULT_CATEGORY, "Unknown")
			helpers.assert_eq(Store.UNEDITED_SCORE, 0)
			helpers.assert_eq(Store.empty(), { apps = {}, legacy = false })
		end)

		helpers.it("(metrics-categories) says which application and why", function()
			local range = "the score of 'App' must be a number between " .. Store.MIN_SCORE .. " and " .. Store.MAX_SCORE
			local model = Store.empty()
			refused("an application name must be a nonempty string", Store.set(model, "", "c", 0))
			refused("an application name must be a nonempty string", Store.set(model, 5, "c", 0))
			refused("the category of 'App' must be a nonempty string", Store.set(model, "App", " ", 0))
			refused(range, Store.set(model, "App", "c", Store.MAX_SCORE + 1))
			refused("the entry of 'App' must be a record", answering({ App = 5 }))
			helpers.assert_eq(model.apps, {})
		end)

		helpers.it("(metrics-categories) says why a whole document is refused", function()
			refused("the store content must be a string", Store.decode(5, function() return {} end))
			refused("the store is not a JSON object", answering("text"))
			refused("unsupported store version: 2", answering({ schema = Store.SCHEMA, version = 2, apps = {} }))
			refused("the store has no apps object", answering({ schema = Store.SCHEMA, version = Store.VERSION }))
			refused("the entry of 'App' must be a record",
				answering({ schema = Store.SCHEMA, version = Store.VERSION, apps = { App = 5 } }))
		end)

		helpers.it("(metrics-categories) writes an empty store as an object", function()
			local text = Store.encode(Store.empty(), function() error("an empty list has no object spelling") end)
			helpers.assert_true(text:find("\"apps\":{}", 1, true) ~= nil, text)
		end)

		helpers.it("(metrics-categories) refuses an empty new name and a damaged import", function()
			local model = Store.empty()
			helpers.assert_true(Store.set(model, "App", "c", 1))
			refused("the new category must be a nonempty string", Store.rename_category(model, "c", " "))
			refused("the entry of 'Other' must be a record", Store.import_missing(model, { Other = 5 }))
			local page = Store.projection(model)
			helpers.assert_eq(page, { App = { type = "c", score = 1 } })
			page.App.score = 0
			helpers.assert_eq(model.apps.App.score, 1, "the page holds a copy")
		end)
	end)
end

return M
