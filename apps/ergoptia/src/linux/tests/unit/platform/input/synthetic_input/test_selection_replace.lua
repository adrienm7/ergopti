--- tests/unit/platform/input/synthetic_input/test_selection_replace.lua

--- ==============================================================================
--- MODULE: Replacing the Selection That Was Read
--- DESCRIPTION:
--- The write half of the native selection transaction over a scripted helper and
--- output stage: the range is looked at before and after the text is typed, the
--- write is committed only when both looks agree, and whatever ends it early
--- closes the stage once and says what may have been typed.
--- ==============================================================================

local h = require("tests.helpers")
local with_owner = require("tests.support.platform.input.synthetic_input.selection_double").run

local FOCUS = "atspi::1.5:/field"
local ORIGINAL = { bus = ":1.5", path = "/field", role = "text", first = 4, last = 7, text = "btw" }
local UNCERTAIN = "warn: Selected payload may have been written; final selection could not be committed."

--- A copy of an observation with some fields changed.
local function seen(changes)
	local copy = {}
	for name, value in pairs(ORIGINAL) do copy[name] = value end
	for name, value in pairs(changes or {}) do copy[name] = value end
	return copy
end

--- Runs a case over a selection already read and a scripted output stage.
--- @param changes table|nil World fields; `stage` overrides the stage's methods.
--- @param body function Receives (w): w.replace(text) starts, w.look(observation) answers
---   the helper, w.told is every answer, w.steps the stage's calls in order.
local function with_selection(changes, body)
	local merged = { allowed = true, here = true, cached_here = true }
	for name, value in pairs(changes or {}) do merged[name] = value end
	merged.capture = merged.capture or function() return merged.place end
	with_owner(merged, function(owner, w)
		w.owner, w.steps, w.told, w.asked = owner, {}, {}, 0
		w.place = w.place or { current = function() return w.here end, cached = function() return w.cached_here end }
		merged.place = w.place
		function w.authorized() w.asked = w.asked + 1; if w.on_authorized then w.on_authorized(w.asked) end; return w.allowed end
		owner.read(FOCUS, function() return true end, function(_, _, _, receipt) w.receipt = receipt end)
		w.answer(seen()); w.settle()
		local function step(name, answer)
			return function()
				w.steps[#w.steps + 1] = name
				local override = w[name]
				if type(override) == "function" then return override() end
				if override ~= nil then return override end
				return answer
			end
		end
		w.stage = { prepare = step("prepare", true), payload = step("payload", { ok = true, payload_written = true, native_cleanup_ok = true }),
			reselect = step("reselect", { ok = true, native_cleanup_ok = true }), close = step("close", true) }
		function w.construct(text, publication)
			w.built, w.publication = text, publication
			return w.stage
		end
		function w.replace(text, construct, on_payload)
			w.accepted = owner.replace_staged(w.receipt, text or "été", w.authorized, construct or w.construct, function(...) w.told[#w.told + 1] = { ... } end, on_payload)
			return w.accepted
		end
		function w.look(observation) w.answer(observation); w.settle() end
		--- Runs the write to its end, each look seeing what it should.
		function w.whole()
			w.replace()
			if #w.told == 0 then w.look(seen()) end
			if #w.told == 0 then w.look(seen({ text = "été" })) end
		end
		body(w)
	end)
end

--- What a write that did not commit answers.
local function failed(cleanup, written, phase)
	return { false, { ok = false, cleanup_ok = cleanup, payload_written = written, failed_phase = phase or "selection observation" } }
end

h.describe("selection replace: a whole write", function()
	h.it("looks, types, looks again, selects the new text and closes", function()
		with_selection(nil, function(w)
			local payloads = 0
			h.assert_eq(w.replace("été", nil, function() payloads = payloads + 1 end), true)
			h.assert_eq({ w.built, w.steps, w.told, w.owner.is_settled() }, { "été", { "prepare" }, {}, false })
			h.assert_eq({ w.publication.current(), w.publication.cached() }, { true, true })
			w.look(seen())
			h.assert_eq({ w.steps, payloads, w.requests[3].options.span }, { { "prepare", "payload" }, 1, { first = 4, last = 7 } })
			w.look(seen({ text = "été" }))
			h.assert_eq(w.steps, { "prepare", "payload", "reselect", "close" })
			h.assert_eq(w.told, { { true, { ok = true, cleanup_ok = true, payload_written = true, failed_phase = "selection observation" } } })
			h.assert_eq({ w.logs, w.owner.is_settled(), w.publication.current(), w.publication.cached() }, { {}, true, false, false })
		end)
	end)

	h.it("counts characters and keeps one deadline for the whole write", function()
		with_selection(nil, function(w)
			w.replace("☃")
			w.now = w.now + 20
			w.look(seen())
			h.assert_eq({ w.requests[2].options.timeout_ms, w.requests[3].options.timeout_ms, w.requests[3].options.span }, { 50, 30, { first = 4, last = 5 } })
		end)
	end)

	h.it("uses a selection once", function()
		with_selection(nil, function(w)
			w.whole()
			h.assert_eq({ w.replace(), w.told[2], #w.steps }, { false, { false }, 4 })
		end)
	end)

	h.it("needs a text, a selection that was read, a stage and someone to tell", function()
		with_selection(nil, function(w)
			for name, start in pairs({ empty = function() return w.replace("") end, number = function() return w.replace(7) end, broken = function() return w.replace("\255") end,
				stage = function() return w.replace("x", "y") end, observer = function() return w.replace("x", nil, 7) end }) do
				w.told = {}
				h.assert_eq({ start(), w.told, w.steps }, { false, { { false } }, {} }, name)
			end
			local receipt = w.receipt
			w.receipt = {}
			h.assert_eq(w.replace(), false)
			w.receipt = receipt
			local ok, err = pcall(w.owner.replace_staged, receipt, "x", w.authorized, w.construct, nil)
			h.assert_eq(ok, false)
			h.assert_contains(err, "selection replacement callback required")
			h.assert_eq(w.replace(), true, "a refused request spends nothing")
		end)
	end)

	h.it("comes alone", function()
		with_selection(nil, function(w)
			w.replace()
			local second = {}
			h.assert_eq(w.owner.replace_staged(w.receipt, "x", w.authorized, w.construct, function(...) second = { ... } end), false)
			h.assert_eq(second, { false })
			h.assert_eq(w.owner.read(FOCUS, function() return true end, function(...) second = { ... } end), false)
			h.assert_eq(second[3], "selection_unavailable")
		end)
		with_selection(nil, function(w)
			w.owner.read(FOCUS, function() return true end, function() end)
			h.assert_eq({ w.replace(), w.told }, { false, { { false } } }, "nor during a read")
			w.settle()
			h.assert_eq(w.replace(), true)
			w.look(nil)
			w.owner.stop()
			h.assert_eq(w.replace(), false)
		end)
	end)
end)

h.describe("selection replace: its place", function()
	h.it("types nothing before the place is known to be the one", function()
		for name, change in pairs({
			refused = function(w) w.allowed = false end, private = function(w) w.blocked = true end, moved = function(w) w.focus = "x" end, away = function(w) w.here = false end,
			uncached = function(w) w.cached_here = false end, vague = function(w) w.here = 1 end, raising = function(w) w.place.current = function() error("x") end end,
			["no place"] = function(w) w.place.current = nil end, ["no cache"] = function(w) w.place.cached = 7 end, disguised = function(w) setmetatable(w.place, {}) end,
			late = function(w) w.timeout = 0 end,
		}) do
			with_selection(nil, function(w)
				change(w)
				h.assert_eq({ w.replace(), w.told, w.steps, w.built, #w.requests, w.owner.is_settled() }, { false, { { false } }, {}, nil, 1, true }, name)
			end)
		end
		for _, capture in ipairs({ function() return nil end, function() return "x" end, function() error("gone") end }) do
			with_selection({ capture = capture }, function(w) h.assert_eq({ w.replace(), w.told, w.built }, { false, { { false } } }) end)
		end
	end)

	h.it("asks the exact field", function()
		local asked
		with_selection({ capture = function(focus) asked = focus end }, function(w) w.replace() end)
		h.assert_eq(asked, FOCUS)
	end)

	h.it("is checked at each step, and the first refusal ends the write", function()
		local whole
		with_selection(nil, function(w) w.whole(); whole = w.asked end)
		h.assert_true(whole > 12, tostring(whole))
		for lost_at = 1, whole do
			with_selection(nil, function(w)
				w.on_authorized = function(count) if count >= lost_at then w.allowed = false end end
				w.whole()
				h.assert_eq({ #w.told, w.told[1][1], w.owner.is_settled() }, { 1, false, true }, "lost at " .. lost_at)
				h.assert_eq(w.steps[#w.steps], w.built and "close" or nil, "lost at " .. lost_at)
				local typed = false
				for _, one in ipairs(w.steps) do typed = typed or one == "payload" end
				h.assert_eq(w.logs, typed and { UNCERTAIN } or {}, "lost at " .. lost_at)
			end)
		end
	end)

	h.it("is looked at after each step, and what follows is not done", function()
		local cases = {
			{ "construct", { "close" }, 1 }, { "prepare", { "prepare", "close" }, 1 }, { "payload", { "prepare", "payload", "close" }, 2 }, { "close", { "prepare", "payload", "reselect", "close" }, 3 },
		}
		for _, once in ipairs({ false, true }) do
			for _, case in ipairs(cases) do
				with_selection(nil, function(w)
					local place = w.place.current
					local function leave() w.here = false end
					function w.place.current() local here = place(); if once then w.here = true end; return here end
					if case[1] == "construct" then
						local construct = w.construct
						w.construct = function(...) leave(); return construct(...) end
					else
						local answer = ({ prepare = true, close = true })[case[1]] or { ok = true, payload_written = true, native_cleanup_ok = true }
						w[case[1]] = function() leave(); return answer end
					end
					w.whole()
					h.assert_eq({ w.accepted, w.steps, #w.requests, w.told[1][1], w.owner.is_settled() }, { true, case[2], case[3], false, true }, case[1])
				end)
			end
		end
	end)
end)

h.describe("selection replace: the check it lends", function()
	h.it("does not lend its own check to a check made inside it", function()
		with_selection(nil, function(w)
			local inside
			w.replace()
			w.on_authorized = function() if inside == nil then inside = false; inside = w.publication.current() end end
			h.assert_eq({ w.publication.current(), inside }, { true, false })
		end)
	end)

	h.it("refuses a cached look when the place is only asked, and the other way round", function()
		with_selection(nil, function(w)
			w.replace()
			w.here = false
			h.assert_eq({ w.publication.current(), w.publication.cached() }, { false, true }, "the cached look asks nothing of the application")
			w.here, w.cached_here = true, false
			h.assert_eq({ w.publication.current(), w.publication.cached() }, { false, false })
		end)
	end)
end)

h.describe("selection replace: its two looks", function()
	h.it("types only over the text that was read", function()
		for field, value in pairs({ bus = ":1.6", path = "/other", role = "entry", first = 3, last = 8, text = "btx" }) do
			with_selection(nil, function(w)
				w.replace()
				w.look(seen({ [field] = value }))
				h.assert_eq({ w.steps, w.told, w.logs }, { { "prepare", "close" }, { failed(true, false) }, {} }, field)
			end)
		end
		with_selection(nil, function(w)
			w.replace()
			w.look(nil)
			h.assert_eq({ w.steps, w.told }, { { "prepare", "close" }, { failed(true, false) } })
		end)
	end)

	h.it("commits only when the new text is where it should be", function()
		for field, value in pairs({ bus = ":1.6", path = "/other", role = "entry", first = 3, last = 8, text = "eté" }) do
			with_selection(nil, function(w)
				w.replace()
				w.look(seen())
				local observation = seen({ text = "été" })
				observation[field] = value
				w.look(observation)
				h.assert_eq({ w.steps, w.told, w.logs }, { { "prepare", "payload", "close" }, { failed(true, true) }, { UNCERTAIN } }, field)
			end)
		end
		with_selection(nil, function(w)
			w.replace(); w.look(seen()); w.look(nil)
			h.assert_eq({ w.steps, w.told }, { { "prepare", "payload", "close" }, { failed(true, true) } })
		end)
	end)
end)

h.describe("selection replace: its stage", function()
	h.it("must be whole, and is owed when nobody can say what it holds", function()
		for name, construct in pairs({ raising = function() error("half made") end, nothing = function() return nil end, disguised = function() return setmetatable({}, {}) end }) do
			with_selection(nil, function(w)
				h.assert_eq({ w.replace("x", construct), w.told, w.logs, w.owner.is_settled() },
					{ false, {}, { "error: Selected output construction has inconclusive cleanup." }, false }, name)
				h.assert_eq({ w.owner.cancel(), #w.requests }, { false, 1 }, name)
			end)
			with_selection(nil, function(w)
				w.replace("x", function(_, publication) w.publication = publication; return construct() end)
				h.assert_eq({ w.publication.current(), w.publication.cached() }, { false, false }, name)
			end)
		end
		for _, name in ipairs({ "prepare", "payload", "reselect", "close" }) do
			with_selection(nil, function(w)
				w.stage[name] = nil
				h.assert_eq({ w.replace(), w.told, w.steps, w.owner.is_settled(), w.publication.current() }, { false, {}, {}, false, false }, name)
			end)
		end
	end)

	h.it("types nothing when it is not ready", function()
		for _, prepare in ipairs({ false, 1, function() error("x") end }) do
			with_selection({ prepare = prepare }, function(w)
				h.assert_eq({ w.replace(), w.told, w.steps, #w.requests, w.owner.is_settled() }, { true, { failed(true, false) }, { "prepare", "close" }, 1, true })
			end)
		end
	end)

	h.it("says how far the text went", function()
		local cases = {
			{ { ok = false, payload_written = false, native_cleanup_ok = true, failed_phase = "settle" }, failed(true, false, "settle"), true },
			{ { ok = false, payload_written = true, native_cleanup_ok = true, failed_phase = "chord" }, failed(true, true, "chord"), true },
			{ { ok = 1, payload_written = true, native_cleanup_ok = true }, failed(true, true), true },
			{ { ok = true, payload_written = 1, native_cleanup_ok = false }, failed(false, false), false },
			{ { ok = true, payload_written = true, native_cleanup_ok = 1 }, failed(false, true), false },
			{ setmetatable({ ok = true, payload_written = true, native_cleanup_ok = true }, {}), failed(false, false), false },
			{ "typed", failed(false, false), false }, { function() error("wire") end, failed(false, false), false },
		}
		for index, case in ipairs(cases) do
			with_selection({ payload = case[1] }, function(w)
				w.replace()
				w.look(seen())
				h.assert_eq({ w.told, w.steps, w.owner.is_settled() }, { { case[2] }, { "prepare", "payload", "close" }, case[3] }, "case " .. index)
				h.assert_eq(#w.logs, case[2][2].payload_written and 1 or 0, "case " .. index)
			end)
		end
	end)
end)

h.describe("selection replace: what its stage still holds", function()
	h.it("ends when the observer of a typed text raises, and asks it for nothing else", function()
		with_selection(nil, function(w)
			w.replace("été", nil, function() error("cache") end)
			w.look(seen())
			h.assert_eq(w.told, { failed(true, true) })
		end)
		with_selection({ payload = { ok = true, payload_written = false, native_cleanup_ok = true } }, function(w)
			local payloads = 0
			w.replace("été", nil, function() payloads = payloads + 1 end)
			w.look(seen())
			h.assert_eq({ payloads, #w.told }, { 0, 0 })
		end)
	end)

	h.it("commits only a new text it could select again", function()
		for index, case in ipairs({ { { ok = false, native_cleanup_ok = true, failed_phase = "arrow" }, failed(true, true, "arrow"), true }, { { ok = 1, native_cleanup_ok = true }, failed(true, true), true },
			{ { ok = true, native_cleanup_ok = false }, failed(false, true), false }, { { ok = true, native_cleanup_ok = 1 }, failed(false, true), false },
			{ setmetatable({ ok = true, native_cleanup_ok = true }, {}), failed(false, true), false }, { 7, failed(false, true), false }, { function() error("wire") end, failed(false, true), false } }) do
			with_selection({ reselect = case[1] }, function(w)
				w.whole()
				h.assert_eq({ w.told, w.owner.is_settled() }, { { case[2] }, case[3] }, "case " .. index)
			end)
		end
	end)

	h.it("is owed until it closes", function()
		for _, close in ipairs({ false, 1, function() error("busy") end }) do
			with_selection({ close = close }, function(w)
				w.whole()
				h.assert_eq({ w.told, w.owner.is_settled(), w.owner.cancel() }, { { failed(false, true) }, false, false })
				w.close = nil
				h.assert_eq({ w.owner.cancel(), w.owner.is_settled() }, { true, true })
			end)
		end
		with_selection({ payload = { ok = true, payload_written = true, native_cleanup_ok = false } }, function(w)
			w.replace(); w.look(seen())
			h.assert_eq({ w.owner.cancel(), w.owner.is_settled() }, { false, false }, "a key left down is not closed by the stage")
		end)
	end)
end)

h.describe("selection replace: what ends it from outside", function()
	h.it("closes its stage at once and tells its owner when the helper is over", function()
		for _, action in ipairs({ "cancel", "stop" }) do
			with_selection(nil, function(w)
				w.replace()
				h.assert_eq({ w.owner[action](), w.steps, w.told, w.owner.is_settled(), w.publication.current() }, { false, { "prepare", "close" }, {}, false, false }, action)
				w.look(seen())
				h.assert_eq({ w.steps, w.told, w.owner.is_settled() }, { { "prepare", "close", "close" }, { failed(true, false) }, true }, action)
			end)
		end
	end)

	h.it("stops at the step that was running", function()
		for _, name in ipairs({ "prepare", "payload", "reselect" }) do
			for _, action in ipairs({ "cancel", "stop" }) do
				with_selection(nil, function(w)
					w[name] = function()
						h.assert_eq(w.owner[action](), false, "the step is still running")
						return name == "prepare" or { ok = true, payload_written = true, native_cleanup_ok = true }
					end
					w.whole()
					h.assert_eq({ #w.told, w.told[1][1], w.owner.is_settled() }, { 1, false, true }, name .. " " .. action)
				end)
			end
		end
	end)

	h.it("runs out of time", function()
		with_selection(nil, function(w)
			w.replace()
			w.now = w.now + w.timeout
			h.assert_eq(w.publication.current(), false)
			w.look(seen())
			h.assert_eq({ w.told, w.steps }, { { failed(true, false) }, { "prepare", "close" } })
		end)
	end)

	h.it("keeps what was read for another action, but not after a stop", function()
		with_selection(nil, function(w)
			h.assert_eq({ w.owner.cancel(), w.replace() }, { true, true })
		end)
		with_selection(nil, function(w)
			w.owner.stop()
			local kept = setmetatable({ w.receipt }, { __mode = "v" })
			h.assert_eq({ w.replace(), w.told }, { false, { { false } } })
			w.receipt = nil
			collectgarbage(); collectgarbage()
			h.assert_nil(kept[1], "a selection nobody holds is forgotten")
		end)
	end)
end)
