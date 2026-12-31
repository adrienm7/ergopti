--- common/tests/lua/metrics/transfer/service_host.lua

--- ==============================================================================
--- MODULE: Scripted Service Host
--- DESCRIPTION:
--- The ports a driver gives the statistics vault and backup service, over values
--- that live in memory, for the contracts of that service.
--- ==============================================================================

local M = {}

local DIALOGS = { "opened", "changed", "remind", "confirm", "show_code", "copy", "ask", "ask_secret", "choose", "choose_among", "inform",
	"refuse", "warn", "busy", "restart", "choose_save", "choose_open", "choose_folder" }

local function nothing() end
local function never() return nil end
local function always() return true end

--- @param env table { json = { encode, decode } }
--- @param files table Sizes by path: what exists on this computer.
--- @param names table Names by folder.
--- @return table host, table seen What it was told, and the state it keeps.
function M.host(env, files, names)
	local seen = { opened = 0, changed = 0, log = {}, state = nil }
	local dialogs = { text = function(key) return key end, provision = function(on_done) on_done(true) end }
	for _, name in ipairs(DIALOGS) do dialogs[name] = nothing end
	function dialogs.opened() seen.opened = seen.opened + 1 end
	function dialogs.changed() seen.changed = seen.changed + 1 end
	return {
		dialogs = dialogs, json = env.json, app_name = "App", system = "linux", old_openssl = false,
		app_version = function() return "1.0.0" end, cipher = function() return {} end, tool = function(name) return "/bin/" .. name end, run = nothing,
		work_folder = never, remove_work = nothing, make_folder = always, write = always,
		metrics_dir = function() return "home/metrics//" end,
		list = function(folder) return names[folder] or {}, true end,
		size = function(path) return files[path] end,
		log = function(message) seen.log[#seen.log + 1] = message end,
		read_state = function() return seen.state end,
		write_state = function(text) seen.state = text return true end,
		clock = function() return 100000 end, now = function() return "2026-01-01T00:00:00Z" end,
		date = function() return "2026-01-01" end, now_ms = function() return 0 end,
		is_sealed = always, is_sealing = function() return false end,
		copy_out = function() return 1 end, holds_code = never, bring_in = always,
		wanted = always, reload = nothing, read_mark = never, write_mark = always, keyring = never,
	}, seen
end

--- Runs a case with a module replaced.
local function with_module(name, value, body)
	local former = package.loaded[name]
	package.loaded[name] = value
	local ok, failure = pcall(body)
	package.loaded[name] = former
	if not ok then error(failure, 0) end
end

--- Runs a case over a backup job that keeps what it is asked and always succeeds.
--- @param body function ({ ports, requests })
function M.with_backup_job(body)
	local built = { requests = {} }
	with_module("settings.engine.backup.backup_job", {
		new = function(ports)
			built.ports = ports
			return {
				save = function(request, on_done)
					built.requests[#built.requests + 1] = request
					on_done({ bytes = 1 })
				end,
				open = nothing, restore = nothing,
			}
		end,
	}, function() body(built) end)
end

--- Runs a case over scripted learned words.
function M.with_learned(learned, body) with_module("dictionary.engine.learned_owner", learned, body) end

return M
