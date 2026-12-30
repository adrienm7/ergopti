--- tests/unit/menu/ui/transactions/test_global_scope_registry_mut.lua

--- ==============================================================================
--- MODULE: Global Scope Registry and Admission
--- DESCRIPTION:
--- Pins what the global scope registers with the composition for each owner and
--- remap state, the options it refuses, and how one click passes, retries or
--- reports a retained rollback.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.global_scope_world_mut")

--- Builds valid options, one field replaced when named.
local function options(field, value)
	local built = { owners = {}, backup_path = function(id) return "/backup-" .. id end,
		defer = function(continuation) continuation(); return true end, refresh = function() end }
	if field then built[field] = value end
	return built
end

--- Lists the ids of one registry in order.
local function ids(registry)
	local listed = {}
	for id in pairs(registry) do listed[#listed + 1] = id end
	table.sort(listed)
	return listed
end

helpers.describe("global scope options", function()
	helpers.it("refuses each missing port by its name", function()
		local new = World.load().module.new
		for _, malformed in ipairs({ 12, {}, options("owners", 12) }) do
			World.assert_raises("the global scope needs its owners", new, malformed)
		end
		World.assert_raises("the global scope needs its owners", new, nil)
		for _, port in ipairs({ "backup_path", "defer", "refresh" }) do
			World.assert_raises("the global scope needs " .. port, new, options(port, 12))
		end
		World.assert_raises("the global scope asks no question: the confirm port is retired",
			new, options("confirm", false))
	end)

	helpers.it("refuses a scope the manifest does not compose", function()
		local new = World.load().module.new
		for _, scope in ipairs({ "gestures", "unknown", true }) do
			World.assert_raises("a composed scope needs a composite manifest scope: " .. tostring(scope),
				new, options("scope", scope))
		end
	end)

	helpers.it("composes the named scope, the global one by default", function()
		for _, case in ipairs({ { "shortcuts", "shortcuts" }, { nil, "global" } }) do
			local world = World.load()
			world.module.new(options("scope", case[1]))
			helpers.assert_eq({ world.composed.scope, world.composed.log }, { case[2], "menu.global_scope" })
			helpers.assert_type(world.composed.manifest.scopes, "function")
			world.composed.logger.info("probe")
			helpers.assert_eq(world.logs, { { "info", { "probe" } } }, "it logs through the driver's logger")
		end
	end)
end)

helpers.describe("global scope owner registry", function()
	helpers.it("refuses an owner without a provider, whatever its key", function()
		for _, id in ipairs({ "llm", true }) do
			local world = World.load()
			world.module.new(options("owners", { [id] = 12 }))
			World.assert_raises("scope owner provider must be a function: " .. tostring(id),
				world.composed.participants)
		end
	end)

	helpers.it("registers each available owner under its scope", function()
		local world, calls = World.load(), {}
		local llm, metrics = World.owner(calls, "llm"), nil
		world.module.new(options("owners", { llm = function() return llm end, metrics = function() return metrics end }))
		local registry = world.composed.participants()
		helpers.assert_eq(ids(registry), { "llm" })
		local done, settled = World.settlements()
		registry.llm.apply("clear", done)
		registry.llm.revert(done)
		helpers.assert_eq(calls, { "llm:apply:clear", "llm:revert" })
		helpers.assert_eq(settled, { { true, World.NIL }, { true, World.NIL } })
	end)

	helpers.it("gives the layout alone its live participant", function()
		local world, calls = World.load(), {}
		local rows, deferred = { order = "native", edges = false }, 0
		local built = options("owners", {})
		for _, id in ipairs({ "keyboard_layout", "gestures" }) do
			local owner = World.owner(calls, id)
			local apply = owner.apply
			owner.apply = function(mode)
				rows = { order = id, edges = false }
				return apply(mode)
			end
			built.owners[id] = function() return owner end
		end
		built.defer = function(continuation) deferred = deferred + 1; continuation(); return true end
		built.layout = { rows = function() return rows end,
			emulation = { reload_if_started = function() calls[#calls + 1] = "reload"; return true end },
			live = { REASON_NO_SOURCE = "none", apply = function(target, on_done)
				calls[#calls + 1] = "live:" .. target.order
				on_done(true)
				return true
			end } }
		world.module.new(built)
		local registry = world.composed.participants()
		registry.gestures.apply("clear", function() end)
		helpers.assert_eq(calls, { "gestures:apply:clear" })
		local done, settled = World.settlements()
		registry.keyboard_layout.apply("recommended", done)
		helpers.assert_eq(calls, { "gestures:apply:clear", "keyboard_layout:apply:recommended", "reload",
			"live:keyboard_layout" })
		helpers.assert_eq({ settled, deferred }, { { { true, World.NIL } }, 1 })
	end)

	helpers.it("keeps the plain layout owner without a live layout", function()
		for _, layout in ipairs({ false, 12 }) do
			local world, calls = World.load(), {}
			local owner = World.owner(calls, "layout")
			local built = options("owners", { keyboard_layout = function() return owner end })
			built.layout = layout
			world.module.new(built)
			local done, settled = World.settlements()
			world.composed.participants().keyboard_layout.apply("clear", done)
			helpers.assert_eq({ calls, settled }, { { "layout:apply:clear" }, { { true, World.NIL } } })
		end
	end)
end)

helpers.describe("global scope remap registry", function()
	helpers.it("adds the remap parts of the global scope", function()
		local world, calls, remap = World.load(), {}, World.remap()
		local owner = World.owner(calls, "shortcuts")
		local built = options("owners", { shortcuts = function() return owner end })
		built.remap = remap
		world.module.new(built)
		local registry = world.composed.participants()
		helpers.assert_eq(ids(registry), { "shortcuts", "tap_holds" })
		helpers.assert_eq(#registry.shortcuts, 2)
		registry.shortcuts[1].apply("clear", function() end)
		helpers.assert_eq({ calls, remap.calls }, { { "shortcuts:apply:clear" }, {} }, "the preferences go first")
		registry.shortcuts[2].apply("clear", function() end)
		registry.tap_holds.apply("clear", function() end)
		helpers.assert_eq({ remap.calls[1][2], remap.calls[2][2] }, {
			{ scope = "shortcuts", mode = "clear", backup_path = "/backup-shortcuts" },
			{ scope = "tap_holds", mode = "clear", backup_path = "/backup-tap_holds" } })
	end)

	helpers.it("registers the chords alone without a shortcut owner", function()
		local world = World.load()
		world.module.new(options("remap", World.remap()))
		local registry = world.composed.participants()
		helpers.assert_eq(#registry.shortcuts, 1)
		helpers.assert_type(registry.shortcuts[1].apply, "function")
	end)

	helpers.it("registers only the remap parts the scope includes", function()
		local scopes = { only_layout = { includes = { "keyboard_layout" } },
			only_holds = { includes = { "tap_holds" } }, only_chords = { includes = { "key_combinations" } } }
		for scope, expected in pairs({ only_layout = {}, only_holds = { "tap_holds" },
			only_chords = { "key_combinations" } }) do
			local world = World.load(scopes)
			local built = options("remap", World.remap())
			built.scope = scope
			world.module.new(built)
			helpers.assert_eq(ids(world.composed.participants()), expected, scope)
		end
	end)

	helpers.it("applies the chords of a scope that includes the combinations alone", function()
		local world, remap = World.load(), World.remap()
		local deferred = 0
		local built = options("remap", remap)
		built.scope = "shortcuts"
		built.defer = function(continuation) deferred = deferred + 1; continuation(); return true end
		world.module.new(built)
		local done, settled = World.settlements()
		world.composed.participants().key_combinations.apply("recommended", done)
		helpers.assert_eq(remap.calls, { { "apply",
			{ scope = "key_combinations", mode = "recommended", backup_path = "/backup-key_combinations" } } })
		remap.terminal(true, "ready", 0)
		helpers.assert_eq({ settled, deferred }, { { { true, "ready" } }, 1 })
	end)

	helpers.it("ignores a remap engine that is off or unavailable", function()
		local off, unproved = World.remap(), World.remap()
		off.enabled, unproved.enabled = false, 1
		for _, remap in ipairs({ off, unproved, {}, 12 }) do
			local world = World.load()
			world.module.new(options("remap", remap))
			helpers.assert_eq(world.composed.participants(), {})
		end
	end)
end)

helpers.describe("global scope admission", function()
	--- Builds one owner whose refreshes are recorded.
	local function build()
		local world, refreshes = World.load(), {}
		local owner = world.module.new(options("refresh", function(...) refreshes[#refreshes + 1] = World.list(...) end))
		return world, owner, refreshes
	end

	helpers.it("applies at once without debt and refreshes with the report", function()
		local world, owner, refreshes = build()
		helpers.assert_eq(owner.apply("clear"), "accepted")
		helpers.assert_eq(world.calls, { "pending", "apply:clear" })
		helpers.assert_eq(refreshes, {})
		world.finish(true, { point = "done" })
		world.finish(1, { point = "commit" })
		helpers.assert_eq(refreshes, { { true, { point = "done" } }, { false, { point = "commit" } } })
	end)

	helpers.it("settles a retained rollback before it applies", function()
		local world, owner, refreshes = build()
		world.debt, world.on_retry = true, function(done) done(true) end
		helpers.assert_eq(owner.apply("recommended"), "accepted")
		helpers.assert_eq(world.calls, { "pending", "retry", "apply:recommended" })
		helpers.assert_eq({ refreshes, world.logs }, { {}, {} })
	end)

	helpers.it("says so when the retained rollback does not settle", function()
		-- A retry that has not answered yet is no settlement either.
		for _, retry in ipairs({ function(done) done(false) end, function(done) done(1) end, function() end }) do
			local world, owner, refreshes = build()
			world.debt, world.on_retry = true, retry
			helpers.assert_eq(owner.apply("clear"), false)
			helpers.assert_eq(world.calls, { "pending", "retry" })
			helpers.assert_eq(refreshes, { { false, { scope = "global", mode = "clear", point = "acquire",
				kind = "rollback_pending", detail = "an earlier rollback is still pending" } } })
			helpers.assert_eq(world.logs, { { "error", { "menu.global_scope",
				"Scope %s %s refused: an earlier rollback is still pending.", "global", "clear" } } })
		end
	end)

	helpers.it("logs a malformed mode it refuses", function()
		local world, owner = build()
		world.debt = true
		helpers.assert_eq(owner.apply(nil), false)
		helpers.assert_eq(world.logs[1][2][4], "nil")
	end)

	helpers.it("exposes the composition's debt and its retry", function()
		local world, owner = build()
		world.debt = true
		helpers.assert_eq(owner.pending(), true)
		local done = function() end
		helpers.assert_eq(owner.retry_restore(done), true)
		helpers.assert_eq({ world.calls, world.retry == done }, { { "pending", "retry" }, true })
	end)
end)

return true
