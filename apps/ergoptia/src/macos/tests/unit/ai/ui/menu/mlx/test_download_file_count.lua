--- tests/unit/ai/ui/menu/mlx/test_download_file_count.lua

--- ==============================================================================
--- MODULE: MLX Download File Count
--- DESCRIPTION:
--- The download window's "Files: N/total" figure counts finished files only.
--- snapshot_download fetches eight files at a time: a watcher that also counted
--- the in-progress .incomplete blobs, plus one, reached the total within seconds
--- and the figure then stood still for the whole download.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture_support = require("tests.support.ai.mlx_download_fixture")
local with_fixture = fixture_support.with_fixture

--- Returns the Python downloader the launcher path generated.
--- @param fixture table The MLX download fixture.
--- @return string script
local function generated_downloader(fixture)
	local script
	for path, content in pairs(fixture.controls.files) do
		if path:match("^/tmp/hs_mlx_dl_.*%.py$") then script = content end
	end
	helpers.assert_type(script, "string", "the Python downloader must be written")
	return script
end

helpers.describe("MLX download file count (mlx-file-count-live)", function()
	helpers.it("counts only finished blobs, never the in-progress .incomplete files", function()
		with_fixture({}, function(fixture)
			helpers.assert_eq(fixture.controls.pull(), true)
			local script = generated_downloader(fixture)
			local rule = script:match("def _finished_blob%(_fn%):\n([^\n]+)\n")
			helpers.assert_type(rule, "string", "the watcher must name its finished-blob rule")
			helpers.assert_true(rule:find("not _fn.endswith('.incomplete')", 1, true) ~= nil,
				"a blob still being written is not a downloaded file: " .. rule)
			helpers.assert_true(rule:find("not _fn.endswith('.lock')", 1, true) ~= nil,
				"a lock is not a downloaded file: " .. rule)
			local watcher = script:match("def _size_watcher%(%):\n(.-)\n_watcher = ")
			helpers.assert_type(watcher, "string", "the size watcher must be generated")
			helpers.assert_true(watcher:find("if _finished_blob(_fn) and _fn not in _initial_blobs:", 1, true) ~= nil,
				"the live count must apply the finished-blob rule to new blobs")
			helpers.assert_true(script:find("        if _finished_blob(_fn):\n", 1, true) ~= nil,
				"the pre-download snapshot must apply the same rule")
		end)
	end)

	helpers.it("emits the finished count itself, not the index of a file in progress", function()
		with_fixture({}, function(fixture)
			helpers.assert_eq(fixture.controls.pull(), true)
			local script = generated_downloader(fixture)
			local emitted = script:match("print%('__FILECOUNT__:' %+ str%(([^)]*)%)")
			helpers.assert_eq(emitted, "_done_blobs",
				"the marker must carry the finished count, the same figure as tqdm's N/total")
		end)
	end)

	helpers.it("clears what a cancelled download left, and keeps the finished files", function()
		local launcher
		with_fixture({}, function(fixture)
			helpers.assert_eq(fixture.controls.pull(), true)
			for path, content in pairs(fixture.controls.files) do
				if path:match("^/tmp/hs_mlx_dl_.*%.sh$") then launcher = content end
			end
		end)
		-- Run out of the fixture, whose files and processes are doubles.
		local cleaning = launcher:match('(HUB_DIR="$HOME.-)echo \'Démarrage')
		helpers.assert_type(cleaning, "string", "the launcher prepares the model cache before it starts")
		local model = cleaning:match('SNAP_DIR="$HUB_DIR/(.-)/snapshots"')
		local home, path = os.tmpname(), os.tmpname()
		os.remove(home)
		local cache = home .. "/.cache/huggingface/hub/" .. model
		local handle = assert(io.open(path, "w"))
		handle:write("set -e; export HOME='" .. home .. "'\n"
			.. "mkdir -p '" .. cache .. "/blobs' '" .. cache .. "/snapshots/c'\n"
			.. "echo x > '" .. cache .. "/blobs/done'; echo x > '" .. cache .. "/blobs/left.1a2b3c4d.incomplete'\n"
			.. "echo x > '" .. cache .. "/snapshots/c/one.safetensors'\n"
			.. cleaning .. "\n/bin/ls '" .. cache .. "/blobs'; /bin/rm -rf '" .. home .. "'\n")
		handle:close()
		local pipe = assert(io.popen("/bin/bash " .. path .. " 2>&1"))
		local left = pipe:read("*a")
		pipe:close()
		os.remove(path)
		helpers.assert_eq(left, "done\n", "only the unfinished file goes")
	end)
end)
