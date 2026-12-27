--- tests/unit/keyboard/engine/generator_deploy/test_generator_deploy_write.lua

--- ==============================================================================
--- MODULE: Generator Deploy Write
--- DESCRIPTION:
--- The two writers: conditional on the bytes read, which never retries, and plain,
--- which creates the missing folder once; and the copy of a file.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.generator_deploy.world")
local DST = "/home/user's/karabiner.json"
local PARENT_QUOTED = "'/home/user'\\''s'"

--- Records the commands run, each answered with the given output and status.
local function commands(fixture, output, code, effect)
	local run = {}
	fixture.replace(_G.hs, "execute", function(command)
		run[#run + 1] = command
		if effect then effect() end
		return output, code == 0, "exit", code
	end)
	return run
end

--- Runs deploy_string on a cleared log.
local function deploy(fixture, dst, expected)
	fixture.log = {}
	return { fixture.Generator.deploy_string("bytes", dst, expected) }
end

--- Both hints the log gives when nothing could be written.
local function abandoned(dst, folder)
	return {
		"Deploy aborted — cannot open destination for writing: " .. dst .. ".",
		"Tip: if '" .. dst .. "' is a Finder alias, replace it with a Unix symlink:",
		"  ln -sfn /real/karabiner/dir '" .. folder .. "'",
	}
end

helpers.describe("Generator.deploy_string", function()
	helpers.it("writes once when the destination accepts it", function()
		World.run(function(fixture)
			local run = commands(fixture, "", 0)
			helpers.assert_eq(deploy(fixture, DST), { true, "ok" })
			helpers.assert_eq(deploy(fixture, DST, { status = "ok", content = "bytes" }), { true, "ok" })
			helpers.assert_eq({ fixture.file_writes[1].method, fixture.file_writes[2].method },
				{ "write", "write_if_unchanged" })
			helpers.assert_eq(run, {}, "no command is run for a folder that exists")
			helpers.assert_eq(fixture.lines("trace"), { "Deploy: writing 5 byte(s) → '" .. DST .. "'…" })
			helpers.assert_eq(fixture.lines("done"), { "Deploy S1 (direct write) succeeded: '" .. DST .. "'." })
			helpers.assert_eq(fixture.lines("debug"), {})
			helpers.assert_eq(fixture.lines("error"), {})
		end)
	end)

	helpers.it("never retries over a source that changed", function()
		World.run(function(fixture)
			local run = commands(fixture, "", 0)
			fixture.file_data[DST] = "edited by the user"
			helpers.assert_eq(deploy(fixture, DST, { status = "absent" }), { false, "source changed before publication" })
			helpers.assert_eq(fixture.lines("error"), { "Deploy aborted — conditional publication refused for '"
				.. DST .. "': source changed before publication." })
			fixture.replace(fixture.files, "write_if_unchanged", function() return "yes" end)
			helpers.assert_eq(deploy(fixture, DST, { status = "absent" }), { false, "source changed before publication" })
			fixture.files.write_if_unchanged = function() return false, "disk full" end
			helpers.assert_eq(deploy(fixture, DST, { status = "absent" }), { false, "disk full" })
			helpers.assert_eq(run, {})
			helpers.assert_eq(fixture.file_data[DST], "edited by the user")
		end)
	end)

	helpers.it("says which writer is missing", function()
		World.run(function(fixture)
			for _, case in ipairs({
				{ "write_if_unchanged", "conditional filesystem writer is unavailable", { status = "absent" } },
				{ "write", "filesystem writer is unavailable" },
			}) do
				fixture.replace(fixture.files, case[1], nil)
				helpers.assert_eq(deploy(fixture, DST, case[3]), { false, case[2] })
				helpers.assert_eq(fixture.lines("error"), { "Deploy aborted — " .. case[2] .. "." })
			end
			helpers.assert_eq(fixture.file_writes, {})
		end)
	end)

	helpers.it("hands the plain writer the path and the bytes alone", function()
		World.run(function(fixture)
			local received
			fixture.replace(fixture.files, "write", function(...)
				received = table.pack(...)
				return true
			end)
			helpers.assert_eq(deploy(fixture, DST, nil), { true, "ok" })
			helpers.assert_eq(received, { n = 2, DST, "bytes" })
		end)
	end)

end)

helpers.describe("Generator.deploy_string in a missing folder", function()
	helpers.it("creates the missing folder once and writes again", function()
		World.run(function(fixture)
			fixture.write_succeeds = false
			local run = commands(fixture, "created \n", 0, function() fixture.write_succeeds = true end)
			helpers.assert_eq(deploy(fixture, DST), { true, "ok" })
			helpers.assert_eq(run, { "/bin/mkdir -p " .. PARENT_QUOTED .. " 2>&1" })
			helpers.assert_eq(fixture.file_data[DST], "bytes")
			helpers.assert_eq(fixture.lines("debug"), {
				"Deploy S1 failed — destination not directly writable: '" .. DST .. "'.",
				"Deploy S2 mkdir -p rc=0: created",
			})
			helpers.assert_eq(fixture.lines("done"), { "Deploy S2 (mkdir + write) succeeded: '" .. DST .. "'." })
			helpers.assert_eq(fixture.lines("error"), {})
		end)
	end)

	helpers.it("explains a destination that stays closed", function()
		World.run(function(fixture)
			fixture.write_succeeds = false
			local run = commands(fixture, nil, 1)
			helpers.assert_eq(deploy(fixture, DST), { false, "cannot open destination for writing: " .. DST })
			helpers.assert_eq(#run, 1)
			helpers.assert_eq(#fixture.file_writes, 2)
			helpers.assert_eq(fixture.lines("debug"), {
				"Deploy S1 failed — destination not directly writable: '" .. DST .. "'.",
				"Deploy S2 mkdir -p rc=1: ",
				"Deploy S2 failed — still not writable after mkdir: '" .. DST .. "'.",
			})
			helpers.assert_eq(fixture.lines("error"), abandoned(DST, "/home/user's"))
			helpers.assert_eq(deploy(fixture, "karabiner.json"),
				{ false, "cannot open destination for writing: karabiner.json" })
			helpers.assert_eq(#run, 1, "a bare name has no folder to create")
			helpers.assert_eq(fixture.lines("error"), abandoned("karabiner.json", "karabiner.json"))
		end)
	end)
end)

helpers.describe("Generator.deploy_file", function()
	helpers.it("copies the source, whatever the destination held", function()
		World.run(function(fixture)
			fixture.file_data["/built.json"], fixture.file_data[DST] = "built", "previous"
			helpers.assert_eq({ fixture.Generator.deploy_file("/built.json", DST) }, { true, "ok" })
			helpers.assert_eq(fixture.file_data[DST], "built")
			helpers.assert_eq(fixture.lines("trace")[1], "Deploy: '/built.json' → '" .. DST .. "'…")
			helpers.assert_eq(fixture.lines("debug"), { "Deploy: read 5 byte(s) from source." })
		end)
	end)

	helpers.it("leaves the destination alone when the source is missing", function()
		World.run(function(fixture)
			fixture.file_data[DST] = "previous"
			helpers.assert_eq({ fixture.Generator.deploy_file("/missing.json", DST) },
				{ false, "source file not found: /missing.json" })
			helpers.assert_eq(fixture.lines("error"), { "Deploy aborted — source not readable: '/missing.json'." })
			helpers.assert_eq(fixture.file_data[DST], "previous")
		end)
	end)

	helpers.it("names the physical key log it asks Karabiner to append to", function()
		World.run(function(fixture)
			helpers.assert_eq(fixture.Generator.KE_PHYSICAL_KC_LOG, 
				package.loaded["settings.engine.paths"].get_config_dir() .. "/metrics/karabiner_kc.log")
		end)
	end)
end)
