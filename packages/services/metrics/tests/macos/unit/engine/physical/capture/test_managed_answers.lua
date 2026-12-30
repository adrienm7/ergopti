--- tests/unit/metrics/engine/physical/capture/test_managed_answers.lua

--- ==============================================================================
--- MODULE: What A Managed Capture Source Answers Its Owner (macOS)
--- DESCRIPTION:
--- The history owns the capture through one source. A foreigner must not be able
--- to stop it, a call made at the wrong time must read why it was refused, and a
--- final shutdown must give the count back exactly once, when everything ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

local FOREIGN = { false, "source_identity_refused" }
local PENDING = { false, "pending" }

--- Runs `callback(s)` with one bound source: s.capture, s.observed, s.controls,
--- s.source, and s.call(name, ...) which packs the answer given to the owner.
--- `on_verdict(s)`, when given, observes the failures of the capture.
local function with_source(callback, on_verdict)
	with_capture(function(capture, observed, controls)
		local s
		if on_verdict then controls.dependencies.on_verdict = function() return on_verdict(s) end end
		helpers.assert_eq(capture.init(controls.dependencies), true)
		local owner = {}
		local source = assert(capture.bind_managed_source(owner))
		s = { capture = capture, observed = observed, controls = controls, source = source,
			owner = owner, token = source.identity(owner) }
		function s.call(name, ...) return { source[name](owner, s.token, ...) } end
		callback(s)
	end)
end

--- Asserts that a call raises the refusal of a bad stop observer.
local function refuses_observer(call, ...)
	local ok, message = pcall(call, ...)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(message):find("Invalid physical stop observer", 1, true) ~= nil, tostring(message))
end

helpers.describe("a foreigner that holds the source", function()
	helpers.it("can stop nothing, and reads that it is not the owner", function()
		with_source(function(s)
			s.call("start", s.controls.options)
			for _, name in ipairs({ "stop_lease", "shutdown" }) do
				helpers.assert_eq({ s.source[name]({}, s.token) }, FOREIGN, name)
				helpers.assert_eq({ s.source[name](s.owner, {}) }, FOREIGN, name)
			end
			helpers.assert_eq({ s.capture.status().state, s.observed.tasks[1].stops }, { "verifying", 0 })
			helpers.assert_eq(s.source.current(s.owner, s.token), true)
			helpers.assert_eq({ s.capture.bind_managed_source({}) }, { nil, "source_busy" })
		end)
	end)

	helpers.it("cannot touch the capture of the next owner with its old source", function()
		with_source(function(s)
			helpers.assert_eq(s.call("shutdown"), { true })
			local owner = {}
			local successor = s.capture.bind_managed_source(owner)
			successor.start(owner, successor.identity(owner), s.controls.options)
			helpers.assert_eq(s.call("stop_lease"), FOREIGN)
			helpers.assert_eq(s.call("shutdown", function() end), { true })
			helpers.assert_eq(s.call("shutdown", function() end), { true })
			helpers.assert_eq({ s.capture.status().state, s.observed.tasks[1].stops }, { "verifying", 0 })
		end)
	end)
end)

--- Asks everything a source can be asked at a time when it must refuse.
local function ask_all(s)
	return { start = s.call("start", s.controls.options), stop = s.call("stop_lease"),
		select = s.call("select_unavailable", "unbound"), shutdown = s.call("shutdown") }
end

local REFUSED = { start = { false }, stop = { false, "source_pending" }, select = FOREIGN, shutdown = PENDING }

helpers.describe("a source asked while it is already working", function()
	helpers.it("names why nothing is done from inside a start", function()
		with_source(function(s)
			local answers, invalid
			s.controls.on_spawn = function()
				invalid = { pcall(s.source.stop_lease, s.owner, s.token, "later") }
				answers = ask_all(s)
			end
			helpers.assert_eq(s.call("start", s.controls.options)[1], false)
			helpers.assert_eq(answers, REFUSED)
			refuses_observer(function() if not invalid[1] then error(invalid[2], 0) end end)
			helpers.assert_eq({ s.source.retired(s.owner, s.token), s.capture.status().state }, { true, "stopped" })
		end)
	end)

	helpers.it("names why nothing is done from inside a verdict, then ends", function()
		local answers
		with_source(function(s)
			s.call("start", s.controls.options)
			s.observed.tasks[1].done(1)
			s.observed.tasks[1].settle()
			helpers.assert_eq(answers, REFUSED)
			helpers.assert_eq({ s.source.retired(s.owner, s.token), s.controls.mode.credit_source() }, { true, "legacy" })
		end, function(s) answers = ask_all(s); return true end)
	end)

	helpers.it("names why nothing is done while the accounting is given back", function()
		with_source(function(s)
			s.call("select_unavailable", "unbound")
			local release, answers = s.controls.mode.release, nil
			s.controls.mode.release = function(...)
				answers = ask_all(s)
				return release(...)
			end
			helpers.assert_eq(s.call("shutdown"), { true })
			helpers.assert_eq(answers, REFUSED)
		end)
	end)

	helpers.it("is neither settled nor retired inside the observers of its stops", function()
		with_source(function(s)
			local lease, final
			s.call("start", s.controls.options)
			s.call("stop_lease", function() lease = s.capture.status() end)
			s.observed.tasks[1].settle()
			helpers.assert_eq(lease, { state = "stopped", settled = false })
			s.call("shutdown", function()
				final = { s.call("shutdown"), s.source.retired(s.owner, s.token), { s.capture.bind_managed_source({}) } }
			end)
			helpers.assert_eq(final, { PENDING, false, { nil, "source_busy" } })
			helpers.assert_eq(s.source.retired(s.owner, s.token), true)
		end)
	end)
end)

helpers.describe("the selection of an unavailable source", function()
	helpers.it("names a lease that is still there", function()
		with_source(function(s)
			s.call("start", s.controls.options)
			helpers.assert_eq(s.call("select_unavailable", "unbound"), { false, "source_busy" })
		end)
	end)

	helpers.it("names a shutdown that came during it", function()
		with_source(function(s)
			local select = s.controls.mode.select_stream
			s.controls.mode.select_stream = function(...)
				s.call("shutdown")
				return select(...)
			end
			helpers.assert_eq(s.call("select_unavailable", "unbound"), FOREIGN)
			helpers.assert_eq(s.controls.mode.credit_source(), "legacy")
		end)
	end)
end)

helpers.describe("the final shutdown of a source", function()
	helpers.it("ends its lease, and is announced once everything ended", function()
		with_source(function(s)
			local heard, others = 0, 0
			local function observer() heard = heard + 1 end
			s.call("start", s.controls.options)
			helpers.assert_eq(s.call("shutdown", observer), PENDING)
			helpers.assert_eq(s.observed.tasks[1].stops, 1)
			helpers.assert_eq(s.call("shutdown", function() others = others + 1 end), { false, "observer_conflict" })
			helpers.assert_eq(s.call("shutdown", observer), PENDING)
			s.observed.tasks[1].settle()
			helpers.assert_eq({ heard, others, s.controls.mode.credit_source() }, { 1, 0, "legacy" })
			helpers.assert_eq(s.source.retired(s.owner, s.token), true)
		end)
	end)

	helpers.it("waits for the history that still reads the lease", function()
		with_source(function(s)
			local heard, reader = 0, {}
			s.call("start", s.controls.options)
			local _, scope = s.capture.bind_history_scope(reader)
			s.call("shutdown", function() heard = heard + 1 end)
			s.observed.tasks[1].settle()
			helpers.assert_eq({ heard, s.controls.mode.credit_source() }, { 0, "gap" })
			helpers.assert_eq(scope.release(reader, scope.identity()), true)
			helpers.assert_eq({ heard, s.controls.mode.credit_source() }, { 1, "legacy" })
		end)
	end)

	helpers.it("is the same when it is asked of the capture itself", function()
		with_source(function(s)
			s.call("start", s.controls.options)
			helpers.assert_eq({ s.capture.stop() }, PENDING)
			s.observed.tasks[1].settle()
			helpers.assert_eq(s.source.retired(s.owner, s.token), true)
			helpers.assert_eq({ s.capture.stop() }, { true })
		end)
	end)
end)

helpers.describe("the accounting given back by a final shutdown", function()
	helpers.it("reports nothing when nobody observes it", function()
		with_source(function(s)
			helpers.assert_eq(s.call("shutdown"), { true })
			helpers.assert_eq(s.observed.errors, {})
		end)
		with_source(function(s)
			helpers.assert_eq(s.call("shutdown", function() end), { true })
			helpers.assert_eq(s.observed.errors, {})
		end)
	end)

	helpers.it("gives the count back when the accounting refused only once", function()
		with_source(function(s)
			s.call("select_unavailable", "unbound")
			local release, asked = s.controls.mode.release, 0
			s.controls.mode.release = function(...)
				asked = asked + 1
				return asked > 1 and release(...)
			end
			helpers.assert_eq(s.call("shutdown"), { true })
			helpers.assert_eq({ asked, s.controls.mode.credit_source() }, { 2, "legacy" })
		end)
	end)

	helpers.it("asks for the release after its own call, not from inside it", function()
		with_source(function(s)
			s.call("start", s.controls.options)
			s.observed.tasks[1].terminate = function() s.observed.tasks[1].settle(); return true, "settled" end
			local asked = 0
			s.controls.mode.release = function() asked = asked + 1; return false end
			helpers.assert_eq(s.call("shutdown"), PENDING)
			helpers.assert_eq({ asked, s.controls.mode.credit_source() }, { 2, "gap" })
		end)
	end)

	helpers.it("still ends when it came with a selection the accounting refused", function()
		with_source(function(s)
			local heard = 0
			s.controls.mode.select_stream = function()
				s.call("shutdown", function() heard = heard + 1 end)
				return false
			end
			helpers.assert_eq(s.call("start", s.controls.options)[1], false)
			helpers.assert_eq({ heard, s.source.retired(s.owner, s.token), #s.observed.tasks }, { 1, true, 0 })
		end)
	end)

	helpers.it("refuses an observer it could not call, and stays as it was", function()
		with_source(function(s)
			refuses_observer(s.source.stop_lease, s.owner, s.token, "later")
			refuses_observer(s.source.shutdown, s.owner, s.token, "later")
			helpers.assert_eq(s.source.current(s.owner, s.token), true)
		end)
	end)
end)
