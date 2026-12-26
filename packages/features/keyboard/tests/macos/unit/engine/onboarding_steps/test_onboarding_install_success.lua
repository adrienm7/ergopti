--- tests/unit/keyboard/engine/onboarding_steps/test_onboarding_install_success.lua

--- ==============================================================================
--- MODULE: Karabiner Install From Download To Package
--- DESCRIPTION:
--- Pins a whole successful run of keyboard/engine/runtime/onboarding.lua: every
--- command and its arguments, what the user is told, and the log it leaves, with
--- and without a verified download in the cache.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.onboarding_steps.karabiner_onboarding_world")

local PARTIAL = World.CACHE_PATH .. ".ID-1.part"
local VOLUME = "/Volumes/Karabiner Test"

--- The executable and arguments of each task, as one line each.
--- @param world table Scenario world.
--- @return table commands
local function task_lines(world)
	local out = {}
	for index, task in ipairs(world.calls.tasks) do
		out[index] = task.executable .. " " .. table.concat(task.args, " ")
	end
	return out
end

--- Prefixes log messages with the installer's tag.
--- @param messages table "level|message" strings.
--- @return table lines
local function tagged(messages)
	local out = {}
	for index, text in ipairs(messages) do out[index] = text:gsub("|", "|" .. World.TAG .. "|", 1) end
	return out
end

local INSTALL_LINES = {
	"trace|Mounting DMG…",
	"done|Mounted at '" .. VOLUME .. "'.",
	"info|Running pkg installer; admin prompt expected.",
	"debug|package installer completion: exact installer mount detached from '" .. VOLUME .. "'.",
	"success|Karabiner-Elements installed.",
}

--- Appends the lines every installed package leaves.
--- @param messages table Lines before the mount.
--- @return table lines
local function until_installed(messages)
	table.move(INSTALL_LINES, 1, #INSTALL_LINES, #messages + 1, messages)
	return tagged(messages)
end

helpers.describe("karabiner install: from the download", function()
	helpers.it("runs each stage once, in order, with its exact command", function()
		World.run({}, function(world)
			World.advance(world, "install"):complete(0, "", "")
			helpers.assert_eq(task_lines(world), {
				'/bin/sh -c exec /usr/bin/curl "$@" KARABINER-DMG -L --fail --silent --show-error --proto =https --output '
					.. PARTIAL .. " https://example.invalid/Karabiner-Elements.dmg",
				"/usr/bin/shasum -a 256 " .. PARTIAL,
				"/usr/bin/hdiutil attach -nobrowse " .. World.CACHE_PATH,
				'/usr/bin/osascript -e do shell script "/usr/sbin/installer -pkg " & quoted form of "' .. VOLUME
					.. '/Karabiner-Elements.pkg" & " -target /" with administrator privileges',
			})
			helpers.assert_eq(world.commands, { "/bin/mkdir -p '/cache/'", "/bin/ls '" .. VOLUME .. "' 2>&1",
				"/usr/bin/hdiutil detach '" .. VOLUME .. "' 2>/dev/null" })
			helpers.assert_eq(world.calls.renames, { { source = PARTIAL, destination = World.CACHE_PATH } })
			helpers.assert_eq(world.outcomes, { { true } })
			helpers.assert_eq(world.notices, { { "karabiner.downloading", "info" }, { "karabiner.installing", "info" } })
		end)
	end)

	helpers.it("logs each stage", function()
		World.run({}, function(world)
			World.advance(world, "install"):complete(0, "", "")
			local errors = World.level(world.lines, "error")
			helpers.assert_eq(errors, {})
			helpers.assert_eq(world.lines, until_installed({
				"start|Installing Karabiner-Elements (cache='" .. World.CACHE_PATH .. "')…",
				"debug|Cache miss: '" .. World.CACHE_PATH .. "'.",
				"start|Downloading KE DMG (~46 MB) from https://example.invalid/Karabiner-Elements.dmg…",
				"success|Download complete.",
				"start|Verifying SHA-256…",
				"success|SHA-256 verified.",
			}))
		end)
	end)

	helpers.it("names the running stage and keeps its task until it ends", function()
		World.run({}, function(world)
			World.install(world)
			local owner = world.onboarding._install_owner
			for _, stage in ipairs({ "download", "checksum", "mount", "install" }) do
				local task = World.task(world, stage)
				helpers.assert_eq(owner.stage, stage)
				helpers.assert_eq(owner.tasks, { [task] = stage })
				helpers.assert_eq(world.onboarding._active_tasks, { [task] = true })
				World.succeed(world, stage)
				helpers.assert_nil(world.onboarding._active_tasks[task], stage)
				helpers.assert_nil(owner.tasks[task], stage)
			end
			helpers.assert_eq(owner.stage, "complete")
			helpers.assert_eq(owner.cleanup_debt.pending, false)
			helpers.assert_nil(owner.mount_point)
			helpers.assert_nil(owner.unique_partial)
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)

	helpers.it("waits for nothing: every stage may end as it starts", function()
		World.run({ complete_on_start = true }, function(world)
			helpers.assert_eq(World.install(world), true)
			helpers.assert_eq(world.outcomes, { { true } })
			helpers.assert_eq(#world.calls.tasks, 4)
			helpers.assert_eq(world.onboarding._active_tasks, {})
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)

	helpers.it("runs without anyone waiting for the outcome", function()
		World.run({ complete_on_start = true }, function(world)
			helpers.assert_eq(world.onboarding.install_karabiner_elements(), true)
			helpers.assert_eq(World.level(world.lines, "error"), {})
			helpers.assert_nil(world.onboarding._install_owner)
		end)
	end)
end)

helpers.describe("karabiner install: from the cache", function()
	helpers.it("verifies a cached DMG, then installs it without a download", function()
		World.run({ files = { [World.CACHE_PATH] = true } }, function(world)
			World.install(world)
			World.succeed(world, "checksum")
			World.succeed(world, "mount")
			World.succeed(world, "install")
			helpers.assert_eq(task_lines(world)[1], "/usr/bin/shasum -a 256 " .. World.CACHE_PATH)
			helpers.assert_eq(#world.calls.tasks, 3)
			helpers.assert_eq(world.notices, { { "karabiner.installing", "info" } })
			helpers.assert_eq(world.outcomes, { { true } })
			helpers.assert_eq(world.lines, until_installed({
				"start|Installing Karabiner-Elements (cache='" .. World.CACHE_PATH .. "')…",
				"debug|Cache hit, verifying SHA-256 before installer use.",
				"info|Cached DMG SHA-256 verified; download skipped.",
			}))
		end)
	end)

	helpers.it("downloads again over a cached DMG that does not verify", function()
		World.run({ files = { [World.CACHE_PATH] = true } }, function(world)
			World.install(world)
			World.task(world, "checksum"):complete(0, "abc  cached.dmg\n", "")
			World.assert_logged(world, "warn", "Cached DMG hash mismatch (expected=" .. World.TEST_SHA
				.. " actual=abc) — redownloading.")
			helpers.assert_eq(world.outcomes, {})
			World.succeed(world, "download")
			World.succeed(world, "checksum")
			helpers.assert_eq(#World.tasks_for_stage(world.calls, "mount"), 1)
		end)
	end)

	helpers.it("deletes the DMGs of earlier pins once the pinned one is verified", function()
		World.run({ files = { [World.CACHE_PATH] = true } }, function(world)
			local retired
			world.onboarding.retire_superseded_dmgs = function(manifest, path) retired = { manifest.file_name, path } end
			World.install(world)
			helpers.assert_nil(retired, "nothing is deleted before the check")
			World.succeed(world, "checksum")
			helpers.assert_eq(retired, { "Karabiner-Elements.dmg", World.CACHE_PATH })
		end)
	end)

	helpers.it("never takes an empty path for a cached DMG", function()
		World.run({}, function(world)
			World.install(world)
			world.files[""] = true
			helpers.assert_eq(world.onboarding.ensure_dmg_cached({ sha256 = World.TEST_SHA, source_url = "https://x", bytes = 1 },
				"", function() end), true)
			World.assert_logged(world, "debug", "Cache miss: ''.")
		end)
	end)
end)

helpers.describe("karabiner install: reading a stage's answer", function()
	helpers.it("compares the digest whatever its case and shasum's backslash", function()
		for _, output in ipairs({ World.TEST_SHA:upper() .. "  x\n", "\\" .. World.TEST_SHA .. "  a\\\\b\n" }) do
			World.run({}, function(world)
				World.advance(world, "checksum"):complete(0, output, "")
				helpers.assert_eq(#World.tasks_for_stage(world.calls, "mount"), 1, output)
			end)
		end
		World.run({}, function(world)
			world.onboarding.load_manifest = function()
				return { file_name = "K.dmg", sha256 = World.TEST_SHA:upper(), source_url = "https://x", version = "1", bytes = 1 }
			end
			World.advance(world, "checksum")
			World.succeed(world, "checksum")
			helpers.assert_eq(#World.tasks_for_stage(world.calls, "mount"), 1, "an upper-case pin")
		end)
	end)

	helpers.it("takes the last volume hdiutil names and the first package in it", function()
		World.run({ answers = { ["/bin/ls "] = { "readme.pkg.txt\nB.pkg\nC.pkg\n", true } } }, function(world)
			World.advance(world, "mount"):complete(0,
				"/dev/disk9\tGUID\t\n/dev/disk9s1\tHFS\t/Volumes/One\t\n/dev/disk9s2\tHFS\t/Volumes/Two\n/dev/disk9s3\tfree\t\n", "")
			helpers.assert_eq(world.commands[2], "/bin/ls '/Volumes/Two' 2>&1")
			helpers.assert_true(World.task(world, "install").args[2]:find('"/Volumes/Two/B.pkg"', 1, true) ~= nil)
		end)
	end)

	helpers.it("needs no cache folder for a path without one", function()
		World.run({}, function(world)
			World.install(world)
			local before = #world.commands
			world.onboarding.ensure_dmg_cached({ sha256 = World.TEST_SHA, source_url = "https://x", bytes = 1 },
				"alone.dmg", function() end)
			helpers.assert_eq(#world.commands, before, "no folder is created")
			helpers.assert_eq(World.argument_after(World.task(world, "download").args, "--output"), "alone.dmg.ID-2.part")
		end)
	end)
end)
