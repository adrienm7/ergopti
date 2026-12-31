--- common/tests/lua/onboarding/import_request_contract.lua

--- The wizard's import answer across the restart that applies the setup: it is
--- taken once, dropped by a later No, and a dialog or a store that refuses can
--- neither reopen it at every start nor go unreported.
return function(helpers)
	local Request = require("onboarding.engine.import_request")

	--- A Storage port over a table, with refusals to order.
	local function store(refuse)
		local values = {}
		refuse = refuse or {}
		return {
			values = values,
			set = function(key, value) if refuse.set then return false end values[key] = value; return true end,
			get = function(key, default) if values[key] == nil then return default end return values[key] end,
			has = function(key) return values[key] ~= nil end,
			delete = function(key) if refuse.delete then return false end values[key] = nil; return true end,
		}
	end

	helpers.it("(onboarding-import) opens the import once after the restart", function()
		local storage, opened, failed = store(), 0, 0
		local function start()
			return Request.open_pending(storage, function() opened = opened + 1; return true end,
				function() failed = failed + 1 end)
		end
		helpers.assert_eq(start(), false, "nothing was asked for")
		helpers.assert_true(Request.record(storage, true))
		helpers.assert_eq(opened, 0, "the wizard only records the answer")
		helpers.assert_true(start())
		helpers.assert_eq(start(), false, "the next start opens nothing")
		helpers.assert_eq({ opened, failed }, { 1, 0 })
	end)

	helpers.it("(onboarding-import) a later No drops a request still pending", function()
		local storage = store()
		Request.record(storage, true)
		helpers.assert_true(Request.record(storage, false))
		helpers.assert_eq(next(storage.values), nil)
		helpers.assert_eq(Request.take(storage), false)
	end)

	helpers.it("(onboarding-import) reports a dialog that does not open and never retries it", function()
		for _, open in ipairs({ function() return false end, function() error("no window") end }) do
			local storage, failed = store(), 0
			Request.record(storage, true)
			helpers.assert_eq(Request.open_pending(storage, open, function() failed = failed + 1 end), false)
			helpers.assert_eq(failed, 1, "the user is told")
			helpers.assert_eq(Request.take(storage), false)
		end
	end)

	helpers.it("(onboarding-import) opens nothing it could not clear, and says when it could not store", function()
		local stuck = store({ delete = true })
		stuck.values[Request.STORAGE_KEY] = true
		helpers.assert_eq(Request.take(stuck), false, "it would open again at every start")
		helpers.assert_eq(Request.record(store({ set = true }), true), false)
	end)

	helpers.it("(onboarding-import) takes only true or false from the page", function()
		helpers.assert_eq(Request.wanted({ import_now = true }), true)
		helpers.assert_eq(Request.wanted({ import_now = false }), false)
		for _, answers in ipairs({ {}, { import_now = "true" }, { import_now = 1 }, "answers" }) do
			local wanted, refusal = Request.wanted(answers)
			helpers.assert_eq(wanted, nil)
			helpers.assert_eq(type(refusal), "string")
		end
	end)

	helpers.it("(onboarding-widgets) asks for the gallery of the widgets under a request of its own", function()
		local Widgets = require("onboarding.engine.widgets_request")
		helpers.assert_eq(Widgets.wanted({ widgets_now = true }), true)
		helpers.assert_eq(Widgets.wanted({ import_now = true }), nil)
		local storage, opened = store(), 0
		helpers.assert_true(Widgets.record(storage, true))
		helpers.assert_eq(Request.take(storage), false, "it is not the import")
		local function start() return Widgets.open_pending(storage, function() opened = opened + 1 return true end, function() end) end
		helpers.assert_true(start())
		helpers.assert_eq(start(), false, "the next start opens nothing")
		helpers.assert_eq(opened, 1)
	end)
end
