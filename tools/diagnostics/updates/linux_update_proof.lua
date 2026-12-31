-- tools/diagnostics/updates/linux_update_proof.lua

--- ==============================================================================
--- MODULE: A Published Linux Updater, Driven As Its Update Window Drives It
--- DESCRIPTION:
--- Run by linux_update_proof.py inside a published installation, with that
--- installation's own interpreter and modules: the check, the download, the
--- installation and the restart are the published code, untouched. Only the
--- names below come from this checkout.
---
--- USAGE: luajit linux_update_proof.lua <driver root> <expected tag> <result file>
--- Exit 0 = installed and the restart is armed; 1 = one reason on stderr.
--- ==============================================================================

local luv = require("luv")

local DRIVER, EXPECTED_TAG, RESULT = arg[1], arg[2], arg[3]
-- The updater's folder in the releases before and since the structure move.
local FOLDERS = { "updater.engine", "modules.updater" }
local CHECK_SECONDS, TRANSFER_SECONDS = 60, 300

local function refuse(reason)
	io.stderr:write("[update-proof] " .. tostring(reason) .. "\n")
	os.exit(1)
end

local function exists(path)
	local file = io.open(path, "rb")
	if file then file:close() end
	return file ~= nil
end

--- Runs the event loop until an answer arrives.
local function wait(answer, seconds, step)
	local deadline = os.time() + seconds
	while not answer.done and os.time() < deadline do luv.run("once") end
	if not answer.done then refuse(step .. ": no answer") end
	return answer
end

local folder
for _, candidate in ipairs(FOLDERS) do
	if exists(DRIVER .. "/" .. candidate:gsub("%.", "/") .. "/manager.lua") then folder = candidate; break end
end
if not folder then refuse("this installation has no known updater") end

-- The daemon admits its host commands before it loads the updater; a release
-- without that owner looks them up itself.
local COMMANDS = "core.process.engine.system_commands"
if package.searchpath(COMMANDS, package.path) then
	local SystemCommands = require(COMMANDS)
	SystemCommands.init(SystemCommands.production_deps())
end

local Updater = require(folder .. ".manager")
local Restarter = require(folder .. ".restarter")
-- One timer keeps the loop turning, so every deadline above is reached.
local heartbeat = luv.new_timer()
heartbeat:start(500, 500, function() end)

Updater.init({ interval_sec = 0, is_paused = function() return false end })

local check = {}
Updater.check_for_updates(nil, function(available, release, err)
	check.done, check.available, check.tag, check.err = true, available, release and release.tag, err
end)
wait(check, CHECK_SECONDS, "check")
if not check.available or check.tag ~= EXPECTED_TAG then
	refuse("check: offered " .. tostring(check.tag) .. " (" .. tostring(check.err) .. ")")
end

local transfer = {}
Updater.download_update(nil, function(path, err) transfer.done, transfer.path, transfer.err = true, path, err end)
wait(transfer, TRANSFER_SECONDS, "download")
if not transfer.path then refuse("download: " .. tostring(transfer.err)) end

local install = {}
local accepted = Updater.install_update_async(transfer.path, function(ok, detail)
	install.done, install.ok, install.detail = true, ok == true, detail
end, function() return true end)
if accepted ~= true and not install.done then refuse("installation: not admitted") end
wait(install, TRANSFER_SECONDS, "installation")
if not install.ok then refuse("installation: " .. tostring(install.detail)) end

-- Outside a systemd unit the daemon restarts through its relay.
local how = Restarter.restart({ wrapper = Updater.installed_launcher(), args = { "--verbose" }, cgroup = "0::/proof.scope\n" })
if how ~= "relay" then refuse("restart: " .. tostring(how)) end
local file = assert(io.open(RESULT, "wb"))
file:write("installed\n")
file:close()
os.exit(0)
