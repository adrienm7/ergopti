--- common/updater/engine/config_backup/binding.lua

--- ==============================================================================
--- MODULE: Configuration Backup Binding (Shared)
--- DESCRIPTION:
--- The assembly both drivers' updater/engine/config_backup.lua used to repeat:
--- read the `config_backup` rules from the shared updater defaults, refuse with
--- one logged line when they are unusable, resolve the roots, honour the test
--- seam, and hand the pieces to the shared owner (updater/engine/config_backup/core.lua).
--- What stays in a driver is what only it can know: how a folder is listed and a
--- file read or published, the clock, where the shared defaults are read from,
--- and which roots exist (macOS has the configuration folder; Linux adds the
--- settings store file beside it).
---
--- FEATURES & RATIONALE:
--- 1. One refusal path. An unusable rule block and an unresolvable root both log
---    one error and return nil plus a reason; neither falls back to a guess.
--- 2. Built per use. The owner is rebuilt on each call because the configuration
---    folder can move while the driver runs (the paths editor).
--- 3. No load-time driver dependency: every collaborator is a port, so the module
---    loads in a test that builds no driver paths.
--- ==============================================================================

local Shared = require("updater.engine.config_backup.core")

local M = {}

local UNDONE_NOTICE_KEY = "dialog.backup.restore_undone"





-- ==============================
-- ==============================
-- ======= 1/ Public API ========
-- ==============================
-- ==============================

--- Builds one driver's backup binding.
--- @param ports table {
---   logger        table     The driver's logger.
---   system        string    The computer, as the shared rules name it.
---   log           string    Tag passed as the logger's first argument.
---   defaults      function  () -> decoded updater defaults | nil, reason.
---   json          table     { encode(value) -> string, decode(text) -> value | nil, err }.
---   file_ports    function  () -> the owner's classified directory, read and publication ports.
---   clock         function  () -> { stamp, iso }, UTC wall-clock time of a backup.
---   default_roots function  () -> roots | nil, reason, log_text. The roots of
---                           this driver; log_text is the one error line of a refusal.
---   overrides     function  () -> table | nil. Test seam: { roots, io, clock }.
--- }
--- @return table binding { owner = function() -> owner | nil, reason, recover = function(config_dir) -> undone,
---   tell_undone = function(notify) }
function M.new(ports)
	assert(type(ports) == "table" and type(ports.logger) == "table" and type(ports.log) == "string",
		"config_backup_binding needs a logger and a log tag")
	assert(type(ports.defaults) == "function" and type(ports.file_ports) == "function"
		and type(ports.clock) == "function" and type(ports.default_roots) == "function"
		and type(ports.overrides) == "function", "config_backup_binding needs its ports")
	assert(type(ports.json) == "table", "config_backup_binding needs a JSON codec")
	assert(type(ports.system) == "string", "config_backup_binding needs the name of its system")

	local binding, untold = {}, false

	--- Builds the owner over the current configuration folder.
	--- @return table|nil owner
	--- @return string|nil error
	function binding.owner()
		local decoded, defaults_err = ports.defaults()
		local rules, err
		if decoded == nil then
			err = defaults_err
		else
			rules, err = Shared.rules(decoded, ports.system)
		end
		if not rules then
			ports.logger.error(ports.log, "Configuration backup unavailable: %s.", tostring(err))
			return nil, err
		end
		local overrides = ports.overrides() or {}
		local roots = overrides.roots
		if not roots then
			local reason, log_text
			roots, reason, log_text = ports.default_roots()
			if not roots then
				ports.logger.error(ports.log, "%s", tostring(log_text or reason))
				return nil, reason
			end
		end
		return Shared.new({
			rules = rules,
			roots = roots,
			io = overrides.io or ports.file_ports(),
			json = ports.json,
			clock = overrides.clock or ports.clock,
			logger = ports.logger,
			log = ports.log,
		}), nil
	end

	--- Undoes a restore the program did not finish. The start calls it on every run, so the
	--- roots are only built when there is something to undo.
	--- @param config_dir string The configuration folder.
	--- @return boolean undone
	function binding.recover(config_dir)
		local decoded, unread = ports.defaults()
		local rules, err = Shared.rules(decoded, ports.system)
		if not rules then
			ports.logger.error(ports.log, "A cut restore cannot be looked for: %s.", tostring(unread or err))
			return false
		end
		local _, status = ports.file_ports().read(Shared.marker(config_dir, rules))
		if status == "absent" then return false end
		local owner = binding.owner()
		untold = owner ~= nil and owner.recover()
		return untold
	end

	--- Says once that a cut restore was undone. The start calls it later than recover(), which
	--- runs before the language of the settings is known.
	--- @param notify function (locale key) -> sent, detail
	function binding.tell_undone(notify)
		if not untold then return end
		untold = false
		local sent, detail = notify(UNDONE_NOTICE_KEY)
		if not sent then
			ports.logger.error(ports.log, "The notice of an undone restore was not shown: %s.", tostring(detail or "refused"))
		end
	end

	return binding
end

return M
