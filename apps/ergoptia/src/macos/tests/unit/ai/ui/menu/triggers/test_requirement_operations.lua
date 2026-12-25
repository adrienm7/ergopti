--- tests/unit/ai/ui/menu/triggers/test_requirement_operations.lua

--- ==============================================================================
--- MODULE: Requirement Operation Contract
--- DESCRIPTION:
--- States what one backend requirement operation accepts, when it is released,
--- which cleanup delegates run again, and who is told once it settled. Children
--- are the exact owner tables a backend manager adopts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")

--- Runs one scenario over a fresh registry module.
--- @param body function Receives the module and the recorded log lines.
local function with_module(body)
	helpers.with_fresh_modules({
		"core.logger.engine.logger", "ai.ui.menu.requirement_operation_registry",
	}, function()
		local logger, lines = Ports.recording_logger("menu_llm.requirements")
		package.loaded["core.logger.engine.logger"] = logger
		body(require("ai.ui.menu.requirement_operation_registry"), lines)
	end)
end

--- Builds a cleanup delegate that answers from a script and records its child.
--- @param ... any Results, in order; "throw" raises.
--- @return function pause_join
--- @return table calls Children received.
local function delegate(...)
	local script, calls = table.pack(...), {}
	return function(child)
		calls[#calls + 1] = child
		local result = script[#calls]
		if result == "throw" then error("join exploded", 0) end
		return result
	end, calls
end

helpers.describe("requirement registry module", function()
	helpers.it("names the three cancellations that turn the AI off", function()
		with_module(function(Registry)
			helpers.assert_eq({
				Registry.CANCEL_DOWNLOAD_DECLINED,
				Registry.CANCEL_DISK_INSUFFICIENT,
				Registry.CANCEL_RUNTIME_UPGRADE_REQUIRED,
			}, {"download_declined", "disk_insufficient", "runtime_upgrade_required"})
		end)
	end)

	helpers.it("reports idleness per backend and never for an unnamed one", function()
		with_module(function(Registry)
			local mlx = Registry.new({backend = "mlx"})
			local operation = mlx.begin()
			helpers.assert_eq(Registry.backend_idle("mlx"), false)
			helpers.assert_eq(Registry.backend_idle("ollama"), true)
			helpers.assert_eq(operation.finish(nil, "done"), true)
			helpers.assert_eq(Registry.backend_idle("mlx"), true)
			helpers.assert_eq(Registry.backend_idle(""), false)
			helpers.assert_eq(Registry.backend_idle(nil), false)
			helpers.assert_eq(Registry.backend_idle(7), false)
		end)
	end)

	helpers.it("lets an idle registry be collected with its capabilities", function()
		with_module(function(Registry)
			local dropped = setmetatable({}, {__mode = "v"})
			do
				local registry = Registry.new({backend = "mlx"})
				local owner = registry.create_owner("switch")
				registry.begin(owner).finish(nil, "done")
				dropped.registry, dropped.owner = registry, owner
			end
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(dropped.registry, "the settlement routing keeps no registry alive")
			helpers.assert_nil(dropped.owner)
		end)
	end)

	helpers.it("labels a registry without options as plain requirements", function()
		with_module(function(Registry)
			for _, options in ipairs({"mlx", {}}) do
				local operation = Registry.new(options).begin()
				helpers.assert_eq(Registry.backend_idle("requirements"), false)
				operation.finish(nil, "done")
				helpers.assert_eq(Registry.backend_idle("requirements"), true)
			end
		end)
	end)

	helpers.it("routes a settlement observation to the registry owning the capability", function()
		with_module(function(Registry)
			local mlx, ollama = Registry.new({backend = "mlx"}), Registry.new({backend = "ollama"})
			local first, second = mlx.create_owner("switch"), ollama.create_owner("switch")
			local operation = ollama.begin(second)
			local settled = {}
			local _, committed = Registry.when_owner_settled(second, function() settled[#settled + 1] = "ollama" end)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(select(2, Registry.when_owner_settled(first, function()
				settled[#settled + 1] = "mlx"
			end)), true)
			helpers.assert_eq(settled, {"mlx"})
			operation.finish(nil, "done")
			helpers.assert_eq(settled, {"mlx", "ollama"})
			local lease, accepted = Registry.when_owner_settled({}, function() settled[#settled + 1] = "stranger" end)
			helpers.assert_nil(lease)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(#settled, 2)
		end)
	end)
end)

helpers.describe("requirement owners", function()
	helpers.it("refuses an unlabelled owner and says which backend asked", function()
		with_module(function(Registry, lines)
			local registry = Registry.new({backend = "mlx"})
			helpers.assert_nil(registry.create_owner(""))
			helpers.assert_nil(registry.create_owner(nil))
			helpers.assert_eq(lines, {
				"error: mlx requirement owner creation requires a label.",
				"error: mlx requirement owner creation requires a label.",
			})
			helpers.assert_true(registry.create_owner("switch") ~= registry.create_owner("switch"),
				"two owners with one label stay distinct")
		end)
	end)

	helpers.it("admits an anonymous operation only where ownership is optional", function()
		with_module(function(Registry)
			local operation, reason = Registry.new({backend = "mlx", require_owned = true}).begin()
			helpers.assert_nil(operation)
			helpers.assert_eq(reason, "missing_requirement_owner")
			helpers.assert_type(Registry.new({backend = "mlx", require_owned = "yes"}).begin(), "table")
		end)
	end)

	helpers.it("refuses a capability from elsewhere", function()
		with_module(function(Registry, lines)
			local registry = Registry.new({backend = "mlx", require_owned = true})
			local operation, reason = registry.begin({})
			helpers.assert_nil(operation)
			helpers.assert_eq(reason, "invalid_requirement_owner")
			helpers.assert_eq({registry.pause({})}, {false, false})
			helpers.assert_eq({registry.when_settled({}, function() end)}, {nil, false})
			helpers.assert_eq({registry.when_settled(registry.create_owner("switch"), "later")}, {nil, false})
			helpers.assert_eq(lines, {"error: mlx requirement pause received an invalid capability."})
		end)
	end)
end)

helpers.describe("requirement children", function()
	helpers.it("adopts a child once per delegate and refuses anything else", function()
		with_module(function(Registry)
			local operation = Registry.new({backend = "mlx"}).begin()
			local child, join, calls = {}, delegate(true)
			helpers.assert_eq(operation.lifecycle.adopt("child", join), false)
			helpers.assert_eq(operation.lifecycle.adopt(child, nil), false)
			helpers.assert_eq(operation.lifecycle.settle(child), false, "a refused child is not owned")
			helpers.assert_eq(operation.lifecycle.adopt(child, join), true)
			helpers.assert_eq(operation.lifecycle.adopt(child, join), true)
			helpers.assert_eq(operation.lifecycle.adopt(child, function() return true end), false)
			helpers.assert_eq(operation.lifecycle.settle(child), true)
			helpers.assert_eq(operation.lifecycle.settle(child), false)
			helpers.assert_eq(calls, {}, "a settled child is never asked to stop")
			operation.finish(nil, "done")
			helpers.assert_eq(operation.lifecycle.adopt({}, join), false, "a released operation adopts nothing")
		end)
	end)

	helpers.it("keeps the operation until the last child settled after the terminal", function()
		with_module(function(Registry)
			local operation = Registry.new({backend = "mlx"}).begin()
			local first, second = {}, {}
			operation.lifecycle.adopt(first, delegate())
			operation.lifecycle.adopt(second, delegate())
			helpers.assert_eq(operation.is_authorized(), true)
			helpers.assert_eq(operation.lifecycle.is_authorized(), true)
			helpers.assert_eq(operation.finish(nil, "done"), true)
			helpers.assert_eq(operation.is_authorized(), false)
			helpers.assert_eq(operation.lifecycle.is_authorized(), false)
			helpers.assert_eq(operation.lifecycle.settle(first), true)
			helpers.assert_eq(Registry.backend_idle("mlx"), false)
			helpers.assert_eq(operation.lifecycle.settle(second), true)
			helpers.assert_eq(Registry.backend_idle("mlx"), true)
		end)
	end)

	helpers.it("stays registered when a child settles before the logical terminal", function()
		with_module(function(Registry)
			local operation, child = Registry.new({backend = "mlx"}).begin(), {}
			operation.lifecycle.adopt(child, delegate())
			helpers.assert_eq(operation.lifecycle.settle(child), true)
			helpers.assert_eq(Registry.backend_idle("mlx"), false)
			helpers.assert_eq(operation.is_authorized(), true)
		end)
	end)
end)

helpers.describe("requirement terminal delivery", function()
	helpers.it("delivers every argument once, nil included, after the release", function()
		with_module(function(Registry)
			local operation = Registry.new({backend = "mlx"}).begin()
			local received = {}
			local function callback(...)
				received[#received + 1] = table.pack(...)
				helpers.assert_eq(Registry.backend_idle("mlx"), true)
			end
			helpers.assert_eq(operation.finish(callback, "done", "model", nil, nil), true)
			helpers.assert_eq(#received, 1)
			helpers.assert_eq(received[1], {n = 3, "model"})
			helpers.assert_eq(operation.finish(callback, "done"), false)
			helpers.assert_eq(#received, 1)
		end)
	end)

	helpers.it("reports a refused or raising terminal callback", function()
		with_module(function(Registry, lines)
			local registry = Registry.new({backend = "mlx"})
			helpers.assert_eq(registry.begin().finish(function() return false end, "success"), false)
			helpers.assert_eq(lines, {})
			helpers.assert_eq(registry.begin().finish(function() error("menu exploded", 0) end, "success"), false)
			helpers.assert_eq(lines, {"error: success raised: menu exploded <traceback>"})
		end)
	end)
end)

helpers.describe("requirement successors", function()
	helpers.it("retries the exact cleanup of a finished operation before the next one", function()
		with_module(function(Registry, lines)
			local registry = Registry.new({backend = "mlx"})
			local owner = registry.create_owner("switch")
			local debt, child = registry.begin(owner), {}
			local join, calls = delegate(false, "throw", true)
			debt.lifecycle.adopt(child, join)
			debt.finish(nil, "done")

			local operation, reason = registry.begin(owner)
			helpers.assert_nil(operation)
			helpers.assert_eq(reason, "prior_operation_unsettled")
			helpers.assert_eq(lines, {})
			helpers.assert_nil((registry.begin(owner)))
			helpers.assert_eq(lines, {
				"error: mlx successor preflight cleanup retry raised: join exploded <traceback>",
			})
			helpers.assert_eq(Registry.backend_idle("mlx"), false)

			helpers.assert_type(registry.begin(owner), "table")
			helpers.assert_eq(#calls, 3)
			for _, received in ipairs(calls) do helpers.assert_true(received == child) end
			helpers.assert_eq(debt.lifecycle.settle(child), false, "the retried child is gone")
		end)
	end)

	helpers.it("accepts a child that settled itself while its delegate answered no", function()
		with_module(function(Registry)
			local registry = Registry.new({backend = "mlx"})
			local owner = registry.create_owner("switch")
			local debt, child, other = registry.begin(owner), {}, {}
			local asked = 0
			local function join(joined)
				asked = asked + 1
				debt.lifecycle.settle(child)
				debt.lifecycle.settle(other)
				return joined == nil
			end
			debt.lifecycle.adopt(child, join)
			debt.lifecycle.adopt(other, join)
			debt.finish(nil, "done")
			helpers.assert_type(registry.begin(owner), "table")
			helpers.assert_eq(asked, 1, "a sibling settled meanwhile is not asked again")
		end)
	end)

	helpers.it("ignores running siblings and other owners' cleanup debt", function()
		with_module(function(Registry)
			local registry = Registry.new({backend = "mlx"})
			local owner, stranger = registry.create_owner("switch"), registry.create_owner("startup")
			local join, calls = delegate()
			local running, debt = registry.begin(owner), registry.begin(stranger)
			running.lifecycle.adopt({}, join)
			debt.lifecycle.adopt({}, join)
			debt.finish(nil, "done")
			helpers.assert_type(registry.begin(owner), "table")
			helpers.assert_type(registry.begin(), "table")
			helpers.assert_eq(calls, {})
		end)
	end)

	helpers.it("shares one anonymous owner between ownerless operations", function()
		with_module(function(Registry)
			local registry = Registry.new({backend = "mlx"})
			local debt = registry.begin()
			debt.lifecycle.adopt({}, (delegate(false)))
			debt.finish(nil, "done")
			helpers.assert_eq(select(2, registry.begin()), "prior_operation_unsettled")
		end)
	end)
end)

helpers.describe("requirement pause", function()
	helpers.it("revokes and joins only the paused owner's operations", function()
		with_module(function(Registry)
			local registry = Registry.new({backend = "mlx"})
			local owner, stranger = registry.create_owner("switch"), registry.create_owner("startup")
			helpers.assert_eq({registry.pause(owner)}, {true, false})
			local paused, kept = registry.begin(owner), registry.begin(stranger)
			local join, calls = delegate(true)
			local spared, spared_calls = delegate(true)
			local child, delivered = {}, 0
			paused.lifecycle.adopt(child, join)
			kept.lifecycle.adopt({}, spared)
			helpers.assert_eq({registry.pause(owner)}, {true, true})
			helpers.assert_eq(#calls, 1)
			helpers.assert_true(calls[1] == child)
			helpers.assert_eq(spared_calls, {})
			helpers.assert_eq(paused.is_authorized(), false)
			helpers.assert_eq(kept.is_authorized(), true)
			helpers.assert_eq(paused.finish(function() delivered = delivered + 1 end, "late"), false)
			helpers.assert_eq(delivered, 0, "a revoked operation delivers no terminal")
			helpers.assert_eq({registry.pause(owner)}, {true, false}, "the paused operation was released")
		end)
	end)

	helpers.it("releases a childless operation at once", function()
		with_module(function(Registry)
			local registry = Registry.new({backend = "mlx"})
			local owner = registry.create_owner("switch")
			registry.begin(owner)
			helpers.assert_eq({registry.pause(owner)}, {true, true})
			helpers.assert_eq(Registry.backend_idle("mlx"), true)
		end)
	end)

	helpers.it("stays unsettled when a join hands over to a new child", function()
		with_module(function(Registry)
			local registry = Registry.new({backend = "mlx"})
			local owner = registry.create_owner("switch")
			local operation, successor = registry.begin(owner), {}
			operation.lifecycle.adopt({}, function()
				return operation.lifecycle.adopt(successor, (delegate(true)))
			end)
			helpers.assert_eq({registry.pause(owner)}, {false, true})
			helpers.assert_eq({registry.pause(owner)}, {true, true})
			helpers.assert_eq(Registry.backend_idle("mlx"), true)
		end)
	end)

	helpers.it("keeps every child whose join refused and names the one that raised", function()
		with_module(function(Registry, lines)
			local registry = Registry.new({backend = "mlx"})
			local owner = registry.create_owner("switch")
			local operation = registry.begin(owner)
			local child, unnamed = {}, {}
			operation.lifecycle.adopt(child, (delegate("throw", false, nil, true)), "mlx server")
			helpers.assert_eq({registry.pause(owner)}, {false, true})
			helpers.assert_eq(lines, {"error: mlx server pause/join raised: join exploded <traceback>"})
			helpers.assert_eq({registry.pause(owner)}, {false, true})
			helpers.assert_eq({registry.pause(owner)}, {false, true})
			helpers.assert_eq(#lines, 1, "a plain refusal is not an exception")
			helpers.assert_eq({registry.pause(owner)}, {true, true})
			helpers.assert_eq(operation.lifecycle.settle(child), false)

			registry.begin(owner).lifecycle.adopt(unnamed, (delegate("throw")))
			registry.pause(owner)
			helpers.assert_eq(lines[2],
				"error: mlx requirement child pause/join raised: join exploded <traceback>")
		end)
	end)
end)

helpers.describe("requirement pause, part 2", function()
	helpers.it("accepts a child that settled itself while its join answered no", function()
		with_module(function(Registry, lines)
			local registry = Registry.new({backend = "mlx"})
			local owner = registry.create_owner("switch")
			local operation, asked = registry.begin(owner), 0
			local children = {{}, {}}
			local function join()
				asked = asked + 1
				for _, child in ipairs(children) do operation.lifecycle.settle(child) end
				error("join exploded", 0)
			end
			for _, child in ipairs(children) do operation.lifecycle.adopt(child, join) end
			helpers.assert_eq({registry.pause(owner)}, {true, true})
			helpers.assert_eq(asked, 1)
			helpers.assert_eq(lines, {})
		end)
	end)
end)

helpers.describe("requirement settlement observers", function()
	helpers.it("waits for the operations that existed, never for a successor", function()
		with_module(function(Registry, lines)
			local registry = Registry.new({backend = "mlx"})
			local owner, stranger = registry.create_owner("switch"), registry.create_owner("startup")
			local first, second = registry.begin(owner), registry.begin(owner)
			registry.begin(stranger)
			local settled = 0
			local lease, committed = registry.when_settled(owner, function() settled = settled + 1 end)
			helpers.assert_type(lease, "table")
			helpers.assert_eq(committed, true)
			registry.begin(owner)
			first.finish(nil, "done")
			helpers.assert_eq(settled, 0)
			second.finish(nil, "done")
			helpers.assert_eq(settled, 1)
			lease.check()
			helpers.assert_eq(settled, 1, "a settled observation fires once")
			helpers.assert_eq(lines, {}, "a clean observer leaves no diagnostic")
		end)
	end)

	helpers.it("stays silent once cancelled and leaves the other observers alone", function()
		with_module(function(Registry)
			local registry = Registry.new({backend = "mlx"})
			local owner = registry.create_owner("switch")
			local operation, settled = registry.begin(owner), {}
			local lease = registry.when_settled(owner, function() settled[#settled + 1] = "cancelled" end)
			registry.when_settled(owner, function() settled[#settled + 1] = "kept" end)
			helpers.assert_eq(lease.cancel(), true)
			lease.check()
			operation.finish(nil, "done")
			helpers.assert_eq(settled, {"kept"})
		end)
	end)

	helpers.it("contains a raising observer and still tells the next one", function()
		with_module(function(Registry, lines)
			local registry = Registry.new({backend = "mlx"})
			local owner = registry.create_owner("switch")
			local operation, told = registry.begin(owner), 0
			for _ = 1, 2 do
				registry.when_settled(owner, function() told = told + 1; error("observer exploded", 0) end)
			end
			helpers.assert_eq(operation.finish(nil, "done"), true)
			helpers.assert_eq(told, 2)
			helpers.assert_eq(lines, {
				"error: mlx settlement observer raised: observer exploded <traceback>",
				"error: mlx settlement observer raised: observer exploded <traceback>",
			})
		end)
	end)
end)
