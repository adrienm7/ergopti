--- tests/unit/ai/engine/ollama/install/test_install_resolver_outcomes.lua

--- ==============================================================================
--- MODULE: Per-User Ollama Install Resolver Outcomes
--- DESCRIPTION:
--- Damages one input of an admissible resolver at a time and checks the closed
--- reason, then what the preparation creates, refuses and lets the caller retry.
--- The driver's own defaults (release file, environment, folder names, private
--- group) run over doubles, so nothing real is read or created.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.install_resolver"
local HOME = "/home/test"
local SHARE = HOME .. "/.local/share"
local FOLDER = "product-fixture"
local SHA = string.rep("c", 64)
local PARENT = SHARE .. "/" .. FOLDER .. "/runtimes/ollama/1.2.3-linux-amd64-" .. SHA
local CREATED = { HOME .. "/.local", SHARE, SHARE .. "/" .. FOLDER, SHARE .. "/" .. FOLDER .. "/runtimes",
	SHARE .. "/" .. FOLDER .. "/runtimes/ollama", PARENT }
local APP_DIRS = { linux = { folder_name = FOLDER } }

local function pack(...) return { n = select("#", ...), ... } end

--- Runs a body over a private copy whose dependencies are replaced.
--- @param doubles table Module name to double; an absent luv raises on require.
--- @param body function Receives the resolver module.
local function with_module(doubles, body)
	local names = { "luv" }
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	local preload = package.preload.luv
	package.loaded.luv = nil
	package.preload.luv = function() error("no native binding") end
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE)) end)
	package.preload.luv = preload
	restore()
	if not ok then error(err, 0) end
end

local Resolver
with_module({}, function(module) Resolver = module end)

local function release()
	return { schema_version = 1, version = "1.2.3", assets = { ["linux-amd64"] = {
		filename = "ollama-linux-amd64.tar.zst", sha256 = SHA, bytes = 10, unpacked_bytes = 20 } } }
end

--- The machine of one user whose home folder is empty.
local function fixture()
	local f = { nodes = {}, created = {}, asked = {}, inode = 0, uid = 1000 }
	function f.node(path, uid, mode)
		f.inode = f.inode + 1
		f.nodes[path] = { type = "directory", uid = uid or 1000, gid = uid or 1000, mode = mode or 448, dev = 7, ino = f.inode }
		return f.nodes[path]
	end
	f.node("/", 0, 493); f.node("/home", 0, 493); f.node(HOME)
	f.native = {
		getuid = function() return f.uid end,
		os_uname = function() return { machine = "x86_64" } end,
		fs_lstat = function(path)
			local value = f.nodes[path]
			if value == nil then return nil, "missing", "ENOENT" end
			if type(value) ~= "table" then return value end
			local copy = {}
			for key, item in pairs(value) do copy[key] = item end
			return copy
		end,
		fs_access = function(path, mode) f.asked[#f.asked + 1] = { path, mode }; return true end,
		fs_mkdir = function(path, mode) f.created[#f.created + 1] = { path, mode }; f.node(path, 1000, mode); return true end,
	}
	f.options = { native = f.native, catalogue = release(), app_dirs = APP_DIRS, environment = { HOME = HOME },
		private_group = function() return false end }
	function f.new() return Resolver.new(f.options) end
	return f
end

local function consent(authorized) return { explicit_consent = true, authorized = authorized or function() return true end } end

--- Asserts that a damaged machine is refused with one closed reason.
local function refused(reason, damages)
	for label, damage in pairs(damages) do
		local f = fixture()
		damage(f)
		helpers.assert_eq(pack(f.new()), { n = 2, nil, reason }, label)
		helpers.assert_eq(f.created, {}, label)
	end
end

helpers.describe("Per-user Ollama install resolver outcomes", function()
	helpers.it("(install-resolver-outcomes) an admissible machine resolves the exact plan", function()
		local f = fixture()
		local plan = assert(f.new()).plan()
		helpers.assert_eq({ plan.parent, plan.uid, plan.asset.key, plan.asset.bytes }, { PARENT, 1000, "linux-amd64", 10 })
		helpers.assert_eq(f.asked, { { HOME, "WX" } }, "the deepest existing folder must be writable")
	end)

	helpers.it("(install-resolver-outcomes) a missing native call is refused", function()
		local damages = { number = function(f) f.options.native = 7 end, ["no luv"] = function(f) f.options.native = nil end,
			["private group"] = function(f) f.options.private_group = 7 end }
		for _, name in ipairs({ "getuid", "os_uname", "fs_lstat", "fs_access", "fs_mkdir" }) do
			damages[name] = function(f) f.native[name] = nil end
		end
		refused("native_install_resolver_unavailable", damages)
		helpers.assert_eq(pack(Resolver.new(7)), { n = 2, nil, "native_install_resolver_unavailable" })
	end)

	helpers.it("(install-resolver-outcomes) an impossible user identity is refused", function()
		refused("native_user_identity_unavailable", {
			raised = function(f) f.native.getuid = function() error(1000, 0) end end,
			text = function(f) f.uid = "1000" end, negative = function(f) f.uid = -1 end, fraction = function(f) f.uid = 0.5 end,
		})
	end)

	helpers.it("(install-resolver-outcomes) root and an odd user number install in their own home", function()
		for _, uid in ipairs({ 0, 1001 }) do
			local f = fixture()
			f.uid = uid
			f.nodes[HOME].uid = uid
			helpers.assert_eq(assert(f.new()).plan().uid, uid)
		end
	end)

	helpers.it("(install-resolver-outcomes) an unreadable or unsupported architecture is refused", function()
		refused("native_architecture_unavailable", {
			raised = function(f) f.native.os_uname = function() error({ machine = "x86_64" }) end end,
			number = function(f) f.native.os_uname = function() return 7 end end,
			machine = function(f) f.native.os_uname = function() return { machine = 7 } end end,
		})
		refused("ollama_architecture_unavailable", {
			riscv = function(f) f.native.os_uname = function() return { machine = "riscv64" } end end,
		})
	end)

	helpers.it("(install-resolver-outcomes) unusable releases, folders and names keep the policy's reason", function()
		refused("ollama_release_unreadable", { ["false"] = function(f) f.options.catalogue = false end,
			empty = function(f) f.options.catalogue = {} end })
		refused("user_directories_unreadable", { number = function(f) f.options.environment = 7 end })
		refused("user_home_unavailable", {
			empty = function(f) f.options.environment = {} end,
			inherited = function(f) f.options.environment = setmetatable({}, { __index = { HOME = HOME } }) end,
		})
		refused("application_directory_unreadable", { empty = function(f) f.options.app_dirs = {} end })
	end)

	helpers.it("(install-resolver-outcomes) an explicit data folder wins over the home folder", function()
		local f = fixture()
		f.node("/data")
		f.options.environment.XDG_DATA_HOME = "/data"
		helpers.assert_eq(assert(f.new()).plan().data_root, "/data")
	end)

	helpers.it("(install-resolver-outcomes) every unreadable ancestor is refused, never taken for absent", function()
		refused("native_install_stat_refused", {
			raised = function(f) f.native.fs_lstat = function() error("EIO") end end,
			denied = function(f) f.native.fs_lstat = function() return nil, "EACCES: denied", "EACCES" end end,
		})
		local damages = { number = function(f) f.nodes[HOME] = 7 end }
		for field, value in pairs({ type = "link", uid = "1000", gid = "1000", mode = "448", dev = "7", ino = "3" }) do
			damages[field] = function(f) f.nodes[HOME][field] = value end
		end
		refused("install_ancestor_not_directory", damages)
	end)
end)

helpers.describe("Per-user Ollama install resolver outcomes: missing folders", function()
	helpers.it("(install-resolver-outcomes) a folder under a missing one is a substitution", function()
		refused("install_ancestor_substituted", { child = function(f) f.node(SHARE) end })
	end)

	helpers.it("(install-resolver-outcomes) the data folder and all below it belong to the user", function()
		refused("install_parent_not_owned", {
			root = function(f) f.node(HOME .. "/.local"); f.node(SHARE, 0) end,
			below = function(f) f.node(HOME .. "/.local"); f.node(SHARE); f.node(SHARE .. "/" .. FOLDER, 0) end,
		})
		local f = fixture()
		f.node(HOME .. "/.local", 0, 493); f.node(SHARE)
		helpers.assert_true(f.new() ~= nil, "root may own a folder above the data folder")
	end)

	helpers.it("(install-resolver-outcomes) the deepest existing folder must be the user's and writable", function()
		refused("install_writable_anchor_not_owned", {
			["no home"] = function(f) f.nodes[HOME] = nil end, ["no root"] = function(f) f.nodes = {} end,
		})
		refused("install_writable_anchor_unavailable", {
			["false"] = function(f) f.native.fs_access = function() return false end end,
			one = function(f) f.native.fs_access = function() return 1 end end,
			raised = function(f) f.native.fs_access = function() error(true) end end,
			reason = function(f) f.native.fs_access = function() return true, "EACCES" end end,
		})
		local f = fixture()
		f.native.fs_access = function() return 0 end
		helpers.assert_true(f.new() ~= nil, "a zero status is an acknowledgment")
	end)

	helpers.it("(install-resolver-outcomes) a folder substituted during the resolution is refused", function()
		refused("install_ancestor_substituted", {
			access = function(f) f.native.fs_access = function() f.nodes[HOME].ino = 99; return true end end,
		})
	end)

	helpers.it("(install-resolver-outcomes) a private group is asked once and must answer true", function()
		local f = fixture()
		local asked = {}
		f.node(HOME .. "/.local", 1000, 509); f.node(SHARE, 1000, 509)
		f.options.private_group = function(gid) asked[#asked + 1] = gid; return true end
		helpers.assert_true(f.new() ~= nil)
		helpers.assert_eq(asked, { 1000 })
		local group = function(answer) return function(m) m.nodes[HOME].mode = 509; m.options.private_group = answer end end
		refused("install_ancestor_writable_by_others", {
			truthy = group(function() return 1 end), raised = group(function() error(true) end),
			["no gid"] = function(m) group(function() return true end)(m); m.nodes[HOME].gid = nil end,
			world = function(m) group(function() return true end)(m); m.nodes[HOME].mode = 448 + 2 end,
		})
	end)

	helpers.it("(install-resolver-outcomes) read and execute bits of others are no write access", function()
		for _, bits in ipairs({ 1, 4, 5, 8, 32, 45 }) do
			local f = fixture()
			f.nodes[HOME].mode = 448 + bits
			helpers.assert_true(f.new() ~= nil, tostring(bits))
		end
	end)
end)

helpers.describe("Per-user Ollama install resolver outcomes: identity changes", function()
	helpers.it("(install-resolver-outcomes) each changed identity withdraws the resolver", function()
		for label, damage in pairs({
			uid = function(f) f.nodes[HOME].uid = 0 end, gid = function(f) f.nodes[HOME].gid = 5 end,
			mode = function(f) f.nodes[HOME].mode = 449 end, dev = function(f) f.nodes[HOME].dev = 8 end,
			ino = function(f) f.nodes[HOME].ino = 99 end, gone = function(f) f.nodes[HOME] = nil end,
			["a new folder"] = function(f) f.node(HOME .. "/.local") end,
			["an unreadable absence"] = function(f)
				local lstat = f.native.fs_lstat
				f.native.fs_lstat = function(path) if f.nodes[path] then return lstat(path) end return nil, "denied", "EACCES" end
			end,
		}) do
			local f = fixture()
			local resolver = assert(f.new())
			helpers.assert_eq(pack(resolver.current()), { n = 1, true }, label)
			damage(f)
			helpers.assert_eq(pack(resolver.current()), { n = 2, false, "install_ancestor_substituted" }, label)
		end
		for label, getuid in pairs({ other = function() return 1001 end, raised = function() error(1000, 0) end }) do
			local f = fixture()
			local resolver = assert(f.new())
			f.native.getuid = getuid
			helpers.assert_eq(pack(resolver.current()), { n = 2, false, "native_user_identity_changed" }, label)
		end
	end)

	helpers.it("(install-resolver-outcomes) the preparation creates each missing folder in order, once", function()
		local f = fixture()
		local resolver = assert(f.new())
		helpers.assert_eq(pack(resolver.prepare(consent())), { n = 1, true })
		local expected = {}
		for index, path in ipairs(CREATED) do expected[index] = { path, 448 } end
		helpers.assert_eq(f.created, expected)
		helpers.assert_eq(f.asked[2], { PARENT, "WX" })
		helpers.assert_eq((resolver.current()), true, "the created folders are the captured ones")
		helpers.assert_eq(pack(resolver.prepare(consent())), { n = 2, false, "install_resolver_already_prepared" })
		f.nodes[PARENT].ino = 99
		helpers.assert_eq(resolver.current(), false, "a created folder is fenced too")
	end)

	helpers.it("(install-resolver-outcomes) without literal consent nothing is created, and consent may follow", function()
		local f = fixture()
		local resolver = assert(f.new())
		for _, admission in pairs({ 7, { explicit_consent = 1, authorized = function() return true end }, { explicit_consent = true, authorized = true } }) do
			helpers.assert_eq(pack(resolver.prepare(admission)), { n = 2, false, "install_consent_unavailable" })
		end
		helpers.assert_eq(f.created, {})
		helpers.assert_eq(resolver.prepare(consent()), true)
	end)

	helpers.it("(install-resolver-outcomes) a withdrawn source is refused and may be retried", function()
		local f = fixture()
		local resolver = assert(f.new())
		for _, authorized in ipairs({ function() error(true) end, function() return 1 end }) do
			helpers.assert_eq(pack(resolver.prepare(consent(authorized))), { n = 2, false, "install_source_or_parent_stale" })
		end
		helpers.assert_eq(f.created, {})
		helpers.assert_eq(resolver.prepare(consent()), true, "a refusal does not hold the resolver")
	end)

	helpers.it("(install-resolver-outcomes) a refused or raised creation is refused", function()
		for label, mkdir in pairs({
			refused = function() return nil, "EACCES" end, one = function() return 1 end, raised = function() error(true) end,
			reason = function() return true, "EACCES" end,
		}) do
			local f = fixture()
			local resolver = assert(f.new())
			f.native.fs_mkdir = mkdir
			helpers.assert_eq(pack(resolver.prepare(consent())), { n = 2, false, "install_parent_create_refused" }, label)
		end
	end)
end)

helpers.describe("Per-user Ollama install resolver outcomes: created folders", function()
	helpers.it("(install-resolver-outcomes) a created folder must be the user's own private one", function()
		for label, make in pairs({
			absent = function() end,
			foreign = function(f, path) f.node(path, 0) end,
			group = function(f, path) f.node(path, 1000, 448 + 16) end,
			world = function(f, path) f.node(path, 1000, 448 + 2) end,
		}) do
			local f = fixture()
			f.options.private_group = function() return true end
			local resolver = assert(f.new())
			f.native.fs_mkdir = function(path) f.created[#f.created + 1] = path; make(f, path); return true end
			helpers.assert_eq(pack(resolver.prepare(consent())), { n = 2, false, "install_created_parent_not_owned" }, label)
			helpers.assert_eq(#f.created, 1, label)
		end
	end)

	helpers.it("(install-resolver-outcomes) the finished folder is admitted last", function()
		for label, damage in pairs({
			source = function(_, state) state.withdrawn = true end,
			access = function(f) f.native.fs_access = function() return false end end,
			substituted = function(f) f.native.fs_access = function() f.nodes[HOME].ino = 99; return true end end,
		}) do
			local f, state = fixture(), {}
			local resolver = assert(f.new())
			local mkdir = f.native.fs_mkdir
			f.native.fs_mkdir = function(path, mode)
				local made = mkdir(path, mode)
				if path == PARENT then damage(f, state) end
				return made
			end
			helpers.assert_eq(pack(resolver.prepare(consent(function() return not state.withdrawn end))),
				{ n = 2, false, "install_parent_admission_refused" }, label)
			helpers.assert_eq(#f.created, #CREATED, label)
		end
	end)

	helpers.it("(install-resolver-outcomes) the driver's own binding, names and private group are the defaults", function()
		local f = fixture()
		f.nodes[HOME].mode = 509
		local private = { answer = true }
		local getenv = os.getenv
		local ok, err = pcall(with_module, { luv = f.native, ["core.fs._generated.app_dirs"] = APP_DIRS,
			["core.fs.engine.user_private_group"] = { is_current_user_private = function(gid) return private.answer and gid == 1000 end } },
			function(Defaults)
				local environment = { HOME = HOME }
				os.getenv = function(name) return environment[name] end
				helpers.assert_eq(assert(Defaults.new({ catalogue = release() })).plan().parent, PARENT)
				private.answer = false
				helpers.assert_eq(pack(Defaults.new({ catalogue = release() })), { n = 2, nil, "install_ancestor_writable_by_others" })
				private.answer = true
				environment.XDG_DATA_HOME = "relative"
				helpers.assert_eq(pack(Defaults.new({ catalogue = release() })), { n = 2, nil, "xdg_data_home_invalid" })
				os.getenv = function() error(HOME, 0) end
				helpers.assert_eq(pack(Defaults.new({ catalogue = release() })), { n = 2, nil, "user_directories_unreadable" })
			end)
		os.getenv = getenv
		if not ok then error(err, 0) end
	end)

	helpers.it("(install-resolver-outcomes) unloadable folder names are refused", function()
		local restore, preload = helpers.keep_loaded({ "core.fs._generated.app_dirs" }), package.preload["core.fs._generated.app_dirs"]
		package.loaded["core.fs._generated.app_dirs"] = nil
		package.preload["core.fs._generated.app_dirs"] = function() error("broken install") end
		local f = fixture()
		f.options.app_dirs = nil
		local got = pack(f.new())
		package.preload["core.fs._generated.app_dirs"] = preload
		restore()
		helpers.assert_eq(got, { n = 2, nil, "application_directory_unreadable" })
	end)
end)

helpers.describe("Per-user Ollama install resolver outcomes: packaged release", function()
	helpers.it("(install-resolver-outcomes) the packaged release is read through its classified reader", function()
		local path, text, status = "/shared/release.json", nil, "ok"
		local asked = {}
		local good = '{"schema_version":1,"version":"1.2.3","assets":{"linux-amd64":{"filename":"ollama-linux-amd64.tar.zst","sha256":"'
			.. SHA .. '","bytes":10,"unpacked_bytes":20}}}'
		with_module({
			["core.fs.engine.paths"] = { shared = function(relative) asked[#asked + 1] = relative; return path end },
			["core.text.engine.toml_codec.writer"] = { read_classified = function(from) asked[#asked + 1] = from; return text, status end },
		}, function(Defaults)
			local function new(machine)
				local f = fixture()
				f.options.catalogue = nil
				if machine then f.native.os_uname = function() return { machine = machine } end end
				return pack(Defaults.new(f.options))
			end
			text = good
			helpers.assert_eq(new()[1].plan().parent, PARENT)
			helpers.assert_eq(asked, { "ai/data/ollama_release.json", path })
			local unreadable = { n = 2, nil, "ollama_release_unreadable" }
			-- A broken install is told as such even on an unsupported machine.
			status = "too_large"
			helpers.assert_eq(new(), unreadable, "a refused read is not used")
			helpers.assert_eq(new("riscv64"), unreadable, "a refused read on an unsupported machine")
			status = "ok"
			for _, broken in ipairs({ 7, "[]", "[1]", "7", "not json", "" }) do
				text = broken
				helpers.assert_eq(new(), unreadable, tostring(broken))
				helpers.assert_eq(new("riscv64"), unreadable, tostring(broken) .. " on an unsupported machine")
			end
			text, path = good, nil
			helpers.assert_eq(new(), unreadable, "no packaged file")
			helpers.assert_eq(new("riscv64"), unreadable, "no packaged file on an unsupported machine")
		end)
		with_module({ ["core.fs.engine.paths"] = { shared = function() error(release()) end } }, function(Defaults)
			local f = fixture()
			f.options.catalogue = nil
			helpers.assert_eq(pack(Defaults.new(f.options)), { n = 2, nil, "ollama_release_unreadable" }, "a raised reader")
		end)
	end)
end)
