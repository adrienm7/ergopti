--- metrics/engine/system/proc_load.lua

--- ==============================================================================
--- MODULE: CPU And Memory Load
--- DESCRIPTION:
--- One system-load sample from the kernel's own files, /proc/stat and
--- /proc/meminfo: the metadata of the macOS and Windows system_load event. No
--- program is started, so it may run on the daemon's loop.
--- ==============================================================================

local M = {}

-- The kernel files, in the shape M.sample takes.
M.PATHS = { stat = "/proc/stat", meminfo = "/proc/meminfo" }

--- Reads a whole small kernel file.
--- @param path string
--- @return string|nil
local function read_proc(path)
	local fh = io.open(path, "rb")
	if not fh then return nil end
	local ok, text = pcall(fh.read, fh, "*a")
	pcall(fh.close, fh)
	if not ok or type(text) ~= "string" then return nil end
	return text
end

--- The aggregate CPU counters of /proc/stat's first line, in clock ticks.
--- @param path string
--- @return table|nil { total, idle, user }
local function read_cpu(path)
	local text = read_proc(path)
	local line = text and text:match("^cpu%s+([^\n]+)")
	if not line then return nil end
	local fields = {}
	for value in line:gmatch("%d+") do fields[#fields + 1] = tonumber(value) end
	if #fields < 4 then return nil end
	-- user nice system idle iowait irq softirq steal: guest time is already
	-- inside user and nice, so the first eight fields are the whole.
	local total = 0
	for index = 1, math.min(#fields, 8) do total = total + fields[index] end
	return { total = total, idle = fields[4] + (fields[5] or 0), user = fields[1] + fields[2] }
end

--- Physical memory from /proc/meminfo, in kibibytes.
--- @param path string
--- @return number|nil total
--- @return number|nil available
local function read_memory(path)
	local text = read_proc(path)
	if not text then return nil end
	local total = tonumber(text:match("MemTotal:%s+(%d+) kB"))
	local available = tonumber(text:match("MemAvailable:%s+(%d+) kB"))
	if not total or total <= 0 or not available or available > total then return nil end
	return total, available
end

--- One system-load sample: overall CPU since the previous one, and memory now.
--- @param paths table M.PATHS, or a test's fixtures in its shape.
--- @param previous table|nil The previous CPU counters.
--- @return table metadata Possibly empty.
--- @return table|nil cpu The counters now.
function M.sample(paths, previous)
	local meta, cpu = {}, read_cpu(paths.stat)
	if cpu and previous and cpu.total > previous.total then
		local span = cpu.total - previous.total
		meta.cpu_pct = math.max(0, math.min(100, math.floor((1 - (cpu.idle - previous.idle) / span) * 100 + 0.5)))
		meta.cpu_user_percent = math.floor(math.max(0, math.min(100, (cpu.user - previous.user) / span * 100)) * 10 + 0.5) / 10
	end
	local total, available = read_memory(paths.meminfo)
	if total then
		meta.ram_used_pct = math.floor((1 - available / total) * 100 + 0.5)
		meta.ram_total_mb = math.floor(total / 1024 + 0.5)
		meta.ram_free_mb = math.floor(available / 1024 + 0.5)
	end
	return meta, cpu
end

return M
