--- tests/unit/metrics/settings/test_scope_runtime.lua

--- ==============================================================================
--- MODULE: Statistics Settings Restore And Clear (Linux)
--- DESCRIPTION:
--- What a restore or a clear of the statistics settings hands to the collector,
--- the floating readout and the panel readout, in which order, what happens when
--- one of them refuses, and what the menu row and the log report.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

local SOURCE = "[metrics]\nenabled = true\nprivate_filter_enabled = false\nnever_clear = true\n"
	.. 'disabled_apps = ["Firefox"]\nwpm_widget_visible = true\nwpm_widget_colors = false\n'
	.. "wpm_widget_graph = false\nwpm_menubar_visible = true\nwpm_menubar_colors = false\n"

local FRESH = { "metrics.engine.preferences", "metrics.engine.scope", "settings.engine.scope.registry",
	"settings.engine.migration.outdated" }

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do out[key] = copy(item) end
	return out
end

--- A runtime owner that keeps what it is handed.
local function owner(name, journal, snapshot)
	local self = { snapshot = snapshot, applied = {}, refuse = {} }
	self.configuration_snapshot = function() return copy(self.snapshot) end
	self.apply_configuration = function(state)
		journal[#journal + 1] = name
		self.applied[#self.applied + 1] = copy(state)
		if self.refuse[#self.applied] then return false end
		return true
	end
	return self
end

local function owners()
	local journal = {}
	return {
		journal = journal,
		collector = owner("collector", journal, { enabled = true, private_filter_enabled = false,
			secure_filter_enabled = false, system_auth_filter_enabled = false, never_clear = true,
			disabled_apps = { "Firefox" } }),
		widget = owner("widget", journal, { running = true, shown = true, use_source_colors = false,
			graph = false, last_draw_s = 12, history = {} }),
		readout = owner("readout", journal, { running = true, use_colors = false, presentation = { icon = "i" },
			last_update_s = 5, last_key = "k" }),
	}
end

--- The scope over one isolated config.toml.
local function with_scope(body, source)
	Sandbox.with_config(source or SOURCE, function(path)
		local paths = { config = function() return path end }
		local backup = path .. ".kept"
		World.with({ ["settings.engine.paths"] = paths }, FRESH, function(lines)
			local parts = owners()
			parts.path, parts.backup, parts.lines = path, backup, lines
			parts.scope = require("metrics.engine.scope")
			parts.new = function(extra)
				local options = { path = path, backup_path = backup, collector = parts.collector,
					widget = parts.widget, readout = parts.readout }
				for key, value in pairs(extra or {}) do options[key] = value end
				return parts.scope.new(options)
			end
			body(parts)
		end)
		os.remove(backup)
	end)
end

H.describe("statistics settings restore", function()
	H.it("works before any config.toml exists (scope-absent)", function()
		with_scope(function(W)
			os.remove(W.path)
			H.assert_eq(W.new().apply("recommended"), true)
			H.assert_eq(W.collector.applied[2].private_filter_enabled, true)
		end)
	end)

	H.it("an owner that can no longer describe itself refuses the change (scope-lost)", function()
		with_scope(function(W)
			local described = 0
			W.widget.configuration_snapshot = function()
				described = described + 1
				if described > 1 then return nil end
				return { running = true, shown = true, history = {} }
			end
			local before = Sandbox.read_bytes(W.path)
			local committed, why = W.new().apply("recommended")
			H.assert_eq(committed, false)
			H.assert_contains(why, "runtime application refused")
			H.assert_eq(Sandbox.read_bytes(W.path), before)
		end)
	end)

	H.it("needs every runtime owner (scope-owners)", function()
		with_scope(function(W)
			for _, missing in ipairs({ "collector", "widget", "readout" }) do
				local ok, why = pcall(W.new, { [missing] = false })
				H.assert_eq(ok, false, missing)
				H.assert_contains(tostring(why), "requires all runtime owners")
			end
		end)
	end)

	H.it("an owner that cannot describe itself stops the restore before any change (scope-snapshot)", function()
		for _, name in ipairs({ "collector", "widget", "readout" }) do
			with_scope(function(W)
				W[name].snapshot = nil
				local before = Sandbox.read_bytes(W.path)
				local committed, why = W.new().apply("recommended")
				H.assert_eq(committed, false, name)
				H.assert_contains(why, "snapshot was not acknowledged")
				H.assert_eq(Sandbox.read_bytes(W.path), before)
				H.assert_eq(W.journal, {}, "nothing is told to change")
			end)
		end
	end)

	H.it("a restore hands every owner its defaults, collection paused first (scope-recommended)", function()
		with_scope(function(W)
			H.assert_eq(W.new().apply("recommended"), true)
			H.assert_eq(W.journal, { "collector", "widget", "readout", "collector" })
			local paused, final = W.collector.applied[1], W.collector.applied[2]
			H.assert_eq(paused.enabled, false, "nothing is collected while the surfaces change")
			H.assert_eq(paused.never_clear, false)
			H.assert_eq(final, { enabled = true, private_filter_enabled = true, secure_filter_enabled = true,
				system_auth_filter_enabled = true, never_clear = false, disabled_apps = {} })
			H.assert_eq(W.widget.applied[1], { running = false, shown = false, use_source_colors = true,
				graph = true, history = {} })
			H.assert_eq(W.readout.applied[1], { running = false, use_colors = true })
		end)
	end)
end)

H.describe("statistics settings restore, continued", function()
	H.it("a restore keeps the running consent, a clear withdraws it (scope-consent)", function()
		local bare = "[metrics]\nprivate_filter_enabled = false\n"
		with_scope(function(W)
			H.assert_eq(W.new().apply("recommended"), true)
			H.assert_eq(W.collector.applied[2].enabled, true, "a restore does not decide the consent")
		end, bare)
		with_scope(function(W)
			H.assert_eq(W.new().apply("clear"), true)
			H.assert_eq(W.collector.applied[2].enabled, false)
		end, bare)
	end)

	H.it("a surface whose settings a restore leaves out keeps what it shows (scope-untouched)", function()
		with_scope(function(W)
			local real = require("menu.engine.manifest_reader")
			-- The manifest can keep a setting out of a restore, as it does the consent.
			local manifest = setmetatable({ scope_plan = function(...)
				local plan, kept = real.scope_plan(...), {}
				for _, row in ipairs(plan.operations) do
					if not row.key:find("^wpm_") then kept[#kept + 1] = row end
				end
				plan.operations = kept
				return plan
			end }, { __index = real })
			World.with({ ["menu.engine.manifest_reader"] = manifest }, FRESH, function()
				local scope = require("metrics.engine.scope")
				H.assert_eq(scope.new({ path = W.path, backup_path = W.backup, collector = W.collector,
					widget = W.widget, readout = W.readout }).apply("recommended"), true)
			end)
			H.assert_eq(W.collector.applied[2].private_filter_enabled, true)
			H.assert_eq(W.widget.applied[1], { running = true, shown = true, use_source_colors = false,
				graph = false, history = {} })
			H.assert_eq(W.readout.applied[1], { running = true, use_colors = false, presentation = { icon = "i" } })
		end, "[metrics]\nprivate_filter_enabled = false\n")
	end)

	for _, case in ipairs({ { "collector", 1 }, { "widget", 1 }, { "readout", 1 }, { "collector", 2 } }) do
		local name, call = case[1], case[2]
		H.it("a refusal by the " .. name .. " (call " .. call .. ") puts everything back (scope-refused)", function()
			with_scope(function(W)
				W[name].refuse[call] = true
				local before = Sandbox.read_bytes(W.path)
				local committed, why = W.new().apply("recommended")
				H.assert_eq(committed, false)
				H.assert_contains(why, "runtime application refused")
				H.assert_eq(Sandbox.read_bytes(W.path), before)
				for _, part in ipairs({ W.collector, W.widget, W.readout }) do
					local last = part.applied[#part.applied]
					H.assert_eq(last, part.snapshot, "each owner ends on what it had")
				end
			end)
		end)
	end

	H.it("an outdated value is named in the log when it is cleared (scope-outdated)", function()
		with_scope(function(W)
			H.assert_eq(W.new().apply("clear"), true)
			H.assert_contains(World.said(W.lines, "warn"), "metrics.enabled")
		end, '[metrics]\nenabled = "yes"\n')
	end)

	H.it("uses the daemon's own file access when none is given (scope-files)", function()
		with_scope(function(W)
			local seen = {}
			local real = require("core.fs.adapters.file_system")
			local recording = setmetatable({ write_if_unchanged = function(target, ...)
				seen[#seen + 1] = target
				return real.write_if_unchanged(target, ...)
			end }, { __index = real })
			local previous = package.loaded["core.fs.adapters.file_system"]
			package.loaded["core.fs.adapters.file_system"] = recording
			local ok, failure = pcall(function() H.assert_eq(W.new().apply("recommended"), true) end)
			package.loaded["core.fs.adapters.file_system"] = previous
			if not ok then error(failure, 0) end
			H.assert_eq(seen, { W.backup, W.path })
		end)
	end)
end)

--- The menu entry point over fake daemon modules; answers the written targets.
local function with_menu(body)
	with_scope(function(W)
		local targets = {}
		local real = require("core.fs.adapters.file_system")
		local files = setmetatable({ write_if_unchanged = function(target, ...)
			targets[#targets + 1] = target
			if W.refuse_config and target == W.path then return false, "injected refusal" end
			return real.write_if_unchanged(target, ...)
		end }, { __index = real })
		World.with({ ["metrics.engine.keystats"] = W.collector, ["metrics.ui.wpm.widget"] = W.widget,
			["metrics.ui.wpm.tray_readout"] = W.readout, ["core.fs.adapters.file_system"] = files },
			FRESH, function(lines)
				local scope = require("metrics.engine.scope")
				body(W, scope, lines, targets)
				for _, target in ipairs(targets) do
					if target ~= W.path then os.remove(target) end
				end
			end)
	end)
end

H.describe("statistics settings menu request", function()
	H.it("only a restore or a clear is accepted (scope-mode)", function()
		with_menu(function(W, scope)
			for _, mode in ipairs({ "reset", false }) do
				local committed, why = scope.apply(mode)
				H.assert_eq(committed, false)
				H.assert_eq(why, "invalid metrics scope mode")
			end
			H.assert_eq(W.journal, {})
		end)
	end)

	H.it("each request keeps its own backup and is logged (scope-backup)", function()
		with_menu(function(W, scope, lines, targets)
			H.assert_eq(scope.apply("recommended"), true)
			Sandbox.write_bytes(W.path, SOURCE)
			H.assert_eq(scope.apply("clear"), true)
			local backups = {}
			for _, target in ipairs(targets) do
				if target ~= W.path then backups[#backups + 1] = target end
			end
			H.assert_eq(#backups, 2)
			H.assert_contains(backups[1], W.path .. ".metrics-")
			H.assert_true(backups[1]:sub(#W.path + 1):match("^%.metrics%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-1%.bak$") ~= nil, backups[1]:sub(#W.path + 1))
			H.assert_true(backups[2]:sub(#W.path + 1):match("%-2%.bak$") ~= nil, backups[2]:sub(#W.path + 1))
			local said = World.said(lines, "info")
			H.assert_contains(said, "Metrics scope 'recommended' started")
			H.assert_contains(said, "Metrics scope 'recommended' completed")
			H.assert_contains(said, "Metrics scope 'clear' completed")
		end)
	end)

	H.it("a refused request says why and an unfinished one blocks the next (scope-pending)", function()
		with_menu(function(W, scope, lines)
			local registry = require("settings.engine.scope.registry")
			H.assert_eq(registry.pending_names(), {})
			-- The widget accepts the new state, then refuses to take the old one back.
			W.widget.refuse[2], W.widget.refuse[3] = true, true
			W.refuse_config = true
			local committed, why = scope.apply("recommended")
			H.assert_eq(committed, false)
			H.assert_contains(World.said(lines, "error"), "Metrics scope 'recommended' refused: " .. tostring(why))
			H.assert_eq(registry.pending_names(), { "metrics_scope" }, "quitting is held back")
			local second, detail = scope.apply("clear")
			H.assert_eq(second, false)
			H.assert_eq(detail, "metrics rollback is pending")
			W.refuse_config = false
			H.assert_eq(scope.apply("clear"), true, "the next request settles the old one first")
			H.assert_eq(registry.pending_names(), {})
		end)
	end)

	H.it("takes part in a composed restore and can be undone (scope-participant)", function()
		with_menu(function(W, scope)
			local participant = scope.participant()
			local before = Sandbox.read_bytes(W.path)
			local answered
			participant.apply("recommended", function(ok) answered = ok end)
			H.assert_eq(answered, true)
			participant.revert(function(ok) answered = ok end)
			H.assert_eq(answered, true)
			H.assert_eq(Sandbox.read_bytes(W.path), before)
		end)
	end)
end)
