--- tests/fakes/uinput_writer.lua

--- Records the events a module writes to uinput, without a device node.
local M = {}

--- An in-memory uinput writer.
---
--- Records every (code, value) pair so a caller can assert the ORDER, which is
--- where synthetic chords go wrong: releasing a modifier before the key it
--- modifies leaves the application seeing a bare keystroke.
--- @param opts table|nil { available = boolean, open_fails = boolean }
--- @return table
function M.new(opts)
	opts = opts or {}
	-- Reuse the actual Writer's opaque capability/reservation/retirement logic.
	-- Only its syscall port is controlled: no device, kernel ACK or origin exists.
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	local driver = assert(source:match("^(.*)/tests/fakes/uinput_writer%.lua$"))
	local fake = assert(loadfile(driver .. "/platform/input/uinput_writer.lua"))()
	fake.events, fake.opened, fake.closed, fake.test = {}, false, false, {}
	local pending
	local function uint(bytes, at, count)
		local value = 0
		for index = count - 1, 0, -1 do value = value * 256 + bytes:byte(at + index) end
		return value
	end
	local backend = {
		open = function() if opts.open_fails then return nil, "controlled open refusal" end return 1 end,
		ioctl = function() return true end,
		close = function() fake.closed = true; fake.opened = false; pending = nil; return true end,
		write = function(_, bytes)
			if #bytes ~= 24 then return false end
			local kind, code, value = uint(bytes, 17, 2), uint(bytes, 19, 2), uint(bytes, 21, 4)
			if kind == 1 then pending = { code = code, value = value }; return true end
			-- A relative report: the value is a signed 32-bit delta.
			if kind == 2 then
				if value >= 0x80000000 then value = value - 0x100000000 end
				pending = { code = code, value = value, relative = true }
				return true
			end
			if kind ~= 0 or code ~= 0 or not pending then return false end
			local row = pending; pending = nil
			if not row.relative and opts.on_emit and opts.on_emit(row.code, row.value) ~= true then return false end
			fake.events[#fake.events + 1] = row
			return true
		end,
	}
	fake._set_backend(backend)
	local open, close = fake.open, fake.close
	function fake.is_available() return opts.available ~= false end
	function fake.use_ffi_backend() return true end -- Retains the controlled backend; never loads native syscalls.
	function fake.open()
		local opened, reason = open()
		fake.opened = opened == true
		if opened then fake.closed = false end
		return opened, reason
	end
	function fake.close()
		local closed = close()
		if closed then fake.closed = true; fake.opened = false end
		return closed
	end

	--- The codes pressed, in order, ignoring releases.
	--- @return table
	function fake.test.pressed()
		local out = {}
		for _, e in ipairs(fake.events) do
			if e.value == 1 and not e.relative then out[#out + 1] = e.code end
		end
		return out
	end
	return fake
end

return M
