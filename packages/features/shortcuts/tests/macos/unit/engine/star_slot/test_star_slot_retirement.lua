--- tests/unit/shortcuts/engine/star_slot/test_star_slot_retirement.lua

--- ==============================================================================
--- MODULE: ★ key slot acquisition and retirement (macOS)
--- DESCRIPTION:
--- A refused native release or unsubscription is reported and retried, a change
--- made while a proof is being prepared abandons it, and a refused hotkey leaves
--- the slot without a source.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.star_slot.star_slot_states_world")

local REFUSED = { "warn", "The ★ key slot native acquisition was refused." }

helpers.describe("★ key slot: a release the system refuses", function()
	helpers.it("(star-retire) keeps the old key, asks no new proof and retries", function()
		World.run(function(w)
			w.bound()
			local unbind = w.registrar.unbind
			w.registrar.unbind = function() return false end
			helpers.assert_eq(w.subject.refresh(), false)
			helpers.assert_eq(#w.state.requests, 1)
			helpers.assert_eq(w.subject.reason(), "source_unavailable", "the old proof is not reported")
			helpers.assert_eq(w.subject.stop(), false)
			w.registrar.unbind = unbind
			helpers.assert_eq(w.subject.stop(), true)
			helpers.assert_eq(w.registrar.live_count(), 0)
		end)
	end)

	helpers.it("(star-retire) logs a source change that leaves cleanup behind, and only that", function()
		World.run(function(w)
			w.bound()
			w.state.source_changed()
			helpers.assert_eq(w.errors(), {})
			w.respond(nil, World.STAR)
			w.registrar.unbind = function() error("native refused") end
			w.state.source_changed()
			helpers.assert_eq(w.errors(), { { "error", "Input-source retargeting has cleanup debt." } })
		end)
	end)

	helpers.it("(star-retire) unsubscribes once, and retries a refused unsubscription", function()
		World.run(function(w)
			local broker, calls, answer = w.broker(), 0, false
			broker.unsubscribe = function() calls = calls + 1 return answer end
			helpers.assert_eq(w.subject.stop(), true)
			helpers.assert_eq(calls, 0, "nothing was subscribed")
			w.bound()
			helpers.assert_eq(w.subject.stop(), false)
			answer = true
			helpers.assert_eq(w.subject.stop(), true)
			helpers.assert_eq(w.subject.stop(), true)
			helpers.assert_eq(calls, 2)
		end)
	end)

	helpers.it("(star-retire) reports a probe that settles with cleanup left", function()
		World.run(function(w)
			w.bound()
			w.state.cancel_refuses = true
			helpers.assert_eq(w.subject.refresh(), true)
			helpers.assert_eq(w.subject.refresh(), true, "a fenced proof still running is no debt")
			w.state.cancel_refuses = false
			local proof = w.state.requests[#w.state.requests]
			proof.settled = true
			proof.on_settled()
			helpers.assert_eq(w.errors(), {}, "a clean retarget says nothing")
			helpers.assert_eq(#w.state.requests, 3)
		end)
		World.run(function(w)
			w.state.cancel_refuses = true
			helpers.assert_eq(w.subject.start(w.spec), true)
			helpers.assert_eq(w.subject.refresh(), true)
			local proof = w.state.requests[1]
			package.loaded["layouts.adapters.keyboard_source_probe"].current_source_id = function() end
			proof.settled = true
			proof.on_settled()
			helpers.assert_eq(w.errors(), { { "error", "Settled input-source proof retains native cleanup debt." } })
		end)
	end)
end)

helpers.describe("★ key slot: a change while a proof is prepared", function()
	helpers.it("(star-proof) abandons the proof when stopped during the source or registry read", function()
		for _, arrange in ipairs({
			function(w) w.on_source_read(function() w.subject.stop() end) end,
			function(w)
				local files = package.loaded["core.fs.adapters.file_system"]
				local read = files.read
				files.read = function(...)
					files.read = read
					w.subject.stop()
					return read(...)
				end
			end,
		}) do
			World.run(function(w)
				arrange(w)
				helpers.assert_eq(w.subject.start(w.spec), false)
				helpers.assert_eq(#w.state.requests, 0)
			end)
		end
	end)

	helpers.it("(star-proof) cancels a proof retargeted while it was being requested", function()
		World.run(function(w)
			local nested
			w.on_request(function() nested = w.subject.refresh() end)
			helpers.assert_eq(w.subject.start(w.spec), true)
			helpers.assert_eq(nested, false, "a proof still installing is not yet settled")
			helpers.assert_eq(w.state.requests[1].settled, true)
		end)
	end)

	helpers.it("(star-proof) ignores the answer of a replaced proof", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			local stale = w.state.requests[1]
			helpers.assert_eq(w.subject.refresh(), true)
			stale.observer(nil, "late")
			helpers.assert_eq(#w.state.projections, 0)
		end)
	end)

	helpers.it("(star-proof) asks only for distinct numbered keys", function()
		World.run(function(w)
			package.loaded["core.fs.adapters.file_system"].read = function()
				return '{"keys":{"KeyA":{"kind":"key","hs":0},"KeyB":{"kind":"key","hs":0},'
					.. '"Media":{"kind":"media","hs":72},"Bad":{"kind":"key","hs":"9"},"KeyC":{"kind":"key","hs":8}}}'
			end
			helpers.assert_eq(w.subject.start(w.spec), true)
			helpers.assert_eq(w.state.requests[1].request.codes, { 0, 8 })
		end)
	end)
end)

helpers.describe("★ key slot: a refused hotkey", function()
	helpers.it("(star-bind) warns and keeps no source", function()
		for _, outcome in ipairs({ function() return nil end, function() error("refused") end }) do
			World.run(function(w)
				w.registrar.bind_conditional = outcome
				w.bound()
				helpers.assert_eq(w.errors(), { REFUSED })
				helpers.assert_eq(w.subject.reason(), "source_unavailable")
				helpers.assert_eq(w.subject.stop(), true)
			end)
		end
	end)

	helpers.it("(star-bind) releases a key acquired for a source that changed meanwhile", function()
		World.run(function(w)
			local bind = w.registrar.bind_conditional
			w.registrar.bind_conditional = function(...)
				local handle = bind(...)
				w.state.source_id = "source.second"
				return handle
			end
			w.bound()
			helpers.assert_eq(w.registrar.live_count(), 0)
			helpers.assert_eq(w.subject.reason(), "source_unavailable")
		end)
	end)
end)
