--- tests/unit/shortcuts/engine/star_slot/test_star_slot_proof_changes.lua

--- ==============================================================================
--- MODULE: ★ key slot proof preparation (macOS)
--- DESCRIPTION:
--- Anything that changes while the source proof is being prepared, requested or
--- answered abandons it, and a proof already replaced asks nothing more.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.star_slot.star_slot_states_world")

local function probe() return package.loaded["layouts.adapters.keyboard_source_probe"] end

--- What the owner can change while the source id is read.
local DURING_READ = {
	probe = function() setmetatable(probe(), {}) end,
	reader = function() probe().current_source_id = function() return "source.first" end end,
	context = function(w) w.spec.context = { paused = w.spec.context.paused, inhibited = w.spec.context.inhibited } end,
	action = function(w) w.spec.action = "script_pause_toggle" end,
	configuration = function(w) w.spec.configuration_generation = 2 end,
	current = function(w) w.spec.is_current = function() return true end end,
	catalogue = function(w) w.spec.is_action = function() return true end end,
	assignment = function(w) w.spec.context.assignment_unavailable = true end,
	paused = function(w) w.spec.context.paused = function() return false end end,
	inhibited = function(w) w.spec.context.inhibited = function() return false end end,
	stop = function(w) w.subject.stop() end,
}

helpers.describe("★ key slot: a change while the source is read", function()
	helpers.it("(star-during) requests no proof", function()
		for label, change in pairs(DURING_READ) do
			World.run(function(w)
				w.on_source_read(function() change(w) end)
				helpers.assert_eq(w.subject.start(w.spec), false, label)
				helpers.assert_eq(#w.state.requests, 0, label)
			end)
		end
	end)
end)

helpers.describe("★ key slot: a change while an unreadable source is read", function()
	helpers.it("(star-during) does not report a stopped slot as started", function()
		World.run(function(w)
			w.state.source_id = nil
			setmetatable(w.state, { __index = function(_, key)
				if key == "source_id" then
					setmetatable(w.state, nil)
					w.subject.stop()
				end
			end })
			helpers.assert_eq(w.subject.start(w.spec), false)
		end)
	end)
end)

helpers.describe("★ key slot: the name it holds resources under", function()
	helpers.it("(star-during) subscribes, unsubscribes and warns under its own name", function()
		World.run(function(w)
			local broker, names = w.broker(), {}
			local subscribe, unsubscribe = broker.subscribe, broker.unsubscribe
			broker.subscribe = function(name, observer) names[#names + 1] = name return subscribe(name, observer) end
			broker.unsubscribe = function(name) names[#names + 1] = name return unsubscribe(name) end
			w.registrar.bind_conditional = function() return nil end
			w.bound()
			helpers.assert_eq(w.subject.stop(), true)
			helpers.assert_eq(names, { "shortcuts.star_slot", "shortcuts.star_slot" })
			helpers.assert_eq(w.tags, { "shortcuts.star_slot" })
		end)
	end)
end)

helpers.describe("★ key slot: a stop or a cancel inside the probe", function()
	helpers.it("(star-during) is not settled while the proof is still being installed", function()
		World.run(function(w)
			local stopped
			w.on_request(function() stopped = w.subject.stop() end)
			w.subject.start(w.spec)
			helpers.assert_eq(stopped, false)
			helpers.assert_eq(w.state.requests[1].settled, true, "the fenced proof is canceled once installed")
		end)
	end)

	helpers.it("(star-during) reports a cancel that fails", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			local operation = w.state.requests[1].operation
			local cancel = operation.cancel
			operation.cancel = function() error("native cancel failed") end
			helpers.assert_eq(w.subject.refresh(), false)
			helpers.assert_eq(#w.state.requests, 1)
			helpers.assert_eq(w.subject.stop(), false)
			operation.cancel = cancel
			helpers.assert_eq(w.subject.stop(), true)
		end)
	end)

	helpers.it("(star-during) keeps the proof a cancel started, and cancels it in turn", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			local operation = w.state.requests[1].operation
			local cancel = operation.cancel
			operation.cancel = function()
				operation.cancel = cancel
				helpers.assert_eq(w.subject.refresh(), true)
				return true
			end
			helpers.assert_eq(w.subject.refresh(), false, "the newer proof owns the slot")
			helpers.assert_eq(#w.state.requests, 2)
			helpers.assert_eq(w.subject.stop(), true)
			helpers.assert_eq(w.state.requests[2].settled, true)
		end)
	end)

	helpers.it("(star-during) reads nothing for the answer of a replaced proof", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.start(w.spec), true)
			local stale = w.state.requests[1]
			helpers.assert_eq(w.subject.refresh(), true)
			local read = false
			w.on_source_read(function() read = true end)
			stale.observer(nil, "late")
			helpers.assert_eq(read, false)
		end)
	end)
end)

helpers.describe("★ key slot: what the slot is built from", function()
	helpers.it("(star-build) names its slot and is idle before a start", function()
		World.run(function(w)
			helpers.assert_eq(w.subject.SLOT.binding_id, "keyboard__secondary_star")
			helpers.assert_eq(w.subject.refresh(), true)
			helpers.assert_eq(#w.state.requests, 0)
		end)
	end)

	helpers.it("(star-build) reads the shared key registry once", function()
		World.run(function(w)
			local files, paths = package.loaded["core.fs.adapters.file_system"], package.loaded["core.fs.engine.paths"]
			local read, shared, reads = files.read, paths.shared, {}
			paths.shared = function(relative) return "shared/" .. relative, shared end
			files.read = function(path) reads[#reads + 1] = path return read(path) end
			w.bound()
			helpers.assert_eq(w.subject.refresh(), true)
			helpers.assert_eq(reads, { "shared/layouts/data/keycodes/physical_keys.json" })
		end)
	end)

	helpers.it("(star-build) offers the policy numbered keyboard keys only", function()
		World.run(function(w)
			package.loaded["core.fs.adapters.file_system"].read = function()
				return '{"keys":{"KeyA":{"kind":"key","hs":0},"Media":{"kind":"media","hs":72},"Bad":{"kind":"key","hs":"9"}}}'
			end
			helpers.assert_eq(w.subject.start(w.spec), true)
			local request = w.state.requests[1]
			request.observer({ version = 1, source_id = "source.first", keyboard_type = 40,
				levels = { { code = 72, text = "★", direct = true, dead = false } } })
			helpers.assert_eq(w.state.projections[1].known_codes, { KeyA = true })
			helpers.assert_eq(w.state.projections[1].source.candidates, {})
		end)
	end)

	helpers.it("(star-build) binds nothing when the owner lapses while the proof is judged", function()
		World.run(function(w)
			local reads = 0
			w.spec.is_current = function()
				reads = reads + 1
				return reads ~= 2
			end
			w.bound()
			helpers.assert_eq(w.registrar.live_count(), 0)
			helpers.assert_eq(w.subject.reason(), "shortcuts_disabled")
		end)
	end)
end)

helpers.describe("★ key slot: a press left over from a refused release", function()
	helpers.it("(star-leftover) does nothing and raises nothing", function()
		World.run(function(w)
			w.bound()
			local press = w.native.hotkey._bound[1].pressed_fn
			w.registrar.unbind = function() return false end
			helpers.assert_eq(w.subject.refresh(), false)
			press()
			helpers.assert_eq(w.state.actions, {})
			helpers.assert_eq(w.errors(), {})
		end)
	end)
end)
