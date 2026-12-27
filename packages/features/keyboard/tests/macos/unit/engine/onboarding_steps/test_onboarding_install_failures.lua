--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_install_failures.lua

--- ==============================================================================
--- MODULE: Karabiner Install Failures
--- DESCRIPTION:
--- Pins, for each way a stage of keyboard/engine/runtime/onboarding.lua fails,
--- the one reason the caller receives, the log line, and that nothing is left
--- mounted, half downloaded or running behind it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local PARTIAL = World.CACHE_PATH .. ".ID-1.part"
local DETACH = "/usr/bin/hdiutil detach '/Volumes/Karabiner Test' 2>/dev/null"

--- Asserts the install ended once, with a reason, and left nothing behind.
--- @param world table Scenario world.
--- @param reason string Start of the reason; the whole of it when `exact`.
--- @param exact boolean|nil False when a traceback follows the reason.
local function assert_failed(world, reason, exact)
	helpers.assert_eq(#world.outcomes, 1, reason)
	helpers.assert_eq(world.outcomes[1][1], false, reason)
	local detail = world.outcomes[1][2]
	helpers.assert_eq(exact == false and detail:sub(1, #reason) or detail, reason)
	helpers.assert_nil(world.onboarding._install_owner, reason)
	helpers.assert_eq(world.onboarding._active_tasks, {}, reason)
	helpers.assert_eq(world.files[PARTIAL], nil, "no partial download stays")
end

--- Counts the detach commands of the volume.
--- @param world table Scenario world.
--- @return number count
local function detaches(world)
	local count = 0
	for _, command in ipairs(world.commands) do if command == DETACH then count = count + 1 end end
	return count
end





-- ====================================
-- ====================================
-- ======= 1/ Before A Download =======
-- ====================================
-- ====================================

helpers.describe("karabiner install failures: before a download", function()
	helpers.it("needs a readable and filled pin", function()
		World.run({}, function(world)
			world.onboarding.load_manifest = function() return nil end
			helpers.assert_eq(World.install(world), false)
			assert_failed(world, "Manifest is unreadable.")
			helpers.assert_eq(world.calls.tasks, {})
		end)
		World.run({}, function(world)
			world.onboarding.load_manifest = function() return { version = "TODO", file_name = "x", sha256 = "y" } end
			helpers.assert_eq(World.install(world), false)
			assert_failed(world, "karabiner.onboarding.error.manifest_unconfigured")
			World.assert_last_line(world, "warn", "Manifest unpinned (TODO placeholders) — auto-install disabled.")
			helpers.assert_eq(world.calls.tasks, {})
		end)
	end)

	helpers.it("runs one install at a time", function()
		World.run({}, function(world)
			World.install(world)
			helpers.assert_eq(World.install(world), false)
			helpers.assert_eq(world.outcomes, { { false, "An installer operation is already active." } })
			helpers.assert_eq(#world.calls.tasks, 1)
		end)
	end)

	helpers.it("needs a cache folder", function()
		for _, answer in ipairs({ { "denied", false }, { raises = "denied" } }) do
			World.run({ answers = { ["/bin/mkdir -p"] = answer } }, function(world)
				World.install(world)
				assert_failed(world, "Download failed: Failed to prepare cache directory: denied", false)
				World.assert_logged(world, "error", "Download failed: Failed to prepare cache directory: denied")
				helpers.assert_eq(world.calls.tasks, {})
			end)
		end
	end)

	helpers.it("needs the system's network route", function()
		World.run({}, function(world)
			package.loaded["keyboard.engine.network_download"].command = function() return nil, "no prelude" end
			World.install(world)
			assert_failed(world, "Download failed: the network route is unavailable: no prelude")
			helpers.assert_eq(world.calls.tasks, {})
		end)
	end)
end)

helpers.describe("karabiner install failures: the partial's name", function()
	helpers.it("needs a name of its own for the partial download", function()
		for label, case in pairs({
			raised = { function() error("no entropy", 0) end, "Cannot allocate a unique installer partial: no entropy" },
			empty = { function() return "" end, "Cannot allocate a unique installer partial: ." },
			number = { function() return 12 end, "Cannot allocate a unique installer partial: 12." },
			unusable = { function() return "///" end, "Cannot allocate a unique installer partial from an invalid UUID." },
		}) do
			World.run({}, function(world)
				hs.host.uuid = case[1]
				helpers.assert_eq(World.install(world), true)
				assert_failed(world, "Failed to allocate a unique download path.")
				World.assert_logged(world, "error", case[2])
				helpers.assert_eq(world.calls.tasks, {}, label)
				helpers.assert_eq(world.notices, {}, label)
			end)
		end
		for _, host in ipairs({ false, "x", {} }) do
			World.run({}, function(world)
				hs.host = host or nil
				World.install(world)
				assert_failed(world, "Failed to allocate a unique download path.")
				World.assert_last_line(world, "error",
					"Cannot allocate a unique installer partial because the UUID provider is unavailable.")
			end)
		end
	end)

	helpers.it("answers whether it started to fetch the DMG", function()
		--- Asks a fresh install, before its first task, for one path.
		local function ensure(path, uuid)
			local answer
			World.run({ files = { ["/cache/kept.dmg"] = true } }, function(world)
				if uuid then hs.host.uuid = function() return uuid end end
				local manifest = { sha256 = World.TEST_SHA, source_url = "https://x", bytes = 1 }
				world.onboarding.load_manifest = function()
					answer = world.onboarding.ensure_dmg_cached(manifest, path, function() end)
					return nil
				end
				World.install(world)
			end)
			return answer
		end
		helpers.assert_eq(ensure("/cache/kept.dmg"), true)
		helpers.assert_eq(ensure("/cache/missing.dmg"), true)
		helpers.assert_eq(ensure("/cache/missing.dmg", ""), false)
	end)

	helpers.it("keeps only the safe characters of the partial's name", function()
		World.run({}, function(world)
			hs.host.uuid = function() return "a/b c-1" end
			World.install(world)
			helpers.assert_eq(World.argument_after(World.task(world, "download").args, "--output"),
				World.CACHE_PATH .. ".abc-1.part")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ A Stage Fails =======
-- ================================
-- ================================

helpers.describe("karabiner install failures: a stage", function()
	helpers.it("says what curl answered, in the route's words when it has some", function()
		World.run({}, function(world)
			World.advance(world, "download"):complete(22, "", "HTTP 404")
			assert_failed(world, "Download failed: curl rc=22 stderr=HTTP 404")
			World.assert_logged(world, "error", "Download failed: curl rc=22 stderr=HTTP 404.")
			helpers.assert_eq(world.calls.removes, { PARTIAL })
		end)
		World.run({}, function(world)
			package.loaded["keyboard.engine.network_download"].command = function(_, args)
				return "/bin/sh", { "-c", 'exec /usr/bin/curl "$@"', table.unpack(args) }, function(rc, stderr)
					return "the proxy refused (" .. rc .. ", " .. stderr .. ")"
				end
			end
			World.advance(world, "download"):complete(56, "", "407")
			assert_failed(world, "Download failed: the proxy refused (56, 407)")
		end)
	end)

	helpers.it("refuses bytes it cannot verify", function()
		for _, case in ipairs({
			{ { 1, "", "" }, "shasum exit code 1" },
			{ { 0, nil, nil }, "shasum exit code 0" },
			{ { 0, "??\n", "" }, "Could not parse shasum output: ??\n" },
			{ { 0, "abc  x\n", "" }, "expected=" .. World.TEST_SHA .. " actual=abc" },
		}) do
			World.run({}, function(world)
				World.advance(world, "checksum").callback(table.unpack(case[1], 1, 3))
				assert_failed(world, "SHA-256 verification failed: " .. case[2])
				World.assert_logged(world, "error", "Hash verification failed: " .. case[2])
				World.assert_logged(world, "debug", "checksum failure: exact installer partial settled for '" .. PARTIAL .. "'.")
				helpers.assert_eq(world.calls.renames, {})
			end)
		end
	end)

	helpers.it("needs the verified file moved into the cache", function()
		World.run({ rename_refuses = true }, function(world)
			World.advance(world, "checksum")
			World.succeed(world, "checksum")
			assert_failed(world, "Verified DMG could not be published atomically.")
			World.assert_logged(world, "error", "Verified DMG atomic cache promotion failed: rename refused.")
			World.assert_logged(world, "debug", "cache promotion failure: exact installer partial settled for '" .. PARTIAL .. "'.")
		end)
		World.run({}, function(world)
			World.advance(world, "checksum")
			os.rename = function() error("disk gone", 0) end
			World.succeed(world, "checksum")
			assert_failed(world, "Verified DMG could not be published atomically.")
			World.assert_logged(world, "error", "Verified DMG atomic cache promotion failed: disk gone")
		end)
	end)
end)

helpers.describe("karabiner install failures: volume and package", function()
	helpers.it("needs a volume from the DMG", function()
		for _, case in ipairs({
			{ { 1, "/dev/disk9\tHFS\t/Volumes/Half\n", "busy" }, "hdiutil rc=1 stderr=busy" },
			{ { 0, nil, "odd" }, "hdiutil rc=0 stderr=odd" },
			{ { 0, "/dev/disk9\tfree\n", "" }, "Could not parse hdiutil output: /dev/disk9\tfree\n" },
		}) do
			World.run({}, function(world)
				World.advance(world, "mount").callback(table.unpack(case[1], 1, 3))
				assert_failed(world, "Mount failed: " .. case[2])
				World.assert_last_line(world, "error", "Mount failed: " .. case[2] .. ".")
				helpers.assert_eq(detaches(world), 0)
			end)
		end
	end)

	helpers.it("needs a package in the volume, which it then ejects", function()
		for _, case in ipairs({
			{ { "Read Me.txt\n", true }, "no package found" },
			{ { "No such file", false }, "No such file" },
			{ { false, true }, "false" },
			{ { raises = "ls gone" }, "ls gone", false },
		}) do
			World.run({ answers = { ["/bin/ls "] = case[1] } }, function(world)
				World.advance(world, "mount")
				World.succeed(world, "mount")
				assert_failed(world, "No .pkg found in the DMG: " .. case[2], case[3])
				World.assert_last_line(world, "error", "No .pkg found in mounted volume.")
				World.assert_logged(world, "debug", "package discovery failure: exact installer mount detached from")
				helpers.assert_eq(detaches(world), 1)
				helpers.assert_eq(#World.tasks_for_stage(world.calls, "install"), 0)
			end)
		end
	end)

	helpers.it("says what the installer answered and ejects the volume", function()
		World.run({}, function(world)
			World.advance(world, "install"):complete(1, "", "User canceled.")
			assert_failed(world, "Installation failed: osascript rc=1 stderr=User canceled.")
			World.assert_last_line(world, "error", "Installer failed: osascript rc=1 stderr=User canceled..")
			helpers.assert_eq(detaches(world), 1)
		end)
	end)

	helpers.it("does not call an install complete while its volume stays mounted", function()
		World.run({ detach_results = { false } }, function(world)
			World.advance(world, "install"):complete(0, "", "")
			helpers.assert_eq(world.outcomes, { { false, "Installer cleanup remains pending." } })
			World.assert_logged(world, "error", "Installer succeeded but exact artifact cleanup remains pending.")
			World.assert_logged(world, "error",
				"package installer completion: exact installer mount detach failed for '/Volumes/Karabiner Test': detach refused.")
			local owner = world.onboarding._install_owner
			helpers.assert_eq(owner.stage, "failed")
			helpers.assert_eq(owner.cleanup_debt.pending, true)
			helpers.assert_eq(owner.cleanup_debt.mount_point, "/Volumes/Karabiner Test")
			world.calls.fire_next_timer()
			helpers.assert_eq(detaches(world), 2, "the eject is tried again by itself")
			helpers.assert_nil(world.onboarding._install_owner)
			helpers.assert_eq(#world.outcomes, 1)
		end)
	end)
end)





-- ========================================
-- ========================================
-- ======= 3/ A Task Does Not Start =======
-- ========================================
-- ========================================

helpers.describe("karabiner install failures: tasks", function()
	local STAGES = {
		{ "download", "Download failed: ", "Karabiner installer download" },
		{ "checksum", "SHA-256 verification failed: ", "Karabiner installer checksum" },
		{ "mount", "Mount failed: ", "Karabiner installer DMG mount" },
		{ "install", "Installation failed: ", "Karabiner package install" },
	}

	--- Brings an install to the point where the next stage is started.
	local function reach(world, stage)
		World.install(world)
		for _, case in ipairs(STAGES) do
			if case[1] == stage then return end
			World.succeed(world, case[1])
		end
	end

	helpers.it("names the stage whose task macOS refused to create", function()
		for _, case in ipairs(STAGES) do
			World.run({}, function(world)
				local new, count = hs.task.new, 0
				hs.task.new = function(...)
					count = count + 1
					if STAGES[count][1] == case[1] then return nil end
					return new(...)
				end
				reach(world, case[1])
				assert_failed(world, case[2] .. "Failed to create " .. case[1] .. " task.")
				local core = World.level(world.all_lines, "error")[1]
				helpers.assert_eq(core, "error|core.process.adapters.task_lifecycle|" .. case[3]
					.. " task creation returned nil.")
			end)
		end
	end)

	helpers.it("names the stage whose task did not start, and forgets it", function()
		for _, case in ipairs(STAGES) do
			World.run({ start_results = { [case[1]] = { false } } }, function(world)
				reach(world, case[1])
				assert_failed(world, case[2] .. "Failed to start " .. case[1] .. " task.")
				helpers.assert_eq(World.level(world.all_lines, "error")[1],
					"error|core.process.adapters.task_lifecycle|" .. case[3] .. " task start was refused.")
				local count = #world.lines
				World.task(world, case[1]):complete(0, "", "")
				helpers.assert_eq(#world.outcomes, 1, "a late completion changes nothing")
				World.assert_last_line(world, "warn",
					"Duplicate " .. case[1] .. " completion ignored for installer epoch 1.")
				helpers.assert_eq(#world.lines, count + 1)
			end)
		end
	end)

	helpers.it("drops a completion delivered by a task that then refuses to start", function()
		World.run({ start_results = { download = { false } }, complete_on_start_stages = { download = true } }, function(world)
			World.install(world)
			assert_failed(world, "Download failed: Failed to start download task.")
			helpers.assert_eq(#world.calls.tasks, 1)
		end)
	end)
end)
