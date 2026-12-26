--- tests/unit/ai/engine/bootstrap/test_pause_owner_admission.lua

--- ==============================================================================
--- MODULE: Dependency Bootstrap Pause Owner Admission
--- DESCRIPTION:
--- Who may start a bootstrap, and which token still speaks for it. Every state the
--- controller cannot read, and every registration that did not commit, must close
--- admission instead of letting an install run during a pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.bootstrap_pause_owner_world")

--- Asserts that no work may enter.
local function assert_closed(controller, message)
	helpers.assert_eq(controller.is_admitted(), false, message)
	helpers.assert_nil(controller.begin(), message)
end

helpers.describe("bootstrap pause owner registration", function()
	helpers.it("registers once under its fixed name and accepts the same control again", function()
		World.run(function(controller, world)
			helpers.assert_eq(controller.is_registered(), false)
			helpers.assert_eq(controller.configure(world.control), true)
			helpers.assert_eq(controller.is_registered(), true)
			helpers.assert_eq(controller.is_admitted(), true)
			helpers.assert_eq(controller.configure(world.control), true)
			helpers.assert_eq(world.registered, { "test_bootstrap" })
			helpers.assert_eq(world.owner, controller.owner_for_test())
		end, { unconfigured = true })
	end)

	helpers.it("refuses a second control and keeps the first one", function()
		World.run(function(controller, world)
			helpers.assert_eq(controller.configure({
				is_paused = function() return true end, is_pause_transition_pending = function() return true end,
				get_pause_epoch = function() return 9 end, register_pause_owner = function() return true end,
			}), false)
			helpers.assert_eq(controller.is_registered(), true)
			helpers.assert_eq(controller.is_admitted(), true)
			helpers.assert_eq(#world.registered, 1)
			helpers.assert_eq(World.errors(world), 1)
		end)
	end)
end)

helpers.describe("bootstrap pause owner refused registration", function()
	helpers.it("closes for good after an incomplete control", function()
		for _, missing in ipairs({ "is_paused", "is_pause_transition_pending", "get_pause_epoch", "register_pause_owner" }) do
			World.run(function(controller, world)
				helpers.assert_eq(controller.is_admitted(), true, "an unconfigured checker stays usable")
				local method = world.control[missing]
				world.control[missing] = nil
				helpers.assert_eq(controller.configure(world.control), false, missing)
				helpers.assert_eq(World.errors(world), 1, missing)
				assert_closed(controller, missing)
				world.control[missing] = method
				helpers.assert_eq(controller.configure(world.control), false, "a failed attempt is not retried")
				helpers.assert_eq(world.registered, {})
				assert_closed(controller, missing)
			end, { unconfigured = true })
		end
		World.run(function(controller)
			helpers.assert_eq(controller.configure(nil), false)
			assert_closed(controller)
		end, { unconfigured = true })
	end)

	helpers.it("closes when it has no owner name to register", function()
		for _, name in ipairs({ "", 7, false }) do
			World.run(function(controller, world)
				helpers.assert_eq(controller.configure(world.control), false)
				helpers.assert_eq(world.registered, {})
				assert_closed(controller)
			end, { unconfigured = true, options = { owner_name = name } })
		end
	end)

	helpers.it("closes when the registration is refused", function()
		for label, registration in pairs({
			["false"] = false, ["truthy"] = 1, ["throw"] = function() error("full") end,
			["thrown true"] = function() error(true, 0) end,
		}) do
			World.run(function(controller, world)
				world.registration = registration
				helpers.assert_eq(controller.configure(world.control), false, label)
				helpers.assert_eq(controller.is_registered(), false, label)
				helpers.assert_eq(World.errors(world), 1, label)
				assert_closed(controller, label)
			end, { unconfigured = true })
		end
	end)
end)

helpers.describe("bootstrap pause owner without a full configuration", function()
	helpers.it("names the refusing backend in the log", function()
		for label, name in pairs({ ["MLX"] = "MLX", [false] = "test_bootstrap" }) do
			World.run(function(controller, world)
				world.registration = false
				controller.configure(world.control)
				local text = world.records[#world.records].text
				helpers.assert_eq(text:sub(1, #name + 1), name .. " ", "two backends share this module")
				helpers.assert_eq(world.records[#world.records].tag, "llm.dependency_bootstrap_pause_owner")
			end, { unconfigured = true, options = { owner_name = "test_bootstrap", label = label } })
		end
	end)

	helpers.it("keeps an intent begun before the registration under epoch 0", function()
		for _, case in ipairs({ { 0, true }, { 1, false } }) do
			World.run(function(controller, world)
				local token, authorization = World.committed(controller)
				world.epoch = case[1]
				controller.configure(world.control)
				helpers.assert_eq(controller.is_current(token, authorization), case[2])
			end, { unconfigured = true })
		end
	end)

	helpers.it("runs without any hook", function()
		for _, options in ipairs({ false, { owner_name = "bare", quiesce = 1, replay = 1, replay_failure = 1 } }) do
			World.run(function(controller, world)
				local Owner = require("ai.engine.bootstrap.dependency_bootstrap_pause_owner")
				if not options then controller = Owner.new() end
				local token = World.committed(controller)
				local owner = controller.owner_for_test()
				helpers.assert_eq(owner.pause(), true)
				helpers.assert_eq(owner.resume(), true)
				world.fire()
				helpers.assert_not_nil(controller.capture(token), "the default replay accepts the intent")
			end, { unconfigured = true, options = options or {} })
		end
	end)
end)

helpers.describe("bootstrap pause owner admission", function()
	helpers.it("admits work only while the script runs and no transition is open", function()
		World.run(function(controller, world)
			for _, case in ipairs({ { false, false, true }, { true, false, false }, { false, true, false }, { true, true, false } }) do
				world.paused, world.pending = case[1], case[2]
				helpers.assert_eq(controller.is_admitted(), case[3])
				if not case[3] then assert_closed(controller) end
			end
		end)
	end)

	helpers.it("admits nothing while the control state cannot be read", function()
		for field, answers in pairs({
			paused = { 0, function() end, function() error("x") end, function() error(false, 0) end },
			pending = { 0, function() end, function() error("x") end, function() error(false, 0) end },
			epoch = { "4", function() end, function() error("x") end, function() error(4, 0) end },
		}) do
			for index, answer in ipairs(answers) do
				World.run(function(controller, world)
					world[field] = answer
					assert_closed(controller, field .. " answer " .. index)
				end)
			end
		end
	end)

	helpers.it("runs one intent at a time and numbers them", function()
		World.run(function(controller)
			local first = controller.begin()
			helpers.assert_eq(controller.current_for_test(), first)
			helpers.assert_nil(controller.begin())
			helpers.assert_eq(controller.complete(first), true)
			helpers.assert_nil(controller.current_for_test())
			helpers.assert_eq(first.serial, 1)
			helpers.assert_eq(controller.begin().serial, 2)
		end)
	end)
end)

helpers.describe("bootstrap pause owner tokens", function()
	--- Asserts that a token speaks for nothing.
	local function assert_dead(controller, token, authorization, message)
		helpers.assert_nil(controller.capture(token), message)
		helpers.assert_eq(controller.is_current(token, authorization), false, message)
		helpers.assert_eq(controller.is_current(token, token.authorization), false, "reading the token grants nothing")
		helpers.assert_eq(controller.commit(token), false, message)
	end

	helpers.it("recognizes the live token with its own authorization only", function()
		World.run(function(controller)
			local token = controller.begin()
			local authorization = controller.capture(token)
			helpers.assert_eq(type(authorization), "number")
			helpers.assert_eq(controller.is_current(token, authorization), true)
			helpers.assert_eq(controller.is_current(token, authorization + 1), false)
			helpers.assert_eq(controller.is_committed(token), false)
			helpers.assert_eq(controller.commit(token), true)
			helpers.assert_eq(controller.is_committed(token), true)
		end)
	end)

	helpers.it("refuses a token of another controller", function()
		World.run(function(controller)
			controller.begin()
			local foreign = { authorization = 1, authorized = true, cancelled = false, intent_committed = true, epoch = 4 }
			assert_dead(controller, foreign, 1)
			helpers.assert_eq(controller.is_committed(foreign), false)
			helpers.assert_eq(controller.complete(foreign), false)
			helpers.assert_not_nil(controller.current_for_test())
		end)
	end)

	helpers.it("holds a token back while the control state differs from its epoch", function()
		World.run(function(controller, world)
			local token, authorization = World.committed(controller)
			for field, value in pairs({ epoch = 5, paused = true, pending = true }) do
				local before = world[field]
				world[field] = value
				helpers.assert_nil(controller.capture(token), field)
				helpers.assert_eq(controller.is_current(token, authorization), false, field)
				world[field] = before
				helpers.assert_eq(controller.is_current(token, authorization), true, field)
			end
		end)
	end)

	helpers.it("revokes a token at its completion, once", function()
		World.run(function(controller)
			local token, authorization = World.committed(controller)
			helpers.assert_eq(controller.complete(token), true)
			assert_dead(controller, token, authorization)
			-- The Ollama checker compares these two fields of a token it kept.
			helpers.assert_eq(token.authorized, false)
			helpers.assert_true(token.authorization ~= authorization, "the kept authorization must be stale")
			helpers.assert_eq(controller.is_committed(token), false)
			helpers.assert_eq(controller.complete(token), false)
		end)
	end)

	helpers.it("never gives a paused token's first authorization back at its completion", function()
		World.run(function(controller, world)
			local token, authorization = World.committed(controller)
			world.owner.pause()
			helpers.assert_eq(controller.complete(token), true)
			helpers.assert_true(token.authorization ~= authorization)
		end)
	end)

	helpers.it("revokes a token at the pause but keeps its committed intent", function()
		World.run(function(controller, world)
			local token, authorization = World.committed(controller)
			helpers.assert_eq(world.owner.pause(), true)
			assert_dead(controller, token, authorization)
			helpers.assert_eq(controller.is_committed(token), true)
			helpers.assert_eq(world.quiesced, 1)
		end)
	end)
end)
