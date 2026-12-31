--- tests/unit/updater/engine/release_swap_world.lua

--- ==============================================================================
--- MODULE: Release Swap World (macOS)
--- DESCRIPTION:
--- Runs the installer's literal swap script under /bin/sh over a scratch app,
--- with fake open, ps and stat tools and a launcher whose chosen rename can be
--- refused or followed by something taking the path back. Nothing outside the
--- scratch folder is touched.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text._generated.repo_paths").products["app.file_stem"]
local Ports = require("tests.support.updater.release_swap_ports")

local M = {}

local function quote(value) return "'" .. tostring(value):gsub("'", "'\\''") .. "'" end

--- Runs a shell command; returns its exit status and merged output.
function M.sh(command)
	local pipe = assert(io.popen("( " .. command .. " ) 2>&1; echo \"__status=$?\""))
	local output = pipe:read("*a")
	pipe:close()
	return tonumber(output:match("__status=(%d+)%s*$")), (output:gsub("__status=%d+%s*$", ""))
end

function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

local function tool(path, body)
	write(path, "#!/bin/sh\n" .. body .. "\n")
	assert(M.sh("chmod 700 " .. quote(path)) == 0)
	return path
end

--- The scratch paths of one scenario.
local function layout()
	local dir = helpers.temp_dir() .. "/ergopti-swap-world-" .. tostring(os.time()) .. "-"
		.. tostring(math.random(1e9))
	local world = { dir = dir, app = dir .. "/" .. APP_NAME .. ".app", staged = dir .. "/stage/app/" .. APP_NAME .. ".app",
		previous = dir .. "/" .. APP_NAME .. ".app.previous", tmp = dir .. "/tmp", opened = dir .. "/opened" }
	assert(M.sh("mkdir -p " .. quote(world.app) .. " " .. quote(world.staged) .. " " .. quote(world.tmp)) == 0)
	write(world.app .. "/marker", "installed")
	write(world.staged .. "/marker", "chosen")
	return world
end

--- The fake /usr/bin/open: records each launch and, opened with a boot-ready
--- token, plays the successor as the scenario says.
local function open_tool(world, opts)
	local ready = {}
	if opts.open_refused then ready[#ready + 1] = "exit 1" end
	if opts.before_report then ready[#ready + 1] = opts.before_report(world) end
	if opts.report then
		local publish = "printf '%s\\n' " .. quote(opts.report) .. " >\"$token.tmp\" && mv \"$token.tmp\" \"$token\""
		ready[#ready + 1] = opts.report_after
			and ("(sleep " .. opts.report_after .. "; " .. publish .. ") >/dev/null 2>&1 &") or publish
	end
	return tool(world.dir .. "/open", table.concat({
		'if [ "$1" = --env ]; then',
		'	echo "ready $4" >>' .. quote(world.opened),
		'	token=${2#ERGOPTI_UPDATER_BOOT_READY=}',
		table.concat(ready, "\n"),
		'else',
		'	echo "$2" >>' .. quote(world.opened),
		'fi',
	}, "\n"))
end

--- The launcher the script finds at both of its paths. It records each rename it
--- is asked for. A move rule refuses one rename (taking the app path back first
--- when `occupy` is set), or performs it and then takes the app path back.
local function launcher(world, opts)
	local real = Ports.command()
	local lines = {}
	if opts.receipt then lines[#lines + 1] = 'if [ "$2" = probe ]; then echo ' .. quote(opts.receipt) .. "; exit 0; fi" end
	lines[#lines + 1] = 'if [ "$2" = move ]; then echo "$3 -> $4" >>' .. quote(world.dir .. "/moves") .. "; fi"
	for _, rule in ipairs(opts.moves or {}) do
		local taken = "mkdir " .. quote(world.app)
		local action = rule.refuse and ((rule.occupy and (taken .. "; ") or "") .. "exit 45")
			or (real .. ' "$@" || exit 1; ' .. taken .. "; exit 0")
		lines[#lines + 1] = 'if [ "$2" = move ] && [ "$3" = ' .. quote(rule.from(world)) .. ' ]; then case "$4" in '
			.. rule.to(world) .. ") " .. action .. " ;; esac; fi"
	end
	lines[#lines + 1] = "exec " .. real .. ' "$@"'
	tool(world.app .. "/Contents/MacOS/" .. APP_NAME, table.concat(lines, "\n"))
end

--- The production script with its macOS tools and bounds replaced.
local function script_of(world, opts)
	local script = require("updater.engine.release_installer").SWAP_SCRIPT
	local open = open_tool(world, opts)
	local ps = tool(world.dir .. "/ps", opts.ps and opts.ps(world) or "exit 0")
	script = script:gsub("/usr/bin/open", function() return open end):gsub("/bin/ps ", function() return ps .. " " end)
	if opts.devices then
		local stat = tool(world.dir .. "/stat", opts.devices)
		script = script:gsub("/usr/bin/stat", function() return stat end)
	end
	for from, to in pairs(opts.limits or { ['"%$ready_ticks" %-gt 600'] = '"$ready_ticks" -gt 3' }) do
		script = script:gsub(from, function() return to end)
	end
	return Ports.observe(script, world.dir)
end

--- Runs one scenario and calls `check` with its result and world.
--- @param opts table { capable, report, report_after, open_refused, before_report, receipt, moves, ps,
---   devices, pid, env, limits }.
--- @param check function fn(result, world).
function M.swap(opts, check)
	local world = layout()
	local ok, err = xpcall(function()
		if opts.capable ~= false then
			local capability = world.staged .. require("updater.engine.release_installer").BOOT_READY_CAPABILITY
			assert(M.sh("mkdir -p " .. quote(capability:match("^(.*)/[^/]+$"))) == 0)
			write(capability, "-- boot reporter\n")
		end
		local script = script_of(world, opts)
		launcher(world, opts)
		local status, output = M.sh("TMPDIR=" .. quote(world.tmp) .. " " .. (opts.env or "") .. " sh -c "
			.. quote(script) .. " swap " .. (opts.pid or "999999999") .. " " .. quote(world.app) .. " "
			.. quote(world.staged) .. " " .. quote(world.previous) .. " 3>" .. quote(world.dir .. "/receipt"))
		local _, leftovers = M.sh("ls " .. quote(world.tmp))
		check({ status = status, output = output, app = M.read(world.app .. "/marker"),
			previous = M.read(world.previous .. "/marker"), opened = M.read(world.opened) or "",
			leftovers = leftovers, receipt = M.read(world.dir .. "/receipt"),
			moves = M.read(world.dir .. "/moves") or "" }, world)
	end, debug.traceback)
	M.sh("rm -rf " .. quote(world.dir))
	if not ok then error(err, 0) end
end

--- The record of the renames named by these source and destination pairs.
function M.renames(...)
	local lines = {}
	for index, pair in ipairs({ ... }) do lines[index] = pair[1] .. " -> " .. pair[2] .. "\n" end
	return table.concat(lines)
end

--- Asserts that the script printed a line starting with this text.
function M.printed(result, line)
	helpers.assert_true(("\n" .. result.output):find("\n" .. line, 1, true) ~= nil,
		"missing '" .. line .. "' in: " .. result.output)
end

return M
