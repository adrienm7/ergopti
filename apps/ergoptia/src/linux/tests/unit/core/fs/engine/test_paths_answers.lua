--- tests/unit/core/fs/engine/test_paths_answers.lua

--- ==============================================================================
--- MODULE: Path Resolver Answers
--- DESCRIPTION:
--- Every data file the driver reads hangs from these answers: the working
--- directory whatever the runtime offers to ask it, the driver's own root, a
--- path in the shared tree, and the extension folders in their precedence. The
--- two shipped layouts are proven by tests/unit/settings/test_paths_shared_root_layouts.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local real_ffi = require("ffi")
local MODULE = "core.fs.engine.paths"
local Paths = require(MODULE)

--- Runs a body with some loaded modules and native functions replaced.
--- @param modules table Module name -> double, or false to make its require raise.
--- @param popen function|nil Replaces io.popen.
--- @param body function
--- @return any What the body returned.
local function with_doubles(modules, popen, body)
	local saved, original_popen = {}, io.popen
	for name, value in pairs(modules) do
		saved[name] = { loaded = package.loaded[name], preload = package.preload[name] }
		package.loaded[name] = value or nil
		if value == false then package.preload[name] = function() error("absent in this fixture") end end
	end
	io.popen = popen or original_popen
	local ok, result = pcall(body)
	io.popen = original_popen
	for name, entry in pairs(saved) do package.loaded[name], package.preload[name] = entry.loaded, entry.preload end
	if not ok then error(result, 0) end
	return result
end

--- An io.popen that no case may reach.
local function no_popen() error("a child was started for a native answer") end

--- A popen double answering one command.
--- @param output string|nil What read gives.
--- @param ... any What close returns.
--- @return function
local function popen_answering(output, ...)
	local receipt = { n = select("#", ...), ... }
	return function()
		return { read = function() return output end, close = function() return unpack(receipt, 1, receipt.n) end }
	end
end

helpers.describe("paths: the working directory", function()
	helpers.it("comes from libuv without starting a child", function()
		helpers.assert_eq(with_doubles({ ffi = false }, no_popen, Paths.current_directory), uv.cwd())
	end)

	helpers.it("comes from the C library when libuv cannot tell", function()
		for name, luv in pairs({ absent = false, partial = {}, raising = { cwd = function() error("refused") end },
			empty = { cwd = function() return "" end }, wrong = { cwd = function() return nil, "ENOENT" end } }) do
			helpers.assert_eq(with_doubles({ luv = luv }, no_popen, Paths.current_directory), uv.cwd(), name)
		end
	end)

	helpers.it("never lets the C library write past its buffer", function()
		local ffi = setmetatable({ C = { getcwd = function(buffer, size)
			helpers.assert_true(size <= real_ffi.sizeof(buffer))
			real_ffi.copy(buffer, "/from/libc")
			return buffer
		end } }, { __index = real_ffi })
		helpers.assert_eq(with_doubles({ luv = {}, ffi = ffi }, no_popen, Paths.current_directory), "/from/libc")
	end)

	helpers.it("comes from pwd when neither native call answers", function()
		local refused = setmetatable({ C = { getcwd = function() return nil end } }, { __index = real_ffi })
		local raising = setmetatable({ C = { getcwd = function() error("missing symbol") end } }, { __index = real_ffi })
		for name, ffi in pairs({ absent = false, refused = refused, raising = raising }) do
			helpers.assert_eq(with_doubles({ luv = false, ffi = ffi }, nil, Paths.current_directory), uv.cwd(), name)
		end
	end)

	helpers.it("believes pwd only on a clean exit", function()
		for _, case in ipairs({
			{ "/ok", true }, { "/ok", true, "exit", 0 }, { "/ok", true, "exit" }, { "/ok", 0 },
			{ nil, true, "exit", 1 }, { nil, true, "signal", 0 }, { nil, nil, "exit", 0 }, { nil, 256 }, { nil, false },
		}) do
			local answer = with_doubles({ luv = false, ffi = false },
				popen_answering("/ok\n", case[2], case[3], case[4]), Paths.current_directory)
			helpers.assert_eq(answer, case[1])
		end
	end)

	helpers.it("answers nothing when pwd prints nothing or cannot start", function()
		for _, popen in ipairs({ popen_answering("\n", true), popen_answering(nil, true), function() return nil end,
			function() error("refused") end }) do
			helpers.assert_nil(with_doubles({ luv = false, ffi = false }, popen, Paths.current_directory))
		end
	end)

	helpers.it("removes only the line end pwd adds", function()
		helpers.assert_eq(with_doubles({ luv = false, ffi = false }, popen_answering("/a \n\n", true), Paths.current_directory), "/a \n")
	end)
end)

helpers.describe("paths: the driver's own root", function()
	--- Loads the resolver's own code under another source name.
	--- @param source string Chunk name.
	--- @return table
	local function loaded_as(source)
		return assert(loadstring(assert(helpers.read_module_source(MODULE)), source))()
	end

	helpers.it("is the folder that holds core/fs/engine/paths.lua", function()
		helpers.assert_eq(loaded_as("@/opt/x/linux/core/fs/engine/paths.lua").driver_root(), "/opt/x/linux")
		helpers.assert_eq(loaded_as("/opt/x/linux/core/fs/engine/paths.lua").driver_root(), "/opt/x/linux")
	end)

	helpers.it("is the working directory for code loaded under another name", function()
		helpers.assert_eq(loaded_as("@paths.lua").driver_root(), uv.cwd())
	end)

	helpers.it("refuses a path that is not text", function()
		local ok, err = pcall(Paths.normalize_native_separators, 12)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "must be a string")
	end)
end)

helpers.describe("paths: the shared tree", function()
	helpers.it("probes beside a root, then inside it, with the caller's own predicate", function()
		local probed = {}
		local function probe(path)
			probed[#probed + 1] = path
			return path:sub(1, 9) == "/d/_share"
		end
		helpers.assert_eq(Paths.shared_root_from("/d", probe), "/d/_shared")
		helpers.assert_eq(#probed, 2)
		helpers.assert_eq(probed[1]:sub(1, 14), "/d/../_shared/")
	end)

	helpers.it("probes the real files when it is given no usable predicate", function()
		local root = Paths.driver_root()
		for _, probe in ipairs({ false, "probe" }) do
			helpers.assert_eq(Paths.shared_root_from(root, probe), Paths.shared_root())
			helpers.assert_nil(Paths.shared_root_from("/nonexistent/ergopti", probe))
		end
	end)

	helpers.it("resolves nothing for a missing root", function()
		local probes = 0
		for _, root in ipairs({ "", 12, false }) do
			helpers.assert_nil(Paths.shared_root_from(root, function() probes = probes + 1; return true end))
		end
		helpers.assert_eq(probes, 0)
	end)

	helpers.it("composes a path inside the tree, or the tree itself", function()
		local root = Paths.shared_root()
		helpers.assert_eq(Paths.shared("a/b"), root .. "/a/b")
		helpers.assert_eq(Paths.shared("/a/b"), root .. "/a/b")
		helpers.assert_eq(Paths.shared(""), root)
		helpers.assert_eq(Paths.shared(nil), root)
		helpers.assert_eq(Paths.shared(12), root)
	end)
end)

helpers.describe("paths: the extension folders", function()
	--- A fresh resolver with its collaborators replaced.
	--- @param installed function The layouts record's own answer.
	--- @param body function Receives the resolver and the reported errors.
	local function with_registry(installed, body)
		local errors = {}
		local logger = setmetatable({ error = function(_, format, ...) errors[#errors + 1] = format:format(...) end },
			{ __index = require("core.logger.engine.shim") })
		with_doubles({
			["core.logger.engine.shim"] = logger,
			["layouts.engine.registry.registry"] = { extension_roots = installed,
				shipped_extension_root = function() return "/shipped" end },
			["settings.engine.paths"] = { get_config_dir = function() return "/config" end },
		}, nil, function() body(helpers.fresh_module(MODULE), errors) end)
	end

	helpers.it("come bundled first, then installed, shipped, and the user's last", function()
		with_registry(function() return { "/layout/a", "/layout/b" } end, function(Fresh, errors)
			helpers.assert_eq(Fresh.extension_roots(), { Fresh.shared_root() .. "/../extensions", "/layout/a", "/layout/b",
				"/shipped", "/config/extensions" })
			helpers.assert_eq(errors, {})
		end)
	end)

	helpers.it("still load without an unreadable layouts record, reported once per reason", function()
		local reason = "record cut short"
		with_registry(function() error(reason, 0) end, function(Fresh, errors)
			local expected = { Fresh.shared_root() .. "/../extensions", "/shipped", "/config/extensions" }
			helpers.assert_eq(Fresh.extension_roots(), expected)
			helpers.assert_eq(Fresh.extension_roots(), expected)
			helpers.assert_eq(#errors, 1, "every hotstring reload asks again")
			helpers.assert_contains(errors[1], reason)
			reason = "written by another build"
			Fresh.extension_roots()
			helpers.assert_eq(#errors, 2)
		end)
	end)

	helpers.it("keep the user's packs when the shared tree is missing", function()
		with_registry(function() return {} end, function()
			local Lost = assert(loadstring(assert(helpers.read_module_source(MODULE)), "@/nonexistent/linux/core/fs/engine/paths.lua"))()
			helpers.assert_eq(Lost.extension_roots(), { "/shipped", "/config/extensions" })
			helpers.assert_nil(Lost.shared("a"))
		end)
	end)
end)
