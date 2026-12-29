--- tests/unit/shortcuts/engine/star_slot/test_star_slot_replaced_owners.lua

--- ==============================================================================
--- MODULE: ★ key slot replaced owners (macOS)
--- DESCRIPTION:
--- A proof, a delivery or a reason that belongs to an owner the slot has since
--- replaced or retired is never used again, even when the replacement could not
--- subscribe to source changes, and a slot that must not fire reads no input
--- source.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.star_slot.star_slot_states_world")

local NO_STAR = { { code = 8, text = "a", direct = true, dead = false } }

local function probe() return package.loaded["layouts.adapters.keyboard_source_probe"] end

--- A second owner with the same ports, as a parent rebuild would pass it.
local function successor(spec)
	local copy = {}
	for key, value in pairs(spec) do copy[key] = value end
	return copy
end

--- Makes every later subscription fail, so a start stops short of a new proof.
local function refuse_broker(w) w.broker().subscribe = function() return false end end

--- Answers one request without going through its settlement observer.
local function answer(w, index, levels)
	local retained = w.state.requests[index]
	local ordered = {}
	for _, code in ipairs(retained.request.codes) do
		ordered[#ordered + 1] = { code = code, text = "", direct = false, dead = false }
		for _, level in ipairs(levels) do
			if level.code == code then ordered[#ordered] = level end
		end
	end
	retained.observer({ version = 1, source_id = retained.request.source_id, keyboard_type = 40,
		levels = ordered })
end

--- Counts the reads of the native input source from now on.
local function count_source_reads(w)
	local reads = { count = 0 }
	local source_id = w.state.source_id
	w.state.source_id = nil
	setmetatable(w.state, { __index = function(_, key)
		if key ~= "source_id" then return nil end
		reads.count = reads.count + 1
		return source_id
	end })
	return reads
end

helpers.describe("★ key slot: a successor that could not subscribe", function()
	helpers.it("(star-replaced) ignores the earlier owner's proof", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			refuse_broker(w)
			helpers.assert_eq(w.subject.start(successor(w.spec)), false)
			w.respond(1, World.STAR)
			helpers.assert_eq(w.registrar.live_count(), 0)
		end)
	end)

	helpers.it("(star-replaced) abandons a delivery its owner is replaced during", function()
		World.run(function(w)
			local replace
			w.spec.context.paused = function()
				local once = replace
				replace = nil
				if once then once() end
				return false
			end
			w.bound()
			replace = function()
				refuse_broker(w)
				helpers.assert_eq(w.subject.start(successor(w.spec)), false)
			end
			w.press()
			helpers.assert_eq(#w.state.actions, 0)
		end)
	end)

	helpers.it("(star-replaced) does not give a stopped slot's reason after a restart", function()
		World.run(function(w)
			w.bound()
			helpers.assert_eq(w.subject.stop(), true)
			refuse_broker(w)
			helpers.assert_eq(w.subject.start(w.spec), false)
			helpers.assert_eq(w.subject.reason(), "source_unavailable")
		end)
	end)
end)

helpers.describe("★ key slot: the owner changes while the source is read", function()
	helpers.it("(star-replaced) keeps the answer of a refresh made during the read", function()
		World.run(function(w)
			w.on_source_read(function()
				w.state.source_id = nil
				helpers.assert_eq(w.subject.refresh(), true)
			end)
			helpers.assert_eq(w.subject.start(w.spec), false)
			helpers.assert_eq(#w.state.requests, 0, "the newer refresh found no readable source")
		end)
	end)

	helpers.it("(star-replaced) drops a read that spans a stop and a refused restart", function()
		World.run(function(w)
			w.on_source_read(function()
				helpers.assert_eq(w.subject.stop(), true)
				refuse_broker(w)
				helpers.assert_eq(w.subject.start(w.spec), false)
			end)
			helpers.assert_eq(w.subject.start(w.spec), false)
			helpers.assert_eq(#w.state.requests, 0)
		end)
	end)

	helpers.it("(star-replaced) drops a read that spans a stop and a restart", function()
		World.run(function(w)
			w.on_source_read(function()
				helpers.assert_eq(w.subject.stop(), true)
				w.state.source_id = nil
				helpers.assert_eq(w.subject.start(w.spec), true)
			end)
			helpers.assert_eq(w.subject.start(w.spec), false)
			helpers.assert_eq(#w.state.requests, 0, "the restarted slot found no readable source")
		end)
	end)
end)

helpers.describe("★ key slot: proofs that may no longer act", function()
	helpers.it("(star-replaced) never binds a proof fenced while the probe module was away", function()
		World.run(function(w)
			local module = probe()
			w.on_request(function()
				package.loaded["layouts.adapters.keyboard_source_probe"] = nil
				w.state.cancel_refuses = true
			end)
			helpers.assert_eq(w.subject.start(w.spec), false)
			package.loaded["layouts.adapters.keyboard_source_probe"] = module
			answer(w, 1, World.STAR)
			helpers.assert_eq(w.registrar.live_count(), 0)
		end)
	end)

	helpers.it("(star-replaced) delivers nothing while that fenced proof is being canceled", function()
		World.run(function(w)
			local module = probe()
			w.on_request(function()
				local retained = w.state.requests[1]
				setmetatable(w.state.requests, nil)
				answer(w, 1, World.STAR)
				helpers.assert_eq(w.registrar.live_count(), 1, "the premise: the proof bound its key")
				retained.operation.cancel = function()
					package.loaded["layouts.adapters.keyboard_source_probe"] = module
					w.press()
					return true
				end
				package.loaded["layouts.adapters.keyboard_source_probe"] = nil
			end)
			w.subject.start(w.spec)
			helpers.assert_eq(package.loaded["layouts.adapters.keyboard_source_probe"], module,
				"the premise: the cancellation ran")
			helpers.assert_eq(#w.state.actions, 0)
		end)
	end)

	helpers.it("(star-replaced) drops a delivery whose key was disproved while it was checked", function()
		World.run(function(w)
			local disprove
			w.spec.context.paused = function()
				local once = disprove
				disprove = nil
				if once then once() end
				return false
			end
			w.bound()
			disprove = function() answer(w, 1, NO_STAR) end
			w.press()
			helpers.assert_eq(w.subject.reason(), "source_missing", "the premise: the newer answer landed")
			helpers.assert_eq(#w.state.actions, 0)
		end)
	end)
end)

helpers.describe("★ key slot: late events and retired slots", function()
	helpers.it("(star-replaced) reads no source for a late event of an inactive slot", function()
		World.run(function(w)
			local bind, late = w.registrar.bind_conditional, nil
			w.registrar.bind_conditional = function(mods, code, callback)
				late = callback
				return bind(mods, code, callback)
			end
			w.bound()
			w.state.source_changed()
			w.respond(nil, NO_STAR)
			helpers.assert_eq(w.registrar.live_count(), 0)
			local reads = count_source_reads(w)
			late()
			helpers.assert_eq(reads.count, 0)
			helpers.assert_eq(#w.state.actions, 0)
		end)
	end)

	helpers.it("(star-replaced) reads no source for a press while paused or inhibited", function()
		for _, gate in ipairs({ "paused", "inhibited" }) do
			World.run(function(w)
				w.bound()
				w.state[gate] = true
				local reads = count_source_reads(w)
				w.press()
				helpers.assert_eq(reads.count, 0, gate)
			end)
		end
	end)

	helpers.it("(star-replaced) consults no claim once the parent check retired the slot", function()
		World.run(function(w)
			local retire, claims = false, 0
			w.spec.is_current = function()
				if retire then
					retire = false
					w.subject.stop()
					local read = w.registrar.physical_claims
					w.registrar.physical_claims = function()
						claims = claims + 1
						return read()
					end
				end
				return true
			end
			w.bound()
			retire = true
			w.press()
			helpers.assert_eq(claims, 0)
			helpers.assert_eq(#w.state.actions, 0)
		end)
	end)
end)

helpers.describe("★ key slot: probe operations", function()
	helpers.it("(star-replaced) does not cancel a proof that has already settled", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			w.state.cancel_refuses = true
			helpers.assert_eq(w.subject.refresh(), true)
			local operation = w.state.requests[1].operation
			local cancel, cancels = operation.cancel, 0
			operation.cancel = function()
				cancels = cancels + 1
				return cancel()
			end
			w.respond(1, World.STAR)
			helpers.assert_eq(#w.state.requests, 2, "the settlement retargeted")
			helpers.assert_eq(cancels, 0)
		end)
	end)

	helpers.it("(star-replaced) keeps no cleanup debt when the probe returns no operation", function()
		World.run(function(w)
			w.on_request(function() w.state.requests[1].operation = nil end)
			local started = pcall(w.subject.start, w.spec)
			helpers.assert_eq(started, false, "a probe without an operation is an error")
			helpers.assert_eq(w.subject.stop(), true)
		end)
	end)

	helpers.it("(star-replaced) reports an unreadable key registry as an empty document", function()
		World.run(function(w)
			local _, detail = require("core.fs.adapters.json_codec").decode("")
			package.loaded["core.fs.adapters.file_system"].read = function() return nil end
			local started, failure = pcall(w.subject.start, w.spec)
			helpers.assert_eq(started, false)
			local expected = "physical keyboard registry unavailable: " .. tostring(detail)
			helpers.assert_eq(failure:sub(-#expected), expected)
		end)
	end)
end)
