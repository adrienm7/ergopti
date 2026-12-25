--- tests/unit/platform/system/test_bytecode_compiler_script.lua

--- ==============================================================================
--- MODULE: The Installed Tree's Compiler Script
--- DESCRIPTION:
--- The script the installer runs is executed over real trees with the tree's
--- package owner scripted: which sources it hands over and with which digests,
--- that it uses the tree's own helpers, and that anything it cannot list or
--- compile ends it with one record and a failure status, never a package.
--- ==============================================================================

-- Only LuaJIT, which the driver runs on, has the native calls this file models.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local Shell = require("core.process.adapters.shell_runner")
local ffi = require("ffi")
local uv = require("luv")

local HELPER = "core.text.engine.utils_core"
local OWNER = "linux/core/lifecycle/engine/bytecode_package.lua"
-- The tree's owner: hands what it is asked to compile to the case.
local OWNER_SOURCE = 'return { PRIVATE_RUNTIME = "linux/runtime", compile = function(...) return compile(...) end }'
local EMPTY_DIGEST = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

--- Writes a file and the folders it needs.
local function write(path, content)
	for at in path:gmatch("()/") do
		if at > 1 then uv.fs_mkdir(path:sub(1, at - 1), 493) end
	end
	local file = assert(io.open(path, "wb"))
	file:write(content)
	file:close()
end

--- Runs a body over a tree holding its package owner and the given empty files.
--- @param files table Paths below the tree's root.
--- @param body function (root)
local function with_tree(files, body)
	-- A name a shell would split and unquote: the root is the user's.
	local base = assert(uv.fs_realpath(assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/bytecode-XXXXXX"))))
	local root = base .. "/it's a tree"
	write(root .. "/" .. OWNER, OWNER_SOURCE)
	write(root .. "/_shared/shared.lua", "")
	for _, file in ipairs(files) do write(root .. "/" .. file, "") end
	local ok, failure = xpcall(body, debug.traceback, root)
	os.execute(helpers.program("rm") .. " -rf " .. Shell.quote(base))
	if not ok then error(failure, 0) end
end

--- The FFI as a new process has it: a function is known once it is declared.
local function new_process_ffi(run)
	local declared = ""
	local native = setmetatable({}, { __index = function(_, name)
		assert(declared:find(name .. "(", 1, true), "undeclared symbol " .. name)
		if name == "free" then
			return function(memory) run.freed = run.freed + 1; ffi.C.free(memory) end
		end
		return ffi.C[name]
	end })
	return setmetatable({ C = native, cdef = function(text) declared = declared .. text; ffi.cdef(text) end }, { __index = ffi })
end

--- Runs the script as its own process would.
--- @param arguments table|nil Its command line.
--- @param doubles table|nil { compile = function(root, sources), popen = function(command) }
--- @return table run { status = its exit code or nil, errors, printed, root, sources, freed }
local function compile(arguments, doubles)
	doubles = doubles or {}
	local run = { errors = "", printed = "", freed = 0 }
	local ended = {}
	local environment = setmetatable({
		arg = arguments,
		print = function(line) run.printed = run.printed .. line .. "\n" end,
		os = setmetatable({ exit = function(status) run.status = status; error(ended, 0) end }, { __index = os }),
		io = setmetatable({ popen = doubles.popen, stderr = {
			write = function(_, text) run.errors = run.errors .. text end,
		} }, { __index = io }),
		loadfile = function(path)
			local chunk, reason = loadfile(path)
			if not chunk then return nil, reason end
			return setfenv(chunk, setmetatable({ compile = function(root, sources)
				run.root, run.sources = root, sources
				if doubles.compile then return doubles.compile(root, sources) end
				return true
			end }, { __index = _G }))
		end,
	}, { __index = function(_, name)
		-- The runner's own command line is not the script's.
		return name ~= "arg" and _G[name] or nil
	end })
	local script = setfenv(assert(loadfile(helpers.driver_module_path("install.compile_bytecode"))), environment)
	local path, helper, native = package.path, package.loaded[HELPER], package.loaded.ffi
	package.loaded.ffi = new_process_ffi(run)
	if doubles.own_helper then package.loaded[HELPER] = nil end
	local ok, failure = pcall(script)
	package.path, package.loaded[HELPER], package.loaded.ffi = path, helper, native
	if not ok and failure ~= ended then error(failure, 0) end
	return run
end

--- Checks a refusal: its one record, its status and that nothing was compiled.
local function assert_refused(run, record, promise)
	helpers.assert_eq({ run.status, run.errors, run.printed }, { 1, "[bytecode] code=" .. record .. "\n", "" }, promise)
end

--- The relative paths of what was compiled.
local function paths(run)
	local out = {}
	for index, source in ipairs(run.sources) do out[index] = source.relative end
	return out
end

helpers.describe("bytecode compiler: the sources it hands over", function()
	helpers.it("lists both trees' Lua sources in byte order, without tests and the private runtime", function()
		with_tree({ "linux/b.lua", "linux/B.lua", "linux/a b.lua", "linux/notes.txt", "linux/tests/unit/x.lua", "linux/runtime/share/y.lua",
			"linux/runtime_policy.lua", "_shared/tests/lua/z.lua", "_shared/tests/other.lua", "other/w.lua" }, function(root)
			local run = compile({ root })
			helpers.assert_nil(run.status, run.errors)
			helpers.assert_eq(paths(run), { "_shared/shared.lua", "_shared/tests/other.lua", "linux/B.lua", "linux/a b.lua", "linux/b.lua",
				OWNER, "linux/runtime_policy.lua" })
			helpers.assert_eq(run.sources[1].digest, EMPTY_DIGEST, "each with the digest of its bytes")
			helpers.assert_eq(run.root, root)
			helpers.assert_eq(run.printed, "[bytecode] code=published chunks=7 root=" .. root .. "\n")
			helpers.assert_eq(run.errors, "")
			helpers.assert_eq(run.freed, 1, "the resolved path is released")
		end)
	end)

	helpers.it("compiles under the physical path the daemon is launched through", function()
		with_tree({}, function(root)
			local link = root .. ".link"
			assert(uv.fs_symlink(root, link))
			helpers.assert_eq(compile({ link }).root, root)
		end)
	end)

	helpers.it("uses the helpers of the tree it compiles, wherever that tree keeps them", function()
		local helper = 'used = "%s"; return { shell_quote = require("core.process.adapters.shell_runner").quote }'
		for _, place in ipairs({ "linux/core/text/engine/utils_core.lua", "_shared/core/text/engine/utils_core.lua",
			"_shared/core/text/engine/utils_core/init.lua" }) do
			with_tree({}, function(root)
				write(root .. "/" .. place, helper:format(place))
				local saved = rawget(_G, "used")
				local run = compile({ root }, { own_helper = true })
				local used = rawget(_G, "used")
				rawset(_G, "used", saved)
				helpers.assert_eq(used, place)
				helpers.assert_nil(run.status)
			end)
		end
	end)
end)

helpers.describe("bytecode compiler: what it refuses", function()
	helpers.it("needs a tree that exists and owns a package module", function()
		for index, arguments in ipairs({ false, {}, { "" }, { 7 } }) do
			assert_refused(compile(arguments or nil), "usage", "command line " .. index)
		end
		assert_refused(compile({ "/nonexistent/tree" }), "root_unresolved")
		with_tree({}, function(root)
			assert(os.remove(root .. "/" .. OWNER))
			assert_refused(compile({ root }), "owner_missing")
		end)
	end)

	helpers.it("refuses a tree it cannot list whole", function()
		with_tree({}, function(root)
			assert(os.remove(root .. "/_shared/shared.lua"))
			assert(uv.fs_rmdir(root .. "/_shared"))
			local run = compile({ root })
			assert_refused(run, "listing_failed detail=1", "a tree with no shared half")
			helpers.assert_nil(run.sources)
		end)
		with_tree({ "linux/two\nlines.lua" }, function(root)
			local run = compile({ root })
			assert_refused(run, "listing_malformed", "a name the listing cannot carry")
			helpers.assert_nil(run.sources)
		end)
	end)

	helpers.it("trusts a listing only with its success status at the end", function()
		local line = EMPTY_DIGEST .. "  linux/a.lua"
		local cases = {
			{ {}, "listing_failed detail=nil", "no output" }, { { line }, "listing_failed detail=nil", "a pipe cut short" },
			{ { "#exit 0" }, "listing_failed detail=0", "no source" }, { { line, "#exit 1" }, "listing_failed detail=1", "a failed listing" },
			{ { line, "#exit 0", line }, "listing_malformed", "more after the status" },
			{ { "linux/a.lua", "#exit 0" }, "listing_malformed", "a source without its digest" },
		}
		with_tree({}, function(root)
			for _, case in ipairs(cases) do
				local closed, at = 0, 0
				local run = compile({ root }, { popen = function()
					return { lines = function() return function() at = at + 1; return case[1][at] end end,
						close = function() closed = closed + 1; return true end }
				end })
				assert_refused(run, case[2], case[3])
				helpers.assert_nil(run.sources, case[3])
				helpers.assert_eq(closed, 1, case[3] .. ": the pipe is closed")
			end
			assert_refused(compile({ root }, { popen = function() return nil, "no process" end }), "listing_failed", "no shell")
		end)
	end)

	helpers.it("reports the reason the package could not be compiled", function()
		with_tree({}, function(root)
			assert_refused(compile({ root }, { compile = function() return false, "linux/b.lua: unexpected symbol" end }),
				"compile_failed detail=linux/b.lua: unexpected symbol")
			assert_refused(compile({ root }, { compile = function() return false end }), "compile_failed")
		end)
	end)
end)
