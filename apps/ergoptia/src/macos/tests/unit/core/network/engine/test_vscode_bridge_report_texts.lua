--- tests/unit/core/network/engine/test_vscode_bridge_report_texts.lua

--- ==============================================================================
--- MODULE: VS Code Bridge Report Texts
--- DESCRIPTION:
--- Pins which stage of the extension install and of the caret server each refusal
--- names in the log, with the file it met.
---
--- WHY:
--- An install writes, renames and removes up to ten files in one go, and the same
--- native call serves its commit, its rollback and its cleanup. The stage is what
--- tells a half-installed extension from a finished one with a file left over.
--- ==============================================================================

local helpers = require("tests.helpers")
local Disk = require("tests.support.core.network.vscode_extension_disk_fixture")

local REFUSED = { n = 2, nil, "denied" }
local SERVER_MODULES = { "core.logger.engine.logger", "core.network.engine.vscode_bridge" }

--- A copy of the refusal: the fixture takes each reply once.
local function refused() return { n = REFUSED.n, REFUSED[1], REFUSED[2] } end

--- Installs once over files with these steps refused, and joins the messages.
local function install(files, steps)
	local rig = Disk.load_rig(files)
	for _, step in ipairs(steps) do rig.refuse(step, refused()) end
	rig.install()
	return table.concat(rig.messages, "\n"), rig
end

local function old_pair() return { package = Disk.OLD_PACKAGE, script = Disk.OLD_EXTENSION } end

helpers.describe("vscode_bridge install reports", function()
	for _, case in ipairs({
		{ "a stage that cannot be closed", { "close package.stage" },
			{ "Extension staging ", "Extension install staging failed in '", "': close refused." } },
		{ "a backup that cannot be closed", { "close script.backup" }, { "Extension install backup staging failed in '" }, old = true },
		{ "a journal that cannot be written", { "write journal.stage" },
			{ "Extension install journal staging failed in '", ": denied." } },
		{ "a journal that cannot be published", { "rename journal.stage journal" },
			{ "Extension journal publication rename '", "Extension install journal publication failed in '" } },
		{ "a script that cannot be published", { "rename script.stage script" },
			{ "Extension publication 1 rename '", "Extension install publication failed in '" } },
		{ "a package that cannot be published", { "rename package.stage package" },
			{ "Extension publication 2 rename '", "Extension install publication failed in '" } },
		{ "a journal that cannot be removed once committed", { "remove journal" }, { "Extension commit journal " } },
		{ "a backup left after the commit", { "remove package.backup" }, { "Extension post-commit cleanup " }, old = true },
		{ "an orphan it cannot remove", { "remove package.stage" }, { "Extension orphan cleanup " } },
		{ "a stage left by a refused start", { "write script.stage", "remove script.stage" }, nil, abort = true },
		{ "a new file it cannot take back", { "rename package.stage package", "remove script" }, { "Extension rollback 2 " } },
		{ "an old file it cannot put back", { "rename package.stage package", "rename package.restore package" },
			{ "Extension rollback 1 rename '" }, old = true },
		{ "a journal it cannot remove after the rollback", { "rename package.stage package", "remove journal" },
			{ "Extension rollback journal commit " } },
		{ "a backup left after the rollback", { "rename package.stage package", "remove script.backup" },
			{ "Extension rollback cleanup " }, old = true },
	}) do
		Disk.case("name " .. case[1], function()
			if case.abort then
				-- The orphans of the start remove that name first.
				local rig = Disk.load_rig()
				rig.refuse("write script.stage", refused())
				rig.refuse("remove script.stage", { n = 1, true })
				rig.refuse("remove script.stage", refused())
				rig.install()
				Disk.assert_logged(rig, { "Extension pre-journal abort cleanup " }, case[1])
				rig.refuse("remove script.stage", refused())
				rig.install()
				Disk.assert_logged(rig, { "Extension orphan cleanup retry " }, case[1])
				return
			end
			local steps = { table.unpack(case[2]) }
			local files = case.old and old_pair() or nil
			if case[1]:find("^a backup left") then
				-- The start removes the backups of an older attempt before this one's.
				local rig = Disk.load_rig(files)
				local removal = table.remove(steps)
				for _, step in ipairs(steps) do rig.refuse(step, refused()) end
				rig.refuse(removal, { n = 1, true })
				rig.refuse(removal, refused())
				rig.install()
				Disk.assert_logged(rig, case[3], case[1])
				return
			end
			local text = install(files, steps)
			for _, fragment in ipairs(case[3]) do helpers.assert_contains(text, fragment, case[1]) end
		end)
	end
end)

--- Loads the bridge over a server whose named method answers false once, and whose
--- stop refuses when asked to.
local function server_messages(method, stop_refused, act)
	local messages = {}
	helpers.with_stub_scope(SERVER_MODULES, function()
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...) messages[#messages + 1] = string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		local server, port, wanted = {}, 0, 0
		local answers = { setInterface = function() end, setPort = function(value) wanted = value end,
			setCallback = function() end, start = function() port = wanted end, stop = function() port = 0 end }
		for name, effect in pairs(answers) do
			server[name] = function(self, value)
				if name == method or name == "stop" and stop_refused then return false end
				effect(value)
				return self
			end
		end
		function server:getPort()
			if method == "getPort" and port ~= 0 then return 1 end
			return port
		end
		local bridge = helpers.load_with_stubs("core.network.engine.vscode_bridge",
			{ httpserver = { new = function() return server end } })
		act(bridge)
	end)
	return messages
end

helpers.describe("vscode_bridge server reports", function()
	for method, stage in pairs({ setInterface = "interface configuration", setPort = "port configuration",
		setCallback = "callback configuration", start = "activation", getPort = "bind verification" }) do
		helpers.it("name the " .. stage .. " that failed, and its rollback", function()
			local answer = method == "getPort" and "1" or "false"
			helpers.assert_eq(server_messages(method, true, function(bridge)
				helpers.assert_eq(bridge.start_server(), false)
			end), {
				"HTTP server " .. stage .. " failed on port 7878: " .. answer .. ".",
				"HTTP server startup rollback did not stop transactionally: false.",
				"HTTP server cleanup remains pending after " .. stage .. " failure.",
			})
		end)
	end

	helpers.it("name a shutdown that was refused", function()
		helpers.assert_eq(server_messages(nil, true, function(bridge)
			helpers.assert_eq(bridge.start_server(), true)
			helpers.assert_eq(bridge.stop_server(), false)
		end), { "HTTP server shutdown did not stop transactionally: false." })
	end)
end)

return true
