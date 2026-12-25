--- tests/unit/core/network/engine/test_curl_identity_bounds.lua

--- ==============================================================================
--- MODULE: Exact Image Identity, Its Bounds and Its Ledger
--- DESCRIPTION:
--- test_curl_identity_exact.lua covers the native refusals of
--- core/network/engine/curl_identity.lua. These cases pin what surrounds them:
--- 1. each bound of the identity, the fdinfo text and the open flags;
--- 2. the exact native calls of an observation and of a bounded read;
--- 3. when an owner settles, whom it tells, and what it answers once sealed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Exact = require("core.network.engine.curl_identity")
local Identity = require("tests.support.exact_identity_ports").identity

local MAX_SAFE = 9007199254740991

--- A native file system double over in-memory files.
--- @param config table|nil { files = path -> text, link, constants, hook(method, state, ...), answers = method -> function }
--- @return table native, table state
local function scripted(config)
	config = config or {}
	local files = config.files or { ["/bin/curl"] = "image" }
	local state = { opens = {}, reads = {}, open = {}, stats = 0, next_fd = 100 }
	local native = { constants = config.constants or { O_RDONLY = 0, O_NONBLOCK = 2048 } }
	--- Declares one call, answered by the case first.
	local function port(name, default)
		native[name] = function(...)
			if config.hook then config.hook(name, state, ...) end
			local answer = config.answers and config.answers[name]
			if answer then
				local results = { answer(default, state, ...) }
				if results[1] ~= "default" then return unpack(results, 1, 3) end
			end
			return default(...)
		end
	end
	local function resolve(path)
		if path == "/proc/73/exe" then return "/bin/curl" end
		return path
	end
	port("fs_open", function(path, flags, mode)
		state.opens[#state.opens + 1] = { path, flags, mode }
		local target = path:match("^/proc/self/fdinfo/(%d+)$")
		local text = target and state.open[tonumber(target)] and "pos:\t0\nino:\t7\n" or files[resolve(path)]
		if not text then return nil, "ENOENT: no such file", "ENOENT" end
		state.next_fd = state.next_fd + 1
		state.open[state.next_fd] = { text = text }
		return state.next_fd
	end)
	port("fs_fstat", function(fd)
		state.stats = state.stats + 1
		return { type = "file", dev = 1, size = #state.open[fd].text, mtime = { sec = 2, nsec = 3 }, ctime = { sec = 4, nsec = 5 } }
	end)
	port("fs_read", function(fd, length, offset)
		state.reads[#state.reads + 1] = { fd, length, offset }
		return state.open[fd].text:sub(offset + 1, offset + length)
	end)
	port("fs_readlink", function(path) state.link = path; return config.link or "/bin/curl" end)
	port("fs_close", function(fd)
		helpers.assert_true(state.open[fd] ~= nil, "a descriptor closes once")
		state.open[fd] = nil
		return true
	end)
	return native, state
end

--- The identity the double's file of `size` bytes has.
local function expected(size)
	return { format = "linux-fdinfo-v1", inode_decimal = "7", device = 1, size = size, mtime_sec = 2, mtime_nsec = 3, ctime_sec = 4, ctime_nsec = 5 }
end

helpers.describe("curl identity bounds: the identity", function()
	helpers.it("(identity-bounds) admits every field up to its bound", function()
		for _, key in ipairs({ "device", "size", "mtime_sec", "mtime_nsec", "ctime_sec", "ctime_nsec" }) do
			local largest = key:find("nsec", 1, true) and 999999999 or MAX_SAFE
			for index, case in ipairs({ { 0, true }, { largest, true }, { largest + 1, false }, { -1, false }, { 1.5, false }, { "1", false } }) do
				local value = Identity()
				value[key] = case[1]
				helpers.assert_eq(Exact.copy(value) ~= nil, case[2], key .. " " .. index)
			end
			local value = Identity()
			value[key] = nil
			helpers.assert_nil(Exact.copy(value), key)
		end
		local other = Identity()
		other.format = "legacy"
		helpers.assert_nil(Exact.copy(other))
		helpers.assert_nil(Exact.copy("identity"))
	end)

	helpers.it("(identity-bounds) compares two admitted identities field by field", function()
		helpers.assert_eq(Exact.equal(Identity(), Identity()), true)
		for _, key in ipairs({ "device", "size", "mtime_sec", "mtime_nsec", "ctime_sec", "ctime_nsec" }) do
			local changed = Identity()
			changed[key] = changed[key] + 1
			helpers.assert_eq(Exact.equal(Identity(), changed), false, key)
		end
		helpers.assert_eq({ Exact.equal(nil, Identity()), Exact.equal(Identity(), nil), Exact.equal(nil, nil) }, { false, false, false })
		local other = Identity()
		other.format = "legacy"
		helpers.assert_eq(Exact.equal(other, other), false, "one foreign format is not an exact identity")
	end)

	helpers.it("(identity-bounds) compares a 20-digit inode byte by byte with the largest uint64", function()
		for value, admitted in pairs({
			["18446744073709551615"] = true, ["18446744073709551616"] = false, ["18446744073709551614"] = true, ["18446744073709551609"] = true,
			["18446744073709549999"] = true, ["28446744073709551615"] = false, ["10999999999999999999"] = true, ["9999999999999999999"] = true,
			["99999999999999999999"] = false, ["184467440737095516150"] = false, ["0"] = true, ["00"] = false,
		}) do helpers.assert_eq(Exact.is_uint64(value), admitted, value) end
		helpers.assert_eq(Exact.is_uint64(7), false)
	end)

	helpers.it("(identity-bounds) reads one inode line from a complete bounded receipt", function()
		local line = "ino:\t42\n"
		local cases = {
			{ line, "42" }, { "pos:\t0\n" .. line .. "mnt_id:\t9\n", "42" }, { line .. string.rep("x", 4096 - #line - 1) .. "\n", "42" },
			{ line .. string.rep("x", 4096 - #line) .. "\n" }, { "ino:\t42" }, { "" }, { line .. line }, { "xino:\t42\n" }, { "ino:\t42 \n" },
			{ "ino:\t042\n" }, { "ino:\n" .. line }, { line .. "\r\n" }, { "\0\n" .. line }, { "pos:\t0\n" }, { 7 },
		}
		for index, case in ipairs(cases) do helpers.assert_eq(Exact.parse_fdinfo(case[1]), case[2], "case " .. index) end
	end)
end)

helpers.describe("curl identity bounds: the native calls", function()
	helpers.it("(identity-bounds) opens read-only without blocking, and only with a real flag", function()
		for index, case in ipairs({
			{ 1, true }, { 2, true }, { 2048, true }, { 1073741824, true }, { 0, false }, { -2, false }, { 3, false }, { 2049, false },
			{ 6, false }, { 2147483648, false }, { 4294967296, false }, { "2048", false }, { 0.5, false },
		}) do
			local native, state = scripted({ constants = { O_RDONLY = 0, O_NONBLOCK = case[1] } })
			local owner = Exact.new(native)
			helpers.assert_eq(owner:observe_planned("/bin/curl") ~= nil, case[2], "flag " .. index)
			helpers.assert_eq(#state.opens, case[2] and 2 or 0, "flag " .. index)
			if case[2] then helpers.assert_eq({ state.opens[1][2], state.opens[1][3] }, { case[1], 0 }) end
			helpers.assert_true(owner:is_settled())
		end
		helpers.assert_nil(Exact.new((scripted({ constants = { O_RDONLY = 1, O_NONBLOCK = 2048 } }))):observe_planned("/bin/curl"))
		for _, native in ipairs({ { constants = "none" }, "no native table" }) do
			local owner = Exact.new(native)
			helpers.assert_nil(owner:observe_planned("/bin/curl"))
			helpers.assert_true(owner:is_settled())
		end
	end)

	helpers.it("(identity-bounds) observes the child's image, its link and the file it names", function()
		local native, state = scripted()
		local owner = Exact.new(native)
		local identity, executable = owner:observe_owned_child(73)
		helpers.assert_eq({ identity, executable }, { expected(5), "/bin/curl" })
		local paths = {}
		for index, open in ipairs(state.opens) do paths[index] = open[1] end
		helpers.assert_eq(paths, { "/proc/73/exe", "/proc/self/fdinfo/101", "/bin/curl", "/proc/self/fdinfo/103" })
		helpers.assert_eq(state.link, "/proc/self/fd/101")
		helpers.assert_eq({ state.reads[1], state.reads[2] }, { { 102, 4097, 0 }, { 102, 1, 14 } })
		helpers.assert_eq({ next(state.open), owner:is_settled() }, { nil, true })
	end)

	helpers.it("(identity-bounds) admits a child number and an executable path within their range", function()
		local longest = "/" .. string.rep("d", 4090) .. "/curl"
		for index, case in ipairs({ { 1, true }, { 2147483647, true }, { 0, false }, { 2147483648, false }, { 1.5, false }, { "73", false }, {} }) do
			local native, state = scripted({ files = { ["/proc/1/exe"] = "x", ["/proc/2147483647/exe"] = "x", ["/bin/curl"] = "x" } })
			local owner = Exact.new(native)
			helpers.assert_eq(owner:observe_owned_child(case[1]) ~= nil, case[2] == true, "pid " .. index)
			helpers.assert_eq({ #state.opens > 0, owner:is_settled() }, { case[2] == true, true }, "pid " .. index)
		end
		local links = {
			{ longest, true }, { "/" .. longest, false }, { "bin/curl", false }, { "/bin/wget", false }, { "/bin\n/curl", false },
			{ "/bin\r/curl", false }, { "/bin\0/curl", false },
		}
		for index, case in ipairs(links) do
			local native = scripted({ link = case[1], files = { [case[1]] = "image", ["/bin/curl"] = "image" } })
			local identity, executable = Exact.new(native):observe_owned_child(73)
			helpers.assert_eq({ identity ~= nil, executable }, { case[2], case[2] and case[1] or nil }, "link " .. index)
		end
		for index, case in ipairs({ { longest, true }, { "/" .. longest, false }, { 7, false }, { "/a\0", false }, { "/a\r", false } }) do
			local native, state = scripted({ files = { [case[1]] = "image" } })
			local owner = Exact.new(native)
			helpers.assert_eq(owner:observe_planned(case[1]) ~= nil, case[2], "path " .. index)
			helpers.assert_eq({ #state.opens > 0, owner:is_settled() }, { case[2], true }, "path " .. index)
		end
		for index, case in ipairs({ { string.rep("r", 4096), true }, { string.rep("r", 4097), false }, { 7, false } }) do
			local native = scripted({ files = { [case[1]] = "image" } })
			helpers.assert_eq(Exact.new(native):observe_regular(case[1]) ~= nil, case[2], "regular " .. index)
		end
	end)
end)

helpers.describe("curl identity bounds: missing native calls", function()
	helpers.it("(identity-bounds) needs each native call it makes, and no other", function()
		for _, name in ipairs({ "fs_open", "fs_fstat", "fs_read", "fs_close", "fs_readlink" }) do
			local native, state = scripted()
			native[name] = nil
			local owner = Exact.new(native)
			helpers.assert_nil(owner:observe_owned_child(73), name)
			helpers.assert_eq({ #state.opens, owner:is_settled() }, { 0, true }, name)
		end
	end)

	helpers.it("(identity-bounds) refuses a file whose metadata it cannot read whole", function()
		local function stat(overrides)
			return { answers = { fs_fstat = function(default, _, fd)
				local value = default(fd)
				for key, field in pairs(overrides) do value[key] = field end
				return value
			end } }
		end
		for index, config in ipairs({ stat({ type = "fifo" }), stat({ mtime = 5 }), stat({ ctime = 5 }),
			{ answers = { fs_fstat = function() return nil, "EIO" end } }, stat({ type = "fifo", mtime = 5 }),
			{ answers = { fs_fstat = function() return "stat" end } }, { answers = { fs_read = function() return 7 end } },
			{ answers = { fs_read = function(_, _, _, length) return string.rep("x", length) end } } }) do
			local native, state = scripted(config)
			local owner = Exact.new(native)
			helpers.assert_nil(owner:observe_planned("/bin/curl"), "case " .. index)
			helpers.assert_eq({ next(state.open), owner:is_settled() }, { nil, true }, "case " .. index)
		end
	end)
end)

helpers.describe("curl identity bounds: the bounded read", function()
	--- Reads one file and returns the bytes, its owner and the native state.
	local function read(config, maximum, allowed, path)
		local native, state = scripted(config)
		local owner = Exact.new(native)
		return owner:read_regular(path or "/bin/curl", maximum, allowed), owner, state
	end

	helpers.it("(identity-bounds) reads a whole file up to its bound, checked before and after", function()
		local bytes, owner, state = read(nil, 5)
		helpers.assert_eq({ bytes, owner:is_settled(), next(state.open), state.stats }, { "image", true, nil, 2 })
		helpers.assert_eq({ state.opens[1], state.reads[3], state.reads[4] }, { { "/bin/curl", 2048, 0 }, { 101, 6, 0 }, { 101, 1, 5 } })
		helpers.assert_nil((read(nil, 4)))
		helpers.assert_eq((read({ files = { ["/bin/curl"] = "" } }, 1)), "")
		helpers.assert_eq((read({ files = { ["/bin/curl"] = "x" } }, 1)), "x")
	end)

	helpers.it("(identity-bounds) answers empty text for a missing file only when asked", function()
		local bytes, owner = read({ files = {} }, 5, true)
		helpers.assert_eq({ bytes, owner:is_settled() }, { "", true })
		helpers.assert_nil((read({ files = {} }, 5, false)))
		helpers.assert_nil((read({ files = {} }, 5, 1)))
		helpers.assert_nil((read({ answers = { fs_open = function() return nil, "EACCES: refused", "EACCES" end } }, 5, true)))
	end)

	helpers.it("(identity-bounds) withholds a file that changed, grew or could not be read", function()
		local function later(field)
			return { answers = { fs_fstat = function(default, state, fd)
				local value = default(fd)
				if state.stats == 2 then value.mtime.sec = field end
				return value
			end } }
		end
		helpers.assert_eq((read(later(2), 5)), "image")
		helpers.assert_nil((read(later(9), 5)))
		for index, answer in ipairs({ function() return nil, "EIO" end, function() return 7 end, function() return "larger" end }) do
			helpers.assert_nil((read({ answers = { fs_read = function(_, _, fd)
				if fd == 101 then return answer() end
				return "default"
			end } }, 5)), "content " .. index)
		end
		helpers.assert_nil((read({ answers = { fs_read = function(_, _, fd, _, offset)
			if fd == 101 and offset == 5 then return "more" end
			return "default"
		end } }, 5)), "bytes past the end mean the file grew")
	end)

	helpers.it("(identity-bounds) refuses an unusable request without sealing the owner", function()
		for index, case in ipairs({ { "", 5 }, { "a\0b", 5 }, { 7, 5 }, { "/bin/curl", 0 }, { "/bin/curl", 1.5 }, { "/bin/curl" } }) do
			local native, state = scripted()
			local owner = Exact.new(native)
			helpers.assert_nil(owner:read_regular(case[1], case[2]), "case " .. index)
			helpers.assert_eq({ #state.opens, owner:is_settled() }, { 0, false }, "case " .. index)
			helpers.assert_eq(owner:read_regular("/bin/curl", 5), "image", "case " .. index)
		end
		local native, state = scripted({ constants = {} })
		helpers.assert_nil(Exact.new(native):read_regular("/bin/curl", 5))
		helpers.assert_eq(#state.opens, 0)
	end)

	helpers.it("(identity-bounds) withholds the bytes when its descriptor could not be closed", function()
		local bytes, owner = read({ answers = { fs_close = function() return nil, "EIO" end } }, 5)
		helpers.assert_eq({ bytes, owner:is_settled() }, { nil, false })
	end)
end)

helpers.describe("curl identity bounds: the ledger", function()
	helpers.it("(identity-bounds) answers once, and nothing after it is sealed", function()
		local native, state = scripted()
		local owner = Exact.new(native)
		helpers.assert_not_nil(owner:observe_planned("/bin/curl"))
		local opens = #state.opens
		helpers.assert_nil(owner:observe_planned("/bin/curl"))
		helpers.assert_nil(owner:observe_owned_child(73))
		helpers.assert_nil(owner:observe_regular("/bin/curl"))
		helpers.assert_nil(owner:read_regular("/bin/curl", 5))
		helpers.assert_eq(#state.opens, opens)
	end)

	helpers.it("(identity-bounds) refuses every reentrant request and keeps the running one", function()
		local owner, answers
		local native = scripted({ hook = function(name)
			if name ~= "fs_fstat" or answers then return end
			answers = {}
			answers[1] = { owner:observe_planned("relative"), owner:observe_owned_child(0), owner:observe_regular(""), owner:read_regular("/bin/curl", 5) }
			answers[2] = owner:is_settled()
		end })
		owner = Exact.new(native)
		helpers.assert_eq(owner:observe_planned("/bin/curl"), expected(5))
		helpers.assert_eq(answers, { {}, false })
	end)
end)

helpers.describe("curl identity bounds: a cancel and a foreign file", function()
	helpers.it("(identity-bounds) a cancel during a read withholds the bytes and closes the file", function()
		local owner
		local native, state = scripted({ hook = function(name, _, fd) if name == "fs_read" and fd == 101 then owner:cancel() end end })
		owner = Exact.new(native)
		helpers.assert_nil(owner:read_regular("/bin/curl", 5))
		helpers.assert_eq({ next(state.open), owner:is_settled(), owner:cancel() }, { nil, true, true })
	end)

	helpers.it("(identity-bounds) a cancel stops every native call but the closes", function()
		-- What an observation of the running curl calls, in order.
		local calls = { "fs_open", "fs_readlink", "fs_fstat", "fs_open", "fs_read", "fs_read", "fs_close", "fs_open",
			"fs_fstat", "fs_open", "fs_read", "fs_read", "fs_close", "fs_close", "fs_close" }
		for cancelled = 0, #calls do
			local owner
			local seen, open = {}, 0
			local native, state = scripted({ hook = function(name)
				seen[#seen + 1] = name
				if #seen == cancelled then helpers.assert_eq(owner:cancel(), false, "its files are still open") end
				if name == "fs_open" then open = open + 1 elseif name == "fs_close" then open = open - 1 end
			end })
			owner = Exact.new(native)
			helpers.assert_eq(owner:observe_owned_child(73) ~= nil, cancelled == 0, "cancelled at " .. cancelled)
			helpers.assert_eq({ next(state.open), open, owner:is_settled() }, { nil, 0, true }, "cancelled at " .. cancelled)
			if cancelled == 0 then helpers.assert_eq(seen, calls) end
			for index = math.max(cancelled, 1), #seen do
				helpers.assert_true(cancelled == 0 or index == cancelled or seen[index] == "fs_close", "cancelled at " .. cancelled)
			end
		end
	end)

	helpers.it("(identity-bounds) never reads what is no regular file", function()
		local native, state = scripted({ answers = { fs_fstat = function() return { type = "fifo" } end } })
		helpers.assert_nil(Exact.new(native):read_regular("/bin/curl", 5))
		for _, call in ipairs(state.reads) do helpers.assert_true(call[1] ~= 101, "only its kernel record is read") end
	end)
end)

helpers.describe("curl identity bounds: the listeners", function()
	helpers.it("(identity-bounds) tells each listener once, whatever another raises", function()
		local reports, order = 0, {}
		local owner = Exact.new((scripted()), function(text)
			helpers.assert_eq(text, "Exact image settlement observer raised.")
			reports = reports + 1
		end)
		helpers.assert_eq({ owner:on_settled("listener"), owner:on_settled(error), owner:is_settled() }, { false, true, false })
		owner:on_settled(function() order[#order + 1] = "early " .. tostring(owner:is_settled()) end)
		owner:observe_planned("/bin/curl")
		helpers.assert_eq({ order, reports }, { { "early true" }, 1 })
		helpers.assert_eq(owner:on_settled(function() order[#order + 1] = "late" end), true)
		helpers.assert_eq({ order, reports }, { { "early true", "late" }, 1 })
		owner:on_settled(error)
		helpers.assert_eq(reports, 2)
		owner:cancel()
		helpers.assert_eq(#order, 2)
		local silent = Exact.new((scripted()))
		silent:on_settled(error)
		helpers.assert_not_nil(silent:observe_planned("/bin/curl"))
		helpers.assert_eq(silent:on_settled(error), true, "no reporter is needed")
	end)
end)

helpers.describe("curl identity bounds: ambiguous receipts", function()
	helpers.it("(identity-bounds) keeps an acquisition it cannot name uncertain", function()
		local cases = {
			{ function() return nil, "EMFILE: too many files" end, true }, { function() return nil, nil, "EMFILE" end, true },
			{ function() return nil, "" end, false }, { function() return nil, nil, "" end, false }, { function() return nil, 7 end, false },
			{ function() return "3", "EIO" end, false }, { function() return 2147483648 end, false },
		}
		for index, case in ipairs(cases) do
			local owner = Exact.new((scripted({ answers = { fs_open = case[1] } })))
			helpers.assert_nil(owner:observe_planned("/bin/curl"), "case " .. index)
			helpers.assert_eq(owner:is_settled(), case[2], "case " .. index)
		end
		local closes = 0
		Exact.new((scripted({ answers = { fs_open = function() return 2147483648 end, fs_close = function() closes = closes + 1; return true end } }))):observe_planned("/bin/curl")
		helpers.assert_eq(closes, 0, "a number that is no descriptor is not closed")
		local _, named = Exact.new((scripted({ answers = { fs_fstat = function() return nil, "EIO" end } }))):observe_planned("/bin/curl")
		helpers.assert_nil(named, "a file without an identity is not named")
		local native, state = scripted({ answers = { fs_open = function(_, state, path)
			if state.used then return "default" end
			state.used = true
			state.open[2147483647] = { text = "image" }
			return 2147483647
		end } })
		helpers.assert_eq(Exact.new(native):observe_planned("/bin/curl"), expected(5), "the largest descriptor is a descriptor")
		helpers.assert_nil(next(state.open))
	end)

	helpers.it("(identity-bounds) admits both success receipts of a close and nothing beside an error", function()
		for index, case in ipairs({ { { 0 }, true }, { { true }, true }, { { 1 }, false }, { { true, "EIO" }, false }, { { 0, nil, "EIO" }, false } }) do
			local owner = Exact.new((scripted({ answers = { fs_close = function(default, _, fd) default(fd); return unpack(case[1], 1, 3) end } })))
			helpers.assert_eq(owner:observe_planned("/bin/curl") ~= nil, case[2], "case " .. index)
			helpers.assert_eq(owner:is_settled(), case[2], "case " .. index)
		end
	end)
end)

return helpers
