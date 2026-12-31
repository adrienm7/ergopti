--- tests/unit/updater/engine/install/test_config_backup_rules.lua

--- ==============================================================================
--- MODULE: Configuration Backup Rules Edges
--- DESCRIPTION:
--- A backup block that could write outside the configuration, copy a backup
--- into itself or restore an impossible manifest is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = helpers.load_module("updater.engine.config_backup.core")
local Binding = helpers.load_module("updater.engine.config_backup.binding")
local World = require("tests.support.updater.backup_world")
local Json = require("core.text.engine.json")

local function refused(change, reason)
	helpers.assert_eq({ Core.rules(World.defaults(change), "linux") }, { nil, reason }, reason)
end

helpers.describe("configuration backup rules", function()
	helpers.it("(backup-rules) reads the block into rules", function()
		local rules = assert(Core.rules(World.defaults(), "linux"))
		helpers.assert_eq(rules, { folder = "backups", manifest = "manifest.json", unfinished = "cut.json",
			kinds = { pre_install = "pre-install", pre_restore = "pre-restore" },
			extensions = { ".toml", ".json", ".lua" }, excluded = { backups = true, metrics = true }, device_files = {},
			personal_code = { system = "linux", extensions = { linux = { ".lua" } }, files = { "w.json" }, settings_file = "a.toml", switches = { "x.on" } } })
		helpers.assert_eq(Core.SCHEMA_VERSION, 1)
	end)

	helpers.it("(backup-rules) leaves out the files of this computer that sit among the settings", function()
		local handle = assert(io.open(helpers.driver_root() .. "/../common/updater/data/defaults.json", "rb"))
		local rules = assert(Core.rules(Json.decode(handle:read("*a")), "linux"))
		handle:close()
		-- The keys of the AI providers, and the store of what this computer alone chose
		for _, path in ipairs({ require("ai.engine.settings.api_entries").path(), require("core.fs.adapters.storage").path() }) do
			helpers.assert_true(rules.device_files[path:match("[^/]+$")] == true, path)
		end
	end)

	helpers.it("(backup-rules) names the files another computer cannot read", function()
		local rules = assert(Core.rules(World.defaults(function(b) b.device_files = { "keys.json" } end), "linux"))
		helpers.assert_eq(rules.device_files, { ["keys.json"] = true })
		refused(function(b) b.device_files = { "a/keys.json" } end, "config_backup has an invalid device file")
	end)

	helpers.it("(backup-rules) refuses names that are not one folder entry", function()
		local names = "config_backup needs a folder and a manifest name"
		for _, bad in ipairs({ "", ".", "..", "a/b", "a\\b", 7 }) do
			refused(function(b) b.folder = bad end, names)
			refused(function(b) b.manifest = bad end, names)
			refused(function(b) b.unfinished = bad end, "config_backup does not name the file of an unfinished restore")
		end
		local kinds = "config_backup needs two distinct kind prefixes"
		refused(function(b) b.kinds = "x" end, kinds)
		refused(function(b) b.kinds.pre_install = ".." end, kinds)
		refused(function(b) b.kinds.pre_restore = "a/b" end, kinds)
		refused(function(b) b.kinds.pre_restore = b.kinds.pre_install end, kinds)
	end)

	helpers.it("(backup-rules) refuses a list that would copy nothing or everything", function()
		local none = "config_backup lists no extension"
		refused(function(b) b.include_extensions = 7 end, none)
		refused(function(b) b.include_extensions = {} end, none)
		for _, bad in ipairs({ 7, "toml", ".", ".a.b", "x.toml" }) do
			refused(function(b) b.include_extensions = { bad } end, "config_backup has an invalid extension")
		end
		refused(function(b) b.exclude_dirs = { "a/b" } end, "config_backup has an invalid excluded folder")
		local own = "config_backup must exclude its own folder"
		refused(function(b) b.exclude_dirs = { "metrics" } end, own)
		refused(function(b) b.exclude_dirs = nil end, own)
		for _, defaults in ipairs({ 7, {}, { config_backup = "x" } }) do
			helpers.assert_eq({ Core.rules(defaults) }, { nil, "updater defaults declare no config_backup block" })
		end
	end)

	helpers.it("(backup-contained) only a path that stays inside its root is one", function()
		for _, path in ipairs({ "a", "a/b.toml", "..a", "a..", ".a/b" }) do
			helpers.assert_eq(Core._contained(path), true, path)
		end
		for _, path in ipairs({ "", "/a", "a\\b", "a\0b", "a//b", "a/", "./a", "a/.", "..", "a/../b", 7 }) do
			helpers.assert_eq(Core._contained(path), false, tostring(path))
		end
	end)
end)

helpers.describe("configuration backup rules: personal code", function()
	helpers.it("(backup-rules) refuses a block that does not say what personal code is", function()
		local unsaid = "config_backup does not say what personal code is"
		refused(function(b) b.personal_code = nil end, unsaid)
		refused(function(b) b.personal_code.extensions = nil end, unsaid)
		refused(function(b) b.personal_code.extensions = {} end, unsaid)
		refused(function(b) b.personal_code.extensions.linux = {} end, unsaid)
		helpers.assert_eq({ Core.rules(World.defaults()) }, { nil, unsaid }, "a computer without a name")
		refused(function(b) b.personal_code.switches = nil end, unsaid)
		refused(function(b) b.personal_code.files = nil end, unsaid)
		refused(function(b) b.personal_code.files = { "a/w.json" } end, "config_backup copies no such file of personal code")
		refused(function(b) b.personal_code.files = { "w.txt" } end, "config_backup copies no such file of personal code")
		refused(function(b) b.personal_code.settings_file = "a/b.toml" end, unsaid)
		refused(function(b) b.personal_code.extensions.windows = { ".sh" } end, "config_backup copies no file of a code extension")
	end)

	helpers.it("(backup-rules) names the switch that runs the person's code", function()
		local handle = assert(io.open(helpers.driver_root() .. "/../common/updater/data/defaults.json", "rb"))
		local rules = assert(Core.rules(Json.decode(handle:read("*a")), "linux"))
		handle:close()
		local Workflows = require("shortcuts.engine.workflows.store")
		helpers.assert_eq(rules.personal_code, { system = "linux",
			extensions = { windows = { ".ahk" }, macos = { ".lua" }, linux = { ".lua" } }, files = { Workflows.WORKFLOWS_FILE, Workflows.APPROVALS_FILE },
			settings_file = "config.toml",
			switches = { require("settings._generated.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED } })
	end)
end)

helpers.describe("configuration backup clock", function()
	local function created(iso, stamp)
		local w = World.world({ clock = function() return { stamp = stamp or World.STAMP, iso = iso } end })
		return w.owner.create("pre_install"), w
	end

	helpers.it("(backup-clock) accepts real UTC times only", function()
		for _, iso in ipairs({ "0001-01-01T00:00:00Z", "2026-01-31T23:59:60Z", "2024-02-29T12:00:00Z",
			"2000-02-29T00:00:00Z", "2026-03-31T00:00:00Z", "2026-04-30T00:00:00Z", "2026-05-31T00:00:00Z",
			"2026-06-30T00:00:00Z", "2026-07-31T00:00:00Z", "2026-08-31T00:00:00Z", "2026-09-30T00:00:00Z",
			"2026-10-31T00:00:00Z", "2026-11-30T00:00:00Z", "2026-12-31T00:00:00Z", "2026-02-28T00:00:00Z" }) do
			helpers.assert_true(created(iso) ~= nil, iso)
		end
		for _, iso in ipairs({ "0000-01-01T00:00:00Z", "2026-00-01T00:00:00Z", "2026-13-01T00:00:00Z",
			"2026-01-00T00:00:00Z", "2026-01-32T00:00:00Z", "2026-02-29T00:00:00Z", "2100-02-29T00:00:00Z",
			"2024-02-30T00:00:00Z", "2026-03-32T00:00:00Z", "2026-04-31T00:00:00Z", "2026-05-32T00:00:00Z",
			"2026-06-31T00:00:00Z", "2026-07-32T00:00:00Z", "2026-08-32T00:00:00Z", "2026-09-31T00:00:00Z",
			"2026-10-32T00:00:00Z", "2026-11-31T00:00:00Z", "2026-12-32T00:00:00Z", "2026-01-01T24:00:00Z",
			"2026-01-01T00:60:00Z", "2026-01-01T00:00:61Z", "2026-01-01 00:00:00Z" }) do
			local record, w = created(iso)
			helpers.assert_nil(record, iso)
			helpers.assert_true(w.said("error tag Configuration backup refused: the clock gave no usable time."), iso)
		end
	end)

	helpers.it("(backup-clock) refuses a clock without a whole stamp and time", function()
		for _, time in ipairs({ 7, { iso = World.ISO }, { stamp = 7, iso = World.ISO }, { stamp = "2026", iso = World.ISO },
			{ stamp = World.STAMP, iso = 7 } }) do
			local w = World.world({ clock = function() return time end })
			helpers.assert_eq({ w.owner.create("pre_install") }, { nil, "clock" })
		end
	end)
end)

helpers.describe("configuration backup construction", function()
	local function ports()
		local tree = World.tree()
		return { rules = assert(Core.rules(World.defaults(), "linux")), roots = { { id = "config", dir = "/cfg" } },
			io = tree.io, json = { encode = Json.encode, decode = Json.decode }, clock = function() end,
			logger = {} }
	end
	local function refuses(change, text)
		local options = ports()
		change(options)
		local ok, reason = pcall(Core.new, options)
		helpers.assert_eq(ok, false, text)
		helpers.assert_contains(reason, text)
	end

	helpers.it("(backup-ports) refuses a missing rule, root, port, codec, clock or logger", function()
		refuses(function(o) o.rules = nil end, "config_backup needs its rules")
		refuses(function(o) o.roots = nil end, "config_backup needs its roots")
		refuses(function(o) o.roots = {} end, "config_backup needs its roots")
		refuses(function(o) o.io = nil end, "config_backup needs its file ports")
		for _, name in ipairs({ "list", "read", "make_dir", "make_dir_exclusive", "create", "directory_status",
			"directory_identity", "replace", "remove" }) do
			refuses(function(o) o.io[name] = nil end, "config_backup needs its file ports")
		end
		refuses(function(o) o.json = nil end, "config_backup needs a JSON codec")
		refuses(function(o) o.json.encode = nil end, "config_backup needs a JSON codec")
		refuses(function(o) o.json.decode = nil end, "config_backup needs a JSON codec")
		refuses(function(o) o.clock = nil end, "config_backup needs a clock")
		refuses(function(o) o.logger = nil end, "config_backup needs a logger")
		refuses(function(o) o.roots[1].id = "A" end,
			"config_backup roots need distinct ids")
	end)

	helpers.it("(backup-roots) refuses a root that is not one absolute place or native port", function()
		local absolute = "config_backup roots are absolute folders or files, or named native ports"
		local function port() return { read = function() end, replace = function() end, remove = function() end } end
		for _, root in ipairs({ { id = "b", dir = "rel" }, { id = "b", file = "rel" }, { id = "b", dir = 7 },
			{ id = "b", port = { replace = port().replace, remove = port().remove }, name = "n" },
			{ id = "b", port = { read = port().read, remove = port().remove }, name = "n" },
			{ id = "b", port = { read = port().read, replace = port().replace }, name = "n" },
			{ id = "b", port = port() }, { id = "b", port = port(), name = "a/b" }, { id = "b", port = port(), name = ".." } }) do
			refuses(function(o) o.roots[2] = root end, absolute)
		end
		refuses(function(o) o.roots[1] = "x" end, "config_backup roots need distinct ids")
		refuses(function(o) o.roots[1].id = nil end, "config_backup roots need distinct ids")
		refuses(function(o) o.roots[2] = { id = "config", dir = "/b" } end, "config_backup roots need distinct ids")
		refuses(function(o) o.roots[1] = { id = "config", file = "/f" } end,
			"the first config_backup root is the configuration folder")
	end)

	helpers.it("(backup-ports) logs under its own name and keeps its folder inside the configuration", function()
		for given, folder in pairs({ ["/cfg//"] = "/cfg/backups", ["/"] = "/backups" }) do
			local options = ports()
			options.roots[1].dir = given
			helpers.assert_eq(Core.new(options).folder, folder)
		end
		local said
		local options = ports()
		options.logger = { start = function(tag) said = tag end, error = function() end }
		Core.new(options).create("pre_install")
		helpers.assert_eq(said, "config_backup")
	end)
end)

local function binding_ports(change)
	local tree = World.tree()
	local lines = {}
	local ports = { logger = { error = function(tag, message, ...) lines[#lines + 1] = tag .. " " .. string.format(message, ...) end },
		log = "tag", system = "linux", defaults = function() return World.defaults() end, json = Json,
		file_ports = function() return tree.io end, clock = function() end,
		default_roots = function() return { { id = "config", dir = "/cfg" } } end, overrides = function() end }
	if change then change(ports) end
	return ports, lines
end

helpers.describe("configuration backup binding", function()
	helpers.it("(config-cut) undoes a cut restore at the start, and builds nothing when there is none", function()
		local built, tree = 0, World.tree({ ["/cfg/a.toml"] = "new", ["/cfg/b.toml"] = "added" })
		local change = function(p)
			p.file_ports = function() return tree.io end
			p.clock = function() return { stamp = World.STAMP, iso = World.ISO } end
			p.default_roots = function() built = built + 1; return { { id = "config", dir = "/cfg" } } end
			for _, level in ipairs({ "start", "success", "info" }) do p.logger[level] = function() end end
		end
		local ports, lines = binding_ports(change)
		local binding = Binding.new(ports)
		local told, sent = {}, true
		local function notify(key) told[#told + 1] = key; return sent end
		helpers.assert_eq({ binding.recover("/cfg"), built }, { false, 0 })
		binding.tell_undone(notify)
		helpers.assert_eq(told, {}, "nothing was undone")
		tree.files["/cfg/a.toml"], tree.files["/cfg/b.toml"] = "old", nil
		local pre = assert(binding.owner().create("pre_restore", {}))
		tree.files["/cfg/a.toml"], tree.files["/cfg/b.toml"] = "new", "added"
		tree.files["/cfg/backups/cut.json"] = Json.encode({ schema_version = 1, pre = pre.id,
			added = { { root = "config", path = "b.toml" } } })
		helpers.assert_true(binding.recover("/cfg"), table.concat(lines, "\n"))
		helpers.assert_eq({ tree.files["/cfg/a.toml"], tree.files["/cfg/b.toml"], tree.files["/cfg/backups/cut.json"] }, { "old" })
		binding.tell_undone(notify)
		binding.tell_undone(notify)
		helpers.assert_eq({ told, lines }, { { "dialog.backup.restore_undone" }, {} }, "told once")
		tree.files["/cfg/backups/cut.json"] = Json.encode({ schema_version = 1, pre = pre.id, added = {} })
		sent = false
		helpers.assert_true(binding.recover("/cfg"))
		binding.tell_undone(notify)
		helpers.assert_eq(lines, { "tag The notice of an undone restore was not shown: refused." })
		ports.defaults = function() return nil, "unread" end
		helpers.assert_eq(Binding.new(ports).recover("/cfg"), false)
		helpers.assert_contains(lines[#lines], "A cut restore cannot be looked for: unread.")
	end)

	helpers.it("(backup-binding) refuses a missing port", function()
		local function refuses(change, text)
			local ok, reason = pcall(Binding.new, (binding_ports(change)))
			helpers.assert_eq(ok, false, text)
			helpers.assert_contains(reason, text)
		end
		for _, name in ipairs({ "logger", "log" }) do
			refuses(function(p) p[name] = nil end, "config_backup_binding needs a logger and a log tag")
		end
		for _, name in ipairs({ "defaults", "file_ports", "clock", "default_roots", "overrides" }) do
			refuses(function(p) p[name] = nil end, "config_backup_binding needs its ports")
		end
		refuses(function(p) p.json = nil end, "config_backup_binding needs a JSON codec")
		refuses(function(p) p.system = nil end, "config_backup_binding needs the name of its system")
		local ok = pcall(Binding.new, nil)
		helpers.assert_eq(ok, false)
	end)

	helpers.it("(backup-binding) says why there is no owner", function()
		for _, case in ipairs({
			{ function(p) p.defaults = function() return nil, "unreadable" end end, "unreadable",
				"tag Configuration backup unavailable: unreadable." },
			{ function(p) p.defaults = function() return {} end end, "updater defaults declare no config_backup block",
				"tag Configuration backup unavailable: updater defaults declare no config_backup block." },
			{ function(p) p.default_roots = function() return nil, "no store", "the store is gone" end end, "no store",
				"tag the store is gone" },
			{ function(p) p.default_roots = function() return nil, "no store" end end, "no store", "tag no store" },
		}) do
			local ports, lines = binding_ports(case[1])
			helpers.assert_eq({ Binding.new(ports).owner() }, { nil, case[2] })
			helpers.assert_eq(lines, { case[3] })
		end
		local ports = binding_ports()
		helpers.assert_eq(Binding.new(ports).owner().folder, "/cfg/backups")
		local over = binding_ports(function(p)
			p.default_roots = function() error("not asked") end
			p.overrides = function() return { roots = { { id = "config", dir = "/other" } } } end
		end)
		helpers.assert_eq(Binding.new(over).owner().folder, "/other/backups")
	end)
end)
