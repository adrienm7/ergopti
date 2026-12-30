--- tests/unit/metrics/engine/context_tracker/test_fresh_sample_evidence.lua

--- ==============================================================================
--- MODULE: Fresh Permission Sample, What It Takes for Evidence (macOS)
--- DESCRIPTION:
--- Without these, an application that refused to say who it is, a window whose
--- title could not be read or a field whose role is unknown is taken for a public
--- one, and the physical keys typed there are recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sample = require("tests.support.metrics.engine.physical_sample_world")

local function raises() error("native refusal", 0) end
local function raises_true() error(true, 0) end
local function answers(value) return function() return value end end

--- Takes one sample whose native read answers the case, and returns its last receipt.
local function take_with(read, answer, prepare)
	local record, taken
	Sample.run(function(s)
		s.answers[read] = answer
		if prepare then prepare(s) end
		taken = s.take()
		record = s.last()
		record.reads = s.reads
	end)
	helpers.assert_eq(taken, true, read .. ": the refusal itself is acknowledged")
	return record
end

helpers.describe("fresh sample: unknown evidence", function()
	helpers.it("allows nothing when one part could not be read", function()
		local refusals = { raises, raises_true, answers(nil) }
		local cases = { front = refusals, bundle = refusals, path = refusals, name = refusals,
			pid = { raises, raises_true, answers(nil), answers(0), answers(-1), answers(42.0), answers("42") },
			window = refusals, ["window application"] = refusals,
			["window pid"] = { raises, raises_true, answers(nil), answers(0), answers(42.0), answers("42"), answers(43) },
			title = { raises, raises_true, answers(nil), answers(7) },
			["application element"] = refusals, focus = refusals,
			role = refusals, subrole = { raises, raises_true } }
		for read, list in pairs(cases) do
			for index, answer in ipairs(list) do
				local record = take_with(read, answer)
				helpers.assert_eq({ record.stage, record.allowed, record.complete }, { "incomplete", false, false },
					read .. " " .. index)
			end
		end
	end)

	helpers.it("reads no field of an application or window it does not know", function()
		local last = { front = "front", window = "window", ["application element"] = "application element",
			focus = "focus" }
		for read, expected in pairs(last) do
			local record = take_with(read, answers(nil))
			local reached = read == "window" and record.reads[7] or record.reads[#record.reads]
			helpers.assert_eq(reached, read == "window" and "application element" or expected, read)
		end
		for _, pid in ipairs({ 0, 42.5, "42" }) do
			local record = take_with("pid", answers(pid))
			helpers.assert_eq(record.reads[#record.reads], "title", tostring(pid))
		end
	end)

	helpers.it("knows every process from the first one", function()
		local record = take_with("pid", answers(1), function(s)
			s.state.active_app_pid = 1
			s.answers["window pid"] = answers(1)
		end)
		helpers.assert_eq({ record.allowed, record.correlated, record.app.pid }, { true, true, 1 })
	end)

	helpers.it("allows nothing when the private markers cannot be read", function()
		local i18n
		Sample.run(function(s)
			i18n = package.loaded["core.i18n.engine.i18n"]
			local get = i18n.get
			i18n.get = raises
			helpers.assert_eq(s.take(), true)
			helpers.assert_eq({ s.last().stage, s.last().allowed }, { "incomplete", false })
			i18n.get = get
		end)
	end)
end)

helpers.describe("fresh sample: private and secure contexts", function()
	helpers.it("are recognized and not allowed", function()
		local cases = {
			{ "title", answers("Trip — Incognito"), { true, false } },
			{ "role", answers("AXSecureTextField"), { false, true } },
			{ "subrole", answers("AXSecureTextField"), { false, true } },
		}
		for _, case in ipairs(cases) do
			local record = take_with(case[1], case[2])
			helpers.assert_eq({ record.stage, record.allowed, record.private, record.secure },
				{ "complete", false, case[3][1], case[3][2] }, case[1])
		end
	end)

	helpers.it("include a password manager whatever its field", function()
		local record = take_with("name", answers("1Password"), function(s) s.state.active_app_name = "1Password" end)
		helpers.assert_eq({ record.stage, record.allowed, record.secure }, { "complete", false, true })
	end)

	helpers.it("are allowed only where the user switched their filter off", function()
		local record = take_with("title", answers("Trip — Incognito"),
			function(s) s.state.private_filter_enabled = false end)
		helpers.assert_eq({ record.allowed, record.private }, { true, true })
		record = take_with("role", answers("AXSecureTextField"),
			function(s) s.state.secure_field_filter_enabled = false end)
		helpers.assert_eq({ record.allowed, record.secure }, { true, true })
	end)

	helpers.it("keep the excluded applications, the authentication window and a pending refresh out", function()
		local cases = {
			function(s) s.state.disabled_apps = { { bundleID = "id.Notes" } } end,
			function(s) s.state.foreground_refresh_pending = true end,
			function(s)
				s.answers.bundle = answers("com.apple.SecurityAgent")
				s.state.active_app_bundle = "com.apple.SecurityAgent"
			end,
		}
		for index, prepare in ipairs(cases) do
			helpers.assert_eq(take_with("none", nil, prepare).allowed, false, tostring(index))
		end
		local record = take_with("none", nil, function(s)
			cases[3](s)
			s.state.system_auth_filter_enabled = false
		end)
		helpers.assert_eq(record.allowed, true, "its filter is off")
	end)
end)

helpers.describe("fresh sample: permission", function()
	helpers.it("is refused for another application than the one recorded, or by its owner", function()
		for name, value in pairs({ active_app_name = "Mail", active_app_bundle = "id.Mail",
			active_app_path = "/Mail.app", active_app_pid = 43 }) do
			local record = take_with("none", nil, function(s) s.state[name] = value end)
			helpers.assert_eq({ record.stage, record.allowed }, { "complete", false }, name)
		end
		helpers.assert_eq(take_with("none", nil, function(s) s.permit = answers(false) end).allowed, false)
		Sample.run(function(s)
			s.permit = answers("yes")
			helpers.assert_eq(s.take(), false)
			helpers.assert_eq(s.failures, { "Physical persistence predicate failed" })
		end)
	end)

	helpers.it("needs a running, unpaused engine, and then reads nothing", function()
		for index, prepare in ipairs({ function(s) s.pause = answers(true) end,
			function(s) s.state.is_enabled = false end }) do
			local record = take_with("none", nil, prepare)
			helpers.assert_eq({ record.stage, record.allowed, record.reads }, { "incomplete", false, {} }, tostring(index))
		end
	end)

	helpers.it("ends the subscription when the pause gives no answer", function()
		for index, pause in ipairs({ raises, raises_true, answers(nil), answers("no") }) do
			Sample.run(function(s)
				s.pause = pause
				helpers.assert_eq(s.take(), false, tostring(index))
				helpers.assert_eq({ s.failures, s.reads }, { { "Invalid physical context pause predicate" }, {} })
			end)
		end
	end)
end)
