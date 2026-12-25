--- tests/unit/metrics/ui/test_typing_publication_delivery.lua

--- ==============================================================================
--- MODULE: Typing Publication Delivery Tests
--- DESCRIPTION:
--- Observes completion rather than admission for each dashboard data publication.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_delivery = require("tests.support.typing_delivery_fixture")

local PAYLOAD = '{"manifest":{},"app_icons":{},"initial_data":null,"kc_layout":{}}'
local SNAPSHOT = "ERGOPTI_TYPING_METRICS_SNAPSHOT 3 1700000000 " .. #PAYLOAD .. "\n" .. PAYLOAD

--- Returns the index of the last readiness probe for one page capability.
local function last_probe(evaluations, capability)
	for index = #evaluations, 1, -1 do
		if evaluations[index].code == "typeof window." .. capability then return index end
	end
	return nil
end

helpers.describe("typing publication delivery", function()
	for _, route in ipairs({ "manifest", "cache", "live", "reopen" }) do
		for _, outcome in ipairs({ "success", "error", "retired" }) do
			helpers.it("(typing-publication-delivery) " .. route .. " " .. outcome, function()
				with_delivery(function(dashboard, context, timers, errors, successes, evaluations, filesystem)
					local probe
					if route == "manifest" then
						timers[1]()
						context.settle_jobs()
						probe = last_probe(evaluations, "publishTypingMetricsData")
					elseif route == "cache" then
						filesystem.read_with_status = function() return SNAPSHOT, "ok" end
						timers[1]()
						probe = last_probe(evaluations, "publishTypingMetricsData")
					elseif route == "live" then
						helpers.assert_eq(dashboard.push_live_update(), true)
						timers[#timers]()
						context.settle_jobs()
						probe = last_probe(evaluations, "publishTypingMetricsData")
					else
						helpers.assert_eq(dashboard.show(), true)
						probe = #evaluations
					end
					helpers.assert_eq(probe, #evaluations, "the publication is the latest native call")
					if route ~= "reopen" then
						evaluations[probe].done("function", nil)
						helpers.assert_eq(#evaluations, probe + 1)
					end
					helpers.assert_eq(#successes, 0)
					local completion = evaluations[#evaluations].done
					if outcome == "retired" then context.on_close() end
					completion(true, outcome == "error" and { localizedDescription = "PRIVATE_DETAIL" } or nil)
					helpers.assert_eq(#errors, outcome == "error" and 1 or 0, table.concat(errors, " | "))
					local expected_success = outcome == "success" and (route == "manifest" or route == "cache")
					helpers.assert_eq(#successes, expected_success and 1 or 0)
					for _, message in ipairs(errors) do helpers.assert_nil(message:find("PRIVATE_DETAIL", 1, true)) end
				end)
			end)
		end
	end
end)

helpers.describe("typing request response delivery", function()
	for _, route in ipairs({ "manifest", "cache" }) do
		for _, mode in ipairs({ "nil", "throw", "execution_error" }) do
			helpers.it("(typing-publication-delivery) " .. route .. " readiness " .. mode, function()
				with_delivery(function(_, context, timers, errors, successes, evaluations, filesystem)
					context.webview.evaluateJavaScript = function(self, _, done)
						if mode == "throw" then error("PRIVATE_DETAIL") end
						if mode == "nil" then return nil end
						done(nil, {})
						return self
					end
					if route == "cache" then
						filesystem.read_with_status = function() return SNAPSHOT, "ok" end
					end
					timers[1]()
					if route == "manifest" then context.settle_jobs() end
					-- The loading notice and the publication each report their own refusal
					helpers.assert_eq(#errors, route == "manifest" and 2 or 1, table.concat(errors, " | "))
					helpers.assert_eq(#successes, 0)
					helpers.assert_eq(#evaluations, 0)
				end)
			end)
		end
	end
	for _, site in ipairs({ "reset", "range" }) do
		helpers.it("(typing-publication-delivery) " .. site .. " execution refusal is visible", function()
			with_delivery(function(_, context, _, errors, _, evaluations)
				package.loaded["hs.json"].decode = function()
					return { start_date = "2026-09-01", end_date = "2026-09-07", apps = {}, request_id = 1 }
				end
				context.poll()
				evaluations[1].done("request", nil)
				helpers.assert_eq(#evaluations, 2, "range processing must wait for an applied mailbox acknowledgement")
				helpers.assert_true(evaluations[2].code:find("window._lua_request", 1, true) ~= nil)
				if site == "range" then
					evaluations[2].done(true)
					helpers.assert_eq(#evaluations, 2, "range data is projected off the request callback")
					context.settle_jobs()
					helpers.assert_eq(#evaluations, 3)
					helpers.assert_true(evaluations[3].code:find("receive_range_data", 1, true) ~= nil)
					evaluations[3].done(nil, {})
				else
					evaluations[2].done(nil, {})
					helpers.assert_eq(#evaluations, 2, "a failed reset must not dispatch range work")
				end
				helpers.assert_eq(#errors, 1)
			end)
		end)
	end
	helpers.it("(typing-publication-delivery) reopen logging reentry cannot evaluate retired window", function()
		with_delivery(function(dashboard, context, _, _, _, evaluations)
			package.loaded["core.logger.engine.logger"].debug = function(_, template)
				if template:find("already open", 1, true) then context.on_close() end
			end
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(#evaluations, 0)
		end)
	end)
end)

helpers.describe("typing hotstring usage delivery", function()
	-- The driver's cipher: the read must be handed this one.
	local CIPHER = {}

	--- Asks the dashboard for the usage of one range and settles its job.
	local function ask(context, evaluations)
		package.loaded["hs.json"].decode = function()
			return { action = "hotstring_usage", start_date = "2026-01-01", end_date = "2026-01-31", apps = { "Éditeur" }, request_id = 4 }
		end
		context.poll()
		evaluations[1].done("request", nil)
		evaluations[2].done(true)
		helpers.with_stub_scope({ "metrics.engine.privacy.text_cipher" }, function()
			package.loaded["metrics.engine.privacy.text_cipher"] = CIPHER
			context.settle_jobs()
		end)
	end

	helpers.it("(hotstring-ranking) answers the page alone and saves no trigger", function()
		with_delivery(function(_, context, _, errors, _, evaluations, filesystem)
			local asked, saved = nil, 0
			filesystem.write = function() saved = saved + 1 return true end
			package.loaded["metrics.engine.reader.sqlite_reader"].read_hotstring_usage = function(_, query, cipher)
				asked = query
				helpers.assert_true(cipher == CIPHER, "the triggers are opened by the driver's own cipher")
				return { rows = { { trigger = "SECRET", family = "magickey", uses = 2, saved_chars = 8 } },
					unreadable = 0, locked = false, incomplete = false }
			end
			ask(context, evaluations)
			helpers.assert_eq(asked, { start_date = "2026-01-01", end_date = "2026-01-31", apps = { "Éditeur" } })
			helpers.assert_eq(#evaluations, 3)
			helpers.assert_true(evaluations[3].code:find("window.receive_hotstring_usage({", 1, true) ~= nil)
			helpers.assert_true(evaluations[3].code:find('"trigger":"SECRET"', 1, true) ~= nil)
			helpers.assert_true(evaluations[3].code:sub(-3) == ",4)", "the answer names its request")
			helpers.assert_eq(saved, 0, "the ranking never reaches the snapshot")
			helpers.assert_eq(#errors, 0, table.concat(errors, " | "))
		end)
	end)

	helpers.it("(hotstring-ranking) a failed read answers null", function()
		with_delivery(function(_, context, _, _, _, evaluations)
			package.loaded["metrics.engine.reader.sqlite_reader"].read_hotstring_usage = function() error("unreadable") end
			ask(context, evaluations)
			helpers.assert_eq(evaluations[3].code, "window.receive_hotstring_usage(null,4)")
		end)
	end)
end)
