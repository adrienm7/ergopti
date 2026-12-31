--- tests/support/metrics/mutation/transfer_world.lua

--- ==============================================================================
--- MODULE: Transfer Host World
--- DESCRIPTION:
--- Loads the Linux ports of the statistics transfer over stand-ins for the
--- programs, the private files, the dialogs and the vault, and records what
--- each port asked of them.
--- ==============================================================================

local Isolated = require("tests.support.metrics.mutation.isolated")

local M = {}

local function recorder(world, name, answer)
	return function(...)
		world.calls[#world.calls + 1] = { name, ... }
		if world.answers[name] ~= nil then return world.answers[name] end
		return answer
	end
end

local function shell_of(world)
	return {
		quote = function(value) return "<" .. value .. ">" end,
		exec_checked = recorder(world, "exec", true),
		has_command = function() return true end,
		run_async = function(program, argv, options, on_done)
			world.spawned = { program = program, argv = argv, options = options, finish = on_done }
			if world.refuse_spawn then return nil, "no process" end
			return {}
		end,
	}
end

local function dialog_stubs(world)
	local function keep(name)
		return function(...) world.shown[name] = { ... } end
	end
	return {
		["core.ui.ui.async_dialog"] = { confirm = keep("confirm"), confirm_secret = keep("confirm_secret"),
			choose_among = keep("choose_among"),
			message = keep("message"), choose_path = keep("choose_path") },
		["core.ui.ui.text_prompt"] = { ask_async = keep("ask") },
		["core.i18n.engine.i18n"] = { get = function(key) return "tr:" .. key end },
		["settings.engine.backup.backup_file"] = { EXTENSION = "ext" },
		["platform.system.notifier"] = { send = keep("notify") },
		["clipboard.adapters.clipboard"] = { write_transient = recorder(world, "copy", true) },
	}
end

local function stubs_of(world)
	local stubs = dialog_stubs(world)
	stubs["metrics.engine.transfer.transfer_service"] = {
		owner = function(build, keyring) return { build = build, keyring = keyring } end,
	}
	stubs["updater.engine.manager"] = { current_version = function() return "3.2.1" end }
	stubs["updater.engine.config_backup"] = { owner = function() return world.settings end }
	stubs["core.process.adapters.shell_runner"] = shell_of(world)
	stubs["core.process.engine.system_commands"] = { path = function(name) return "/bin-of/" .. name end }
	stubs["settings.engine.preferences.owned_programs"] = { path = function(name) return "/package/" .. name end }
	stubs["settings.engine.paths"] = {
		cache = function(name) return name and "/cache/" .. name or "/cache" end,
		state = function(name) return "/state/" .. name end,
		config = function(name) return name and "/config/" .. name or "/config" end,
		home = function() return "/home/me//" end,
	}
	stubs["core.crypto.engine.random_source"] = { bytes = function(count)
		if not world.no_random then return string.rep("\1", count) end
	end }
	stubs["metrics.engine.left_files"] = { work_folder_name = function(suffix) return "transfer-1-2-" .. suffix end }
	stubs["core.fs.engine.private_file"] = { replace = recorder(world, "replace", true) }
	stubs["core.fs.engine.file_head"] = { read = recorder(world, "head", "kept state") }
	stubs["metrics.engine.ledger"] = { native_ports = function()
		return { list = function(folder) return world.listing[folder] end, size = recorder(world, "size", 12) }
	end }
	stubs["metrics.engine.privacy.vault"] = {
		keyring = function() return world.keyring end,
		provision = recorder(world, "provision"),
		reload = recorder(world, "reload"),
		read_mark = recorder(world, "read_mark", "vault-9"),
		write_mark = recorder(world, "write_mark", true),
		cipher = function() return { "cipher" } end,
	}
	stubs["metrics.engine.privacy.text_cipher"] = { is_sealing = recorder(world, "is_sealing", true) }
	return stubs
end

--- Loads the module over a new world.
--- @param body function (host_module, world, log_lines)
function M.with(body)
	local world = { calls = {}, answers = {}, shown = {}, listing = {}, keyring = { "keyring" } }
	Isolated.with("metrics.engine.transfer.host", stubs_of(world), function(Host, lines)
		body(Host, world, lines)
	end)
end

--- The last call recorded under a name, without the name.
function M.last(world, name)
	for index = #world.calls, 1, -1 do
		if world.calls[index][1] == name then return { select(2, unpack(world.calls[index])) } end
	end
end

return M
