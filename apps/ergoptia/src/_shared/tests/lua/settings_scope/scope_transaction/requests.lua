--- _shared/tests/lua/settings_scope/scope_transaction/requests.lua

--- ==============================================================================
--- MODULE: Scoped Transaction Declaration And Request Vectors
--- DESCRIPTION:
--- What the owner refuses to be declared with, and the whole trace and refusal of
--- one request.
--- ==============================================================================

local Transaction = require("settings.engine.scope.transaction")
local World = require("tests.lua.settings_scope.scope_transaction.world")

local SOURCE, CANDIDATE, PENDING, ROW, build, trace = World.SOURCE, World.CANDIDATE, World.PENDING, World.ROW, World.build, World.trace

--- Refusals of a malformed option.
local function declaration_options(helpers)
	local eq = helpers.assert_eq
	local refuses = World.asserters(helpers)
	helpers.it("refuses each incomplete or malformed option", function()
		local function case(message, change)
			local world = build()
			change(world.options, world)
			refuses(message, world.open, message)
		end
		local paths = "scope transactions require distinct configuration and backup paths"
		refuses(paths, function() Transaction.new("options") end)
		case(paths, function(options) options.path = nil end)
		case(paths, function(options) options.backup_path = nil end)
		case(paths, function(options) options.backup_path = options.path end)
		local ports = "scope transaction ports are incomplete"
		case(ports, function(options) options.manifest = "manifest" end)
		case(ports, function(options) options.manifest = {} end)
		for _, port in ipairs({ "capture", "apply", "restore" }) do case(ports, function(options) options[port] = nil end) end
		local files = "scope transactions require serialized conditional publication"
		case(files, function(options) options.files = nil end)
		for _, method in ipairs({ "read_with_status", "write", "write_if_unchanged" }) do
			case(files, function(_, world) world.files[method] = nil end)
		end
		case("invalid scope preparation owner", function(options) options.prepare_batch = "writer" end)
		case("invalid unchanged-source policy", function(options) options.preserve_unchanged = 1 end)
		case("invalid edit value policy", function(options) options.allow_boolean = 1 end)
		case("invalid scope row selection", function(options) options.select = "a" end)
		case("invalid scope preset owners", function(options) options.presets = "a" end)
		case("invalid scope companion owners", function(options) options.companions = "a" end)
		local world = build()
		world.options.preserve_unchanged, world.options.allow_boolean, world.options.select = false, false, function() return true end
		world.options.prepare_batch = nil
		eq({ world.open().pending(), world.owner.committed() }, { false, false })
	end)
end

--- Refusals of a second file that is not its own.
local function declaration_second_files(helpers)
	local eq = helpers.assert_eq
	local refuses = World.asserters(helpers)
	helpers.it("refuses a second file that is not entirely its own", function()
		for _, kind in ipairs({ "preset", "companion" }) do
			local function case(message, change, id)
				local world = build()
				world["with_" .. kind]("side", { "side" }, "")
				local owners = world.options[kind .. "s"]
				local port = owners.side
				local replaced = change and change(port)
				owners.side = nil
				owners[id or "side"] = replaced or port
				refuses(message, world.open, kind .. " " .. message)
			end
			local invalid = "invalid scope " .. kind .. " owner"
			case(invalid, nil, 3)
			case(invalid, nil, "")
			case(invalid, function() return "side" end)
			local distinct = "scope " .. kind .. " side requires its own distinct file and backup paths"
			case(distinct, function(port) port.path = nil end)
			case(distinct, function(port) port.backup_path = nil end)
			case(distinct, function(port) port.backup_path = "side" end)
			case(distinct, function(port) port.path = "config" end)
			case(distinct, function(port) port.backup_path = "config.bak" end)
			case(distinct, function(port) port.backup_path = "config" end)
		end
		local world = build()
		world.with_preset("side", nil, "")
		world.options.presets.side.render = "text"
		refuses("scope preset side requires a pure renderer", world.open)
		world.options.presets.side.render = function() end
		world.options.presets.side.prefixes = "side"
		refuses("scope preset side has invalid prefixes", world.open)
		world.options.presets.side.prefixes = nil
		world.with_companion("side", { "side" }, "")
		refuses("scope companion side shadows a preset", world.open)
		world.options.presets = {}
		world.options.companions.side.prepare = "text"
		refuses("scope companion side requires a preparation owner", world.open)
		world.options.companions.side.prepare = function() end
		for _, prefixes in ipairs({ "side", false, {} }) do
			world.options.companions.side.prefixes = prefixes
			refuses("scope companion side requires its prefixes", world.open)
		end
		world.options.companions.side.prefixes = { "side" }
		eq(world.open().pending(), false)
	end)
end

--- Port arguments, re-entry and owner isolation.
local function request_ports(helpers)
	local eq = helpers.assert_eq
	helpers.it("backs up, applies, then publishes, and hands each port its exact arguments", function()
		local world = build()
		world.with_hooks()
		world.options.owners = { "owners" }
		world.options.owned_paths = function() return { "a.dynamic" } end
		eq({ world.open().apply("whole", "clear") }, { true, nil, CANDIDATE })
		eq(world.take(), trace("write config.bak absent", "apply", "write config ok", "after_publish original"))
		eq(world.disk, { config = CANDIDATE, ["config.bak"] = SOURCE })
		eq(world.planned, { "whole", "clear", { "a.dynamic" }, { "owners" } })
		local source = { status = "ok", content = SOURCE }
		eq(world.seen.capture, { source, CANDIDATE, { ROW }, {} })
		eq(world.seen.apply, { { a = { key = 2 } }, { ROW }, source, CANDIDATE, {} })
		eq({ world.owner.committed(), world.owner.pending() }, { true, false })
		world.options.owned_paths = nil
		world.owner.apply("whole", "recommended")
		eq(world.planned, { "whole", "recommended", {}, { "owners" } })
	end)

	helpers.it("refuses every entry while one of its ports runs", function()
		for _, port in ipairs({ "prepare", "capture", "apply", "write" }) do
			local world = build()
			local seen
			world.at = { [port] = function()
				local owner = world.owner
				seen = { owner.pending(), { owner.apply("whole", "clear") }, owner.retry_restore(), { owner.revert() } }
			end }
			eq(world.open().apply("whole", "clear"), true, port)
			eq(seen, { true, { false, PENDING }, false, { false, PENDING } }, port)
			eq(world.owner.pending(), false)
		end
	end)

	helpers.it("keeps the state of each owner apart", function()
		local first, second = build(), build()
		first.open().apply("whole", "clear")
		second.open()
		eq({ first.owner.committed(), second.owner.committed() }, { true, false })
		second.answers.apply, second.answers.restore = false, false
		second.owner.apply("whole", "clear")
		eq({ first.owner.pending(), second.owner.pending() }, { false, true })
	end)
end

--- Refusals before the runtime, and the shared writer.
local function request_preparation(helpers)
	local eq = helpers.assert_eq
	local _, refused = World.asserters(helpers)
	helpers.it("refuses an unusable plan or preparation before the runtime is captured", function()
		local world = build()
		world.options.manifest.scope_plan = function() error("unknown configuration scope", 0) end
		world.open()
		refused(world, "unknown configuration scope", {})
		world = build()
		world.plan.presets = { { preset = "file" } }
		world.open()
		refused(world, "scope requires separate preset ownership", { "plan whole clear 2" })
		world = build()
		world.options.owned_paths = function() return "a.b" end
		world.open()
		refused(world, "dynamic configuration ownership is unavailable", { "plan whole clear 2" })
		local prepared = { "plan whole clear 2", "plan whole clear 4", "prepare config 1 true" }
		local inexact = "scope preparation did not return an exact source and candidate"
		for _, case in ipairs({
			{ "not writable", { false, "not writable" } }, { "truthy", { 1, "truthy", CANDIDATE, { status = "absent" } } },
			{ inexact, { true, nil, nil, { status = "absent" } } }, { inexact, { true, nil, CANDIDATE } },
			{ inexact, { true, nil, CANDIDATE, { status = "error" } } }, { inexact, { true, nil, CANDIDATE, { status = "ok" } } },
			{ "scope candidate is not valid TOML", { true, nil, "[a\n", { status = "ok", content = SOURCE } } },
		}) do
			world = build()
			world.prepared = case[2]
			world.open()
			refused(world, case[1], prepared, case[1])
		end
	end)

	helpers.it("prepares through the shared writer unless its host owns the batch", function()
		local world = build()
		world.options.prepare_batch = nil
		eq({ world.open().apply("whole", "clear") }, { true, nil, CANDIDATE })
		eq(world.disk.config, CANDIDATE)
	end)

	helpers.it("creates an absent file without a backup and removes it on revert", function()
		local world = build()
		world.disk = {}
		eq(world.open().apply("whole", "clear"), true)
		eq(world.take(), trace("apply", "write config absent"))
		eq(world.seen.capture[1], { status = "absent" })
		eq({ world.owner.revert() }, { true })
		eq({ world.take(), world.disk }, { { "restore original", "delete config" }, {} })
	end)
end

--- What each refusing step undoes.
local function request_refusals(helpers)
	local eq = helpers.assert_eq
	local _, refused = World.asserters(helpers)
	helpers.it("undoes the runtime it touched for each refusing step, and nothing before", function()
		local cases = {
			{ "runtime snapshot was not acknowledged", function(world) world.answers.capture = false end, {} },
			{ "native fault", function(world) world.answers.capture = "raise" end, {} },
			{ "backup refused: disk full", function(world) world.script["config.bak"] = { false, false, "disk full" } end,
				{ "write config.bak absent" } },
			{ "backup verification failed", function(world) world.script["config.bak"] = { true, true, nil, nil, "torn" } end,
				{ "write config.bak absent" } },
			{ "backup verification failed", function(world) world.script["config.bak"] = { true, false } end, { "write config.bak absent" } },
			{ "runtime application refused", function(world) world.answers.apply = false end,
				{ "write config.bak absent", "apply", "restore original" } },
			{ "runtime application refused", function(world) world.answers.apply = 1 end,
				{ "write config.bak absent", "apply", "restore original" } },
			{ "native fault", function(world) world.answers.apply = "raise" end, { "write config.bak absent", "apply", "restore original" } },
			{ "disk full", function(world) world.script.config = { false, false, "disk full" } end,
				{ "write config.bak absent", "apply", "write config ok", "restore original" } },
		}
		for index, case in ipairs(cases) do
			local world = build()
			case[2](world)
			world.open()
			refused(world, case[1], trace((table.unpack or unpack)(case[3])), index .. " " .. case[1])
			eq({ world.disk.config, world.runtime }, { SOURCE, "original" }, index .. " " .. case[1])
		end
		for _, acknowledged in ipairs({ false, 1 }) do
			local world = build()
			world.with_hooks()
			world.answers.after_publish = acknowledged
			world.open()
			refused(world, "publication delivery acknowledgement refused", trace("write config.bak absent", "apply", "write config ok",
				"after_publish original", "before_restore original", "restore original", "write config ok", "after_restore original"))
			eq(world.disk.config, SOURCE)
		end
	end)

	helpers.it("forgets the former commit as soon as a request runs", function()
		local world = build()
		world.open().apply("whole", "clear")
		world.disk["config.bak"], world.prepared = nil, { false, "not writable" }
		world.owner.apply("whole", "clear")
		eq({ world.owner.committed(), { world.owner.revert() } }, { false, { false, "no committed publication to revert" } })
	end)
end

--- Registers these vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("scope transaction declaration (boundaries)", function()
		declaration_options(helpers)
		declaration_second_files(helpers)
	end)

	helpers.describe("scope transaction request (boundaries)", function()
		request_ports(helpers)
		request_preparation(helpers)
		request_refusals(helpers)
	end)
end
