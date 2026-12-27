--- tests/unit/updater/ui/downloads/test_download_window_cancel.lua

--- ==============================================================================
--- MODULE: Download Window Cancellation Tests
--- DESCRIPTION:
--- The page's cancel button: who may cancel, what must still hold around the
--- producer's cancel callback, what the window says afterwards, and that a
--- refused attempt leaves the next one possible.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.downloads.download_window_world")

local function cancel(id) return { action = "cancel", session = id or 1 } end

--- A ready session whose cancel callback counts and answers world.answer.
local function cancellable(body, extra)
	World.with(function(world)
		world.cancels = 0
		local opts = { on_cancel = function()
			world.cancels = world.cancels + 1
			if world.on_cancel then return world.on_cancel() end
			return true
		end }
		for key, value in pairs(extra or {}) do opts[key] = value end
		world.open(opts)
		world.ready()
		body(world)
	end)
end

--- Asserts a refusal that keeps the intent free for the next message: a foreign
--- state is then answered nil, where a held intent answers a refusal.
local function assert_refused(world, answer)
	helpers.assert_eq(answer.cancelled, false)
	helpers.assert_nil(world.send(cancel(), world.owner, world.new_state()))
end

local function assert_running(world)
	helpers.assert_true(world.bridge.update(1, 5), "the session still takes frames")
end

helpers.describe("download window cancellation", function()
	helpers.it("runs the producer's cancel once and words the outcome per kind", function()
		for kind, key in pairs({ ollama_model = "ollama.download_cancelled",
			app_update = "updater.download_cancelled", ollama_install = "ollama.install_error.cancelled",
			python_install = "mlx.download_cancelled" }) do
			cancellable(function(world)
				helpers.assert_eq(world.send(cancel()).cancelled, true)
				helpers.assert_eq(world.cancels, 1)
				helpers.assert_true(world.last():find('done(false,"' .. key .. '",null);', 1, true) ~= nil,
					world.last())
				helpers.assert_true(world.last():find("showNetworkFailure", 1, true) == nil,
					"a cancellation is not a network failure")
				helpers.assert_eq(world.send(cancel()).cancelled, false)
				helpers.assert_eq(world.cancels, 1)
			end, { kind = kind })
		end
	end)

	helpers.it("answers a cancel of another session without touching this one", function()
		cancellable(function(world)
			helpers.assert_eq(world.send(cancel(2)).cancelled, false)
			helpers.assert_eq(world.send({ action = "cancel" }).cancelled, false)
			helpers.assert_eq(world.cancels, 0)
			assert_running(world)
		end)
	end)

	helpers.it("has nothing to cancel without a callback", function()
		for _, callback in ipairs({ false, "cancel" }) do
			World.with(function(world)
				world.open({ on_cancel = callback or nil })
				world.ready()
				assert_refused(world, world.send(cancel()))
				assert_running(world)
			end)
		end
	end)

	helpers.it("leaves the session running when the producer does not accept", function()
		for _, answer in ipairs({ function() return false end, function() return "true" end,
			function() error("producer gone") end }) do
			cancellable(function(world)
				world.on_cancel = answer
				assert_refused(world, world.send(cancel()))
				assert_running(world)
				world.on_cancel = nil
				helpers.assert_eq(world.send(cancel()).cancelled, true)
				helpers.assert_eq(world.cancels, 2)
			end)
		end
	end)

	helpers.it("asks nothing while the updater is paused or cannot answer", function()
		for _, probe in ipairs({ function() return true end, function() return nil end,
			function() error("pause owner gone") end }) do
			cancellable(function(world)
				world.on_paused = probe
				assert_refused(world, world.send(cancel()))
				helpers.assert_eq(world.cancels, 0)
			end)
		end
	end)

	helpers.it("probes the pause twice before and after the callback", function()
		for _, paused_at in ipairs({ 1, 2, 3, 4 }) do
			cancellable(function(world)
				local probes = 0
				world.on_paused = function() probes = probes + 1; return probes == paused_at end
				assert_refused(world, world.send(cancel()))
				helpers.assert_eq(world.cancels, paused_at <= 2 and 0 or 1)
			end)
		end
	end)
end)

helpers.describe("download window cancellation, part 2", function()
	helpers.it("refuses a pause probe replaced while it answers", function()
		for _, replaced_at in ipairs({ 1, 2, 3, 4 }) do
			cancellable(function(world)
				local probes = 0
				world.on_paused = function(state)
					probes = probes + 1
					if probes == replaced_at then state.is_paused = function() return false end end
					return false
				end
				assert_refused(world, world.send(cancel()))
				helpers.assert_eq(world.cancels, replaced_at <= 2 and 0 or 1)
			end)
		end
	end)

	helpers.it("answers nothing to a state or document that is not the page's", function()
		cancellable(function(world)
			helpers.assert_nil(world.send(cancel(), world.owner, world.new_state()))
			helpers.assert_nil(world.send(cancel(), world.document()))
			helpers.assert_eq(world.cancels, 0)
			helpers.assert_eq(world.send(cancel()).cancelled, true)
		end)
	end)

	helpers.it("answers nothing once the page's document is gone", function()
		cancellable(function(world)
			world.owner.current = false
			helpers.assert_nil(world.send(cancel()))
			helpers.assert_eq(world.cancels, 0)
			world.owner.current = true
			helpers.assert_eq(world.send(cancel()).cancelled, true)
		end)
	end)

	helpers.it("needs the native host to still retain that document", function()
		for _, retained in ipairs({ false, "yes" }) do
			cancellable(function(world)
				world.owner.retained = retained
				assert_refused(world, world.send(cancel()))
				helpers.assert_eq(world.cancels, 0)
			end)
		end
		cancellable(function(world)
			world.host.document_owner_retained = nil
			assert_refused(world, world.send(cancel()))
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("holds one intent while the callback reenters", function()
		cancellable(function(world)
			local inner
			world.on_cancel = function()
				world.on_cancel = nil
				inner = world.send(cancel())
				return true
			end
			helpers.assert_eq(world.send(cancel()).cancelled, true)
			helpers.assert_eq(inner.cancelled, false)
			helpers.assert_eq(world.cancels, 1)
		end)
	end)
end)

helpers.describe("download window cancellation, part 3", function()
	helpers.it("rechecks the session after the callback", function()
		local changes = {
			function(world) world.bridge.complete(1, true) end,
			function(world) world.bridge.retire(1) end,
			function(world) world.bridge._reset() end,
			function(world) world.owner.current = false end,
			function(world) world.owner.retained = false end,
			function(world)
				world.owner.current = false
				world.ready(world.document())
			end,
		}
		for _, change in ipairs(changes) do
			cancellable(function(world)
				world.on_cancel = function() change(world); return true end
				helpers.assert_eq(world.send(cancel()).cancelled, false)
				helpers.assert_eq(world.cancels, 1)
				for _, code in ipairs(world.codes) do
					helpers.assert_true(code:find("download_cancelled", 1, true) == nil, code)
				end
			end)
		end
	end)

	helpers.it("rechecks the session after each pause probe", function()
		local changes = {
			function(world) world.bridge.complete(1, true) end,
			function(world) world.bridge.retire(1) end,
			function(world) world.bridge._reset() end,
			function(world) world.owner.retained = false end,
			function(world)
				world.owner.current = false
				world.on_paused = nil
				world.ready(world.document())
			end,
		}
		for _, change in ipairs(changes) do
			for _, at in ipairs({ 1, 2 }) do
				cancellable(function(world)
					local probes = 0
					world.on_paused = function(state)
						probes = probes + 1
						if probes == at then change(world, state) end
						return false
					end
					helpers.assert_eq(world.send(cancel()).cancelled, false)
					helpers.assert_eq(world.cancels, 0)
				end)
			end
		end
	end)

	helpers.it("reports no cancellation when the page cannot show it", function()
		cancellable(function(world)
			world.on_eval = function() world.owner.current = false; return true end
			assert_refused(world, world.send(cancel()))
			helpers.assert_eq(world.cancels, 1)
		end)
		cancellable(function(world)
			package.loaded["core.i18n.engine.i18n"] = { get = function() error("catalog") end }
			assert_refused(world, world.send(cancel()))
		end)
	end)
end)

helpers.describe("download window cancellation from a reopened page", function()
	helpers.it("lets a fresh page of the same operation cancel it", function()
		cancellable(function(world)
			world.owner.current = false
			local fresh, state = world.document(), world.new_state()
			helpers.assert_true(world.ready(fresh, state).pushed)
			helpers.assert_nil(world.send(cancel(), fresh, world.state))
			helpers.assert_eq(world.send(cancel(), fresh, state).cancelled, true)
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("needs that fresh page's own document retained", function()
		cancellable(function(world)
			world.owner.current = false
			local fresh = world.document()
			fresh.retained = false
			world.ready(fresh)
			helpers.assert_eq(world.send(cancel(), fresh).cancelled, false)
			helpers.assert_eq(world.cancels, 0)
		end)
	end)
end)
