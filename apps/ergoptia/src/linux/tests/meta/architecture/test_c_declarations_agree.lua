--- tests/meta/architecture/test_c_declarations_agree.lua

--- ==============================================================================
--- MODULE: One Signature per C Function
--- DESCRIPTION:
--- LuaJIT keeps the first declaration of a C name for the whole process, without a
--- word about a later one. When two modules declare it differently, whichever
--- loads first decides for the other: opening the instance lock failed with
--- « wrong number of arguments » after a reader had declared open() without its
--- third argument, and a private group read as shared once the account name had
--- been looked up. The modules must agree, or take a name of their own (`__asm__("getpwuid")`).
---
--- open() takes its mode as a variadic argument, and LuaJIT passes a plain Lua
--- number there as a double: the created file gets the bits an integer register
--- happened to hold. Every mode is therefore an ffi integer.
---
--- Only the C library is shared that way: each ffi.load() handle binds its own.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Far below the driver's own count: a walk that found nothing must not pass.
local MIN_FUNCTIONS = 30
-- The words a parameter's type is made of; the last other word is its name.
local TYPE_WORDS = {}
for word in ("void char short int long float double signed unsigned const struct"):gmatch("%a+") do TYPE_WORDS[word] = true end

--- A parameter without its name: `const char *path` and `const char *` are one type.
local function parameter_type(text)
	local words, pointers = {}, {}
	for token in text:gsub("%b[]", "*"):gmatch("[%w_%.]+") do words[#words + 1] = token end
	for star in text:gsub("%b[]", "*"):gmatch("%*") do pointers[#pointers + 1] = star end
	local last = words[#words]
	-- `struct pollfd` and a lone `size_t` name a type, not a parameter.
	if #words > 1 and not TYPE_WORDS[last] and words[#words - 1] ~= "struct" then words[#words] = nil end
	return table.concat(words, " ") .. table.concat(pointers)
end

--- Reads the C functions a Lua source declares.
--- @param source string
--- @return table declared { [name] = { [signature] = true } }
local function declarations(source)
	local declared = {}
	-- A name of the module's own is still one name for the whole process.
	source = source:gsub("%s*__asm__%s*%b()", "")
	for head, name, parameters in source:gmatch("([%w_][%w_ ]*[ %*]+)([%w_]+)%(([^()]*)%)%s*;") do
		local types = {}
		for parameter in (parameters .. ","):gmatch("(.-),") do types[#types + 1] = parameter_type(parameter) end
		declared[name] = declared[name] or {}
		declared[name][head:gsub("%s+", "") .. "(" .. table.concat(types, ", ") .. ")"] = true
	end
	return declared
end

--- Names the C library functions declared with more than one signature.
--- @param sources table { [path] = source }
--- @return string[] conflicts, integer functions How many functions were compared.
local function conflicts_of(sources)
	local called, by_name = {}, {}
	for path, source in pairs(sources) do
		for name in source:gmatch("%f[%w_]C%.([%a_][%w_]*)") do called[name] = true end
		if source:find("cdef", 1, true) then
			for name, signatures in pairs(declarations(source)) do
				by_name[name] = by_name[name] or {}
				for signature in pairs(signatures) do
					by_name[name][signature] = by_name[name][signature] or path
				end
			end
		end
	end
	local conflicts, functions = {}, 0
	for name, signatures in pairs(by_name) do
		if called[name] then
			functions = functions + 1
			local rows = {}
			for signature, path in pairs(signatures) do rows[#rows + 1] = signature .. " in " .. path end
			table.sort(rows)
			if #rows > 1 then conflicts[#conflicts + 1] = name .. ": " .. table.concat(rows, " | ") end
		end
	end
	table.sort(conflicts)
	return conflicts, functions
end

--- Names the calls of open() whose mode is a plain Lua number.
--- @param sources table { [path] = source }
--- @return string[] untyped, integer modes How many calls pass a mode.
local function untyped_modes_of(sources)
	local untyped, modes = {}, 0
	for path, source in pairs(sources) do
		for call in source:gmatch("C%.open(%b())") do
			-- Nested calls hold commas of their own.
			local arguments, count = {}, 1
			for argument in (call:sub(2, -2):gsub("%b()", "()") .. ","):gmatch("(.-),") do
				arguments[count], count = argument, count + 1
			end
			if arguments[3] then
				modes = modes + 1
				if not arguments[3]:match("^%s*ffi%.new%(%)$") and not arguments[3]:match("^%s*ffi%.cast%(%)$") then
					untyped[#untyped + 1] = path .. ": open" .. call
				end
			end
		end
	end
	table.sort(untyped)
	return untyped, modes
end

--- Reads every Lua source of the driver, its tests left out.
--- @return table sources { [path] = source }
local function driver_sources()
	local root = helpers.driver_root():gsub("/$", "")
	local listing = assert(io.popen("find '" .. root .. "' -name '*.lua' -not -path '*/tests/*'"))
	local sources = {}
	for path in listing:lines() do
		local handle = assert(io.open(path, "rb"))
		sources[path:sub(#root + 2)] = handle:read("*a")
		handle:close()
	end
	listing:close()
	return sources
end

helpers.describe("C declarations of the Linux driver", function()
	helpers.it("(c-declarations-agree) the comparison sees a different signature, not a different spelling", function()
		local use = 'ffi.C.open("/dev/null", 0)'
		local function pair(first, second)
			return (conflicts_of({ a = "ffi.cdef[[" .. first .. "]] " .. use, b = "ffi.cdef[[" .. second .. "]]" }))
		end
		helpers.assert_eq(#pair("int open(const char *path, int flags, ...);", "int open(const char *, int, ...);"), 0)
		helpers.assert_eq(#pair("int open(const char *path, int flags, ...);", "int open(const char *path, int flags);"), 1)
		helpers.assert_eq(#pair("struct a *open(int uid);", "struct b *open(int uid);"), 1)
		helpers.assert_eq(#pair("struct a *open(int uid);", 'struct b *own_open(int uid) __asm__("open");'), 0)
		helpers.assert_eq(#pair('int open(int fd) __asm__("open64");', 'int open(int fd, ...) __asm__("open64");'), 1, "an alias is compared too")
	end)

	helpers.it("(c-declarations-agree) every module declares a C library function the same way", function()
		local conflicts, functions = conflicts_of(driver_sources())
		helpers.assert_true(functions >= MIN_FUNCTIONS, "only " .. functions .. " declared functions were found")
		helpers.assert_eq(table.concat(conflicts, "\n"), "", "one C name, one signature: agree on it, or name yours with __asm__")
	end)

	helpers.it("(c-declarations-agree) a mode given to open() is an ffi integer", function()
		helpers.assert_eq(#untyped_modes_of({ a = "ffi.C.open(path, bit.bor(A, B), 384)" }), 1)
		helpers.assert_eq(#untyped_modes_of({ a = 'ffi.C.open(path, bit.bor(A, B), ffi.new("int", 384))' }), 0)
		local untyped, modes = untyped_modes_of(driver_sources())
		helpers.assert_true(modes > 0, "no call that creates a file was found")
		helpers.assert_eq(table.concat(untyped, "\n"), "", 'pass ffi.new("int", mode)')
	end)
end)
