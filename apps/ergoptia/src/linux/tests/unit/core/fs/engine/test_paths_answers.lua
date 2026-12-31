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
-- The native half exists under LuaJIT alone; plain Lua only has to load this file.
if not pcall(require, "ffi") then return end
local Native = require("tests.support.core.fs.native_doubles")
local uv = require("luv")
local real_ffi = require("ffi")
local MODULE = "core.fs.engine.paths"
local Paths = require(MODULE)
local CommonFolder = require("core.fs.engine.common_folder")

--- Runs a body with some loaded modules and io.popen replaced.
--- @param modules table See Native.with.
--- @param popen function|nil Replaces io.popen.
--- @param body function
--- @return any What the body returned.
local function with_doubles(modules, popen, body)
	return Native.with(modules, function() return Native.with({ popen = popen }, body) end)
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

	helpers.it("anchors a relative path to the working directory, and leaves an absolute one alone", function()
		for _, case in ipairs({
			{ "/a/b", "linux", "/a/b/linux" }, { "/a/b", "./linux/x", "/a/b/linux/x" }, { "/a/b", ".", "/a/b" }, { "/", ".", "/" },
			{ "/", "./x", "/x" }, { "/a/b//", ".x", "/a/b/.x" }, { "/a/b", "/opt/x", "/opt/x" }, { "/a/b", "C:/x", "C:/x" },
			{ "/a/b", "x/C:/y", "/a/b/x/C:/y" },
		}) do
			local answer = with_doubles({ luv = { cwd = function() return case[1] end } }, no_popen, function()
				return Paths._absolute_for_test(case[2])
			end)
			helpers.assert_eq(answer, case[3])
		end
	end)

	helpers.it("stays relative when the working directory cannot be asked", function()
		helpers.assert_eq(with_doubles({ luv = false, ffi = false }, function() return nil end, function()
			return Paths._absolute_for_test("linux")
		end), "linux")
	end)

	helpers.it("reads a backslash as a separator on a Windows host alone", function()
		local config = package.config
		helpers.assert_eq({ Paths.normalize_native_separators("a\\b/c") }, { "a\\b/c" })
		package.config = "\\" .. config:sub(2)
		local ok, answer = pcall(function() return { Paths.normalize_native_separators("a\\b\\c") } end)
		package.config = config
		helpers.assert_eq({ ok, answer }, { true, { "a/b/c" } })
		package.config = "\\" .. config:sub(2)
		ok, answer = pcall(function() return loaded_as("@C:\\x\\linux\\core\\fs\\engine\\paths.lua").driver_root() end)
		package.config = config
		helpers.assert_eq({ ok, answer }, { true, "C:/x/linux" })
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
			return path:sub(1, 5) ~= "/d/.."
		end
		helpers.assert_eq(Paths.shared_root_from("/d", probe), "/d/" .. CommonFolder.PACKAGE)
		local places = CommonFolder.candidates("/d")
		helpers.assert_eq(#probed, #places)
		for index, place in ipairs(places) do
			helpers.assert_eq(probed[index]:sub(1, #place + 1), place .. "/")
		end
	end)

	helpers.it("probes the real files when it is given no usable predicate", function()
		local root = Paths.driver_root()
		for _, probe in ipairs({ false, "probe" }) do
			helpers.assert_eq(Paths.shared_root_from(root, probe), Paths.shared_root())
			helpers.assert_nil(Paths.shared_root_from("/nonexistent/ergopti", probe))
		end
	end)

	helpers.it("believes a real probe only once its file closed", function()
		local Reader = require("core.fs.engine.regular_file_reader")
		local original, closes = Reader.open_source, 0
		local places = CommonFolder.candidates("/d")
		for _, case in ipairs({ { function() return true end, places[1], 1 }, { function() return nil, "EIO" end, nil, #places },
			{ function() return 1 end, nil, #places }, { function() error("raised") end, nil, #places } }) do
			closes = 0
			Reader.open_source = function() return { close = function() closes = closes + 1; return case[1]() end } end
			local ok, root = pcall(Paths.shared_root_from, "/d")
			Reader.open_source = original
			helpers.assert_eq({ ok, root, closes }, { true, case[2], case[3] })
		end
	end)

	helpers.it("is looked for once beside a root when both layouts share one folder name", function()
		local renamed = helpers.fresh_module("core.fs.engine.common_folder")
		renamed.PACKAGE = renamed.CHECKOUT
		helpers.assert_eq(renamed.candidates("/d"), { "/d/../" .. renamed.CHECKOUT, "/d/" .. renamed.CHECKOUT })
	end)
end)

helpers.describe("paths: the shared tree of this driver", function()
	helpers.it("is looked for once when found, and named in both places when it is not", function()
		local Reader = require("core.fs.engine.regular_file_reader")
		local original, probes, errors = Reader.open_source, 0, {}
		Reader.open_source = function(path) probes = probes + 1; return original(path) end
		local logger = setmetatable({ error = function(tag, format, ...) errors[#errors + 1] = { tag, format:format(...) } end },
			{ __index = require("core.logger.engine.shim") })
		local ok, err = pcall(with_doubles, { ["core.logger.engine.shim"] = logger }, nil, function()
			local Fresh = helpers.fresh_module(MODULE)
			local first = Fresh.shared_root()
			helpers.assert_eq(first, Fresh.driver_root() .. "/../common")
			helpers.assert_eq(Fresh.shared_root(), first)
			helpers.assert_eq({ probes, #errors }, { 1, 0 })
			local Lost = assert(loadstring(assert(helpers.read_module_source(MODULE)), "@/nonexistent/linux/core/fs/engine/paths.lua"))()
			helpers.assert_nil(Lost.shared_root())
		end)
		Reader.open_source = original
		if not ok then error(err, 0) end
		helpers.assert_eq({ #errors, errors[1][1] }, { 1, "paths" })
		for _, place in ipairs(CommonFolder.candidates("/nonexistent/linux")) do helpers.assert_contains(errors[1][2], place) end
		helpers.assert_contains(errors[1][2], "core/i18n/data/locales/en.json")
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
