--- tests/support/metrics/mutation/device_world.lua

--- ==============================================================================
--- MODULE: Device Ledger World
--- DESCRIPTION:
--- Scripted collaborators of the device ledger: exporter, importer, migration,
--- vault pass, clock, keyboard and store. Tests set the fields and read what was
--- asked of them.
--- ==============================================================================

local Isolated = require("tests.support.metrics.mutation.isolated")

local M = {}

--- The scan interval the scripted timings answer.
M.INTERVAL = 1000
M.TAP_MS = 123

local function fresh_world()
	return { now = 50000, quiet = true, statuses = { "idle" }, steps = 0, retries = 0, rebuilds = 0, written = 0,
		resets = 0, imports = 0, importers = 0, import_status = "idle", rereads = 0, can_reread = true, daily = 0,
		converted = 0, completed = false, purges = 0, purged = 0, purge_answer = true, meta = {}, executed = {},
		queries = 0 }
end

local function store_of(world)
	return {
		query_rows = function(sql)
			world.queries = world.queries + 1
			assert(sql:find("events_system", 1, true), sql)
			if not world.purges then return nil end
			return { tostring(world.purges) }
		end,
		exec_sql = function(sql)
			world.executed[#world.executed + 1] = sql
			return not world.refuse_exec
		end,
		get_meta = function(key) return world.meta[key] end,
		set_meta = function(key, value) world.meta[key] = tostring(value) return true end,
		derived_statement = function() end,
	}
end

local function exporter_of(world, options)
	return {
		new = function(given)
			world.exporter_given = given
			return {
				path = "/metrics/data.sql",
				prepare = function()
					world.prepares = (world.prepares or 0) + 1
					local answer = world.prepare or options.prepare
					if answer then return answer[1], answer[2], answer[3] end
					return true
				end,
				step = function()
					world.steps = world.steps + 1
					if world.raise then error(world.raise, 0) end
					local status = world.statuses[1]
					if #world.statuses > 1 then table.remove(world.statuses, 1) end
					return status, status == "failed" and world.reason or nil
				end,
				retry = function() world.retries = world.retries + 1 end,
				request_rebuild = function() world.rebuilds = world.rebuilds + 1 end,
				status = function() return { path = "/metrics/data.sql" } end,
			}
		end,
		native_ports = function() return {} end,
	}
end

local function importer_of(world)
	return {
		native_ports = function() return {} end,
		new = function(given)
			world.importers, world.given = world.importers + 1, given
			return {
				step = function() world.imports = world.imports + 1 return world.import_status end,
				restore = function(_, identity)
					world.restores, world.restored = (world.restores or 0) + 1, identity
					return world.restore_status
				end,
				reread = function() world.rereads = world.rereads + 1 return world.can_reread end,
			}
		end,
	}
end

local function stubs_of(world, options)
	return {
		["core.events.input_activity"] = { config_folder_quiet = function() return world.quiet end },
		["core.logger.engine.monotonic"] = { now_ms = function() return world.now end },
		["core.timing.engine.timings"] = { ms = function(section, key)
			if section == "keystats" and key == "hold_threshold_ms" then return M.TAP_MS end
			assert(section == "keystats" and key == "ledger_import_interval_ms", "an unexpected delay was asked")
			return M.INTERVAL
		end },
		["settings.engine.paths"] = { config = function(name) return "/config/" .. name end },
		["metrics.engine.ledger"] = exporter_of(world, options),
		["metrics.engine.ledger_import"] = importer_of(world),
		["metrics.engine.ledger_rebuild"] = { render = function(given) return given end },
		["core.fs.engine.paths"] = { shared = function(path)
			return path == "metrics/data/db/schema.sql" and "schema.sql" or nil
		end },
		["core.fs.adapters.file_system"] = { read = function()
			if not options.no_schema then return "schema text" end
		end },
		["core.network.engine.openssl_digest"] = { stream = not options.no_digest and function() end or nil,
			streaming = not options.no_digest },
		["metrics.engine.privacy.text_cipher"] = { is_waiting = function() return world.waiting == true end,
			decrypt = function(v) return v end, readable_keys = function() return "" end },
		["metrics.engine.privacy.text_migration"] = {
			is_running = function() return world.migrating == true end,
			get_progress = function() return { converted = world.converted, completed = world.completed } end,
		},
		["metrics.engine.privacy.vault_pass"] = {
			reset = function() world.resets = world.resets + 1 end,
			ledger_written = function() world.written = world.written + 1 end,
			take_rebuild = function(completed)
				world.seen_completed = completed
				local asked = world.take_rebuild
				world.take_rebuild = false
				return asked == true
			end,
			is_settled = function() return world.settled == true end,
		},
		["metrics.engine.transfer.host"] = { service = function()
			return { backup = { daily = function() world.daily = world.daily + 1 end,
				purged = function(device_id) world.copy_refreshed = device_id return world.copy_answer end } }
		end },
	}
end

--- Loads the device ledger over a new world.
--- @param options table|nil { prepare = { ok, reason }, no_schema, no_digest }
--- @param body function (device_ledger, world, log_lines)
function M.with(options, body)
	options = options or {}
	local world = fresh_world()
	world.store = store_of(world)
	world.on_purge = function() world.purged = world.purged + 1 return world.purge_answer end
	Isolated.with("metrics.engine.journal.device_ledger", stubs_of(world, options), function(Ledger, lines)
		body(Ledger, world, lines)
	end)
end

return M
