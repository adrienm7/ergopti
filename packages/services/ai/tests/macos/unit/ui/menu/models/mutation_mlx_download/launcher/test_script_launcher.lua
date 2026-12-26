--- tests/unit/ai/ui/menu/models/mutation_mlx_download/launcher/test_script_launcher.lua

--- ==============================================================================
--- MODULE: MLX Download Launcher Script
--- DESCRIPTION:
--- Runs the bash launcher the downloader writes, with a fake interpreter in a
--- scratch home, and reads what it did: its exit code, its output, the detached
--- process it left and the cache it cleaned.
--- ==============================================================================

local helpers = require("tests.helpers")
local scratch = require("tests.support.ai.models_mutation.downloads.mlx_download_scratch")
local quote = require("core.text.engine.utils_core").shell_quote
local eq = helpers.assert_eq
local read = scratch.read
local write = scratch.write
local shell = scratch.shell
local in_scratch = scratch.in_scratch
local generate = scratch.generate

--- Fake interpreter: its import probe answers what the test left beside it, and
--- its download run records its arguments and the environment it received.
local INTERPRETER = [=[#!/bin/sh
here="$(/usr/bin/dirname "$0")"
if [ "$1" = "-c" ]; then
	printf '%s\n' "$2" > "$here/probe"
	[ -f "$here/import_error" ] || exit 0
	/bin/cat "$here/import_error"
	echo "on stderr" >&2
	exit 3
fi
echo "$PATH" > "$here/path"
echo "$HF_HUB_DISABLE_SYMLINKS_WARNING $PYTHONUNBUFFERED $HF_HUB_DISABLE_XET $HF_HUB_ENABLE_HF_TRANSFER" > "$here/env"
echo "$PRELUDE" >> "$here/env"
echo "downloading"
echo "warning" >&2
echo "$$ $*" > "$here/argv.part"
/bin/mv "$here/argv.part" "$here/argv"
]=]

--- Runs the launcher of one download in a scratch home.
--- @param root string Scratch folder.
--- @return number code Exit code.
--- @return string output Standard output and error.
local function launch(root)
	local launcher = generate({ python = root .. "/python" }, root, function(world)
		world.on.prelude = function() return "export PRELUDE=admitted", nil end
	end)
	eq(read(launcher):match("[^\n]*"), "#!/bin/bash", "the task launches the file itself, without a shell")
	local code = shell("/usr/bin/env -i HOME=" .. quote(root .. "/home") .. " PATH=/usr/bin:/bin /bin/bash "
		.. quote(launcher) .. " > " .. quote(root .. "/out") .. " 2>&1")
	-- The detached interpreter outlives the launcher: its last write ends the run.
	for _ = 1, 200 do
		if code ~= 0 or read(root .. "/argv") then break end
		shell("/bin/sleep 0.05")
	end
	return code, read(root .. "/out")
end

--- Installs the fake interpreter.
--- @param root string Scratch folder.
--- @param import_error string|nil Output of a failing import probe.
local function install_interpreter(root, import_error)
	write(root .. "/python", INTERPRETER)
	eq(shell("/bin/chmod +x " .. quote(root .. "/python")), 0)
	if import_error then write(root .. "/import_error", import_error) end
end

--- Creates one file of the model cache.
--- @param root string Scratch folder.
--- @param relative string Path below the model folder.
--- @param content string
--- @return string path
local function cache_file(root, relative, content)
	local path = root .. "/home/.cache/huggingface/hub/models--org--model-b/" .. relative
	eq(shell("/bin/mkdir -p " .. quote(path:match("^(.*)/"))), 0)
	write(path, content)
	return path
end





-- ================================
-- ================================
-- ======= 1/ Bash Launcher =======
-- ================================
-- ================================

helpers.describe("MLX download launcher script", function()
	helpers.it("starts the pinned interpreter detached and reports its PID", function()
		in_scratch(function(root)
			install_interpreter(root)
			local code, output = launch(root)
			eq(code, 0)
			local pid = output:match("\n__DLPID__:(%d+)\n$")
			helpers.assert_not_nil(pid, "the PID line closes the output: " .. output)
			eq(output, "Python utilisé: " .. root .. "/python\n"
				.. "Démarrage du téléchargement de org/model-b...\n__DLPID__:" .. pid .. "\n")
			eq(read(root .. "/argv"), pid .. " -u " .. root .. "/download.py\n",
				"the reported PID is the detached interpreter itself")
			eq(read(root .. "/download.log"), "downloading\nwarning\n", "both streams reach the log")
			eq(read(root .. "/env"), "1 1 1 0\nadmitted\n",
				"the Hugging Face settings and the network prelude reach the download")
			eq(read(root .. "/path"), "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin\n")
			eq(read(root .. "/probe"), "import huggingface_hub, truststore\n")
		end)
	end)

	helpers.it("refuses a missing interpreter with its own exit code", function()
		in_scratch(function(root)
			local code, output = launch(root)
			eq(code, 10)
			eq(output, "[MLX] ❌ venv introuvable : " .. root
				.. "/python — rechargez Hammerspoon (bootstrap auto)\n")
		end)
	end)

	helpers.it("prints the end of the interpreter's import error, then its own exit code", function()
		in_scratch(function(root)
			local lines = {}
			for index = 1, 20 do lines[index] = "trace " .. index end
			install_interpreter(root, table.concat(lines, "\n") .. "\n")
			local code, output = launch(root)
			eq(code, 11)
			eq(output, "Python utilisé: " .. root .. "/python\n"
				.. "[MLX] ❌ huggingface_hub/truststore manquants (import status 3) — relancez ensure-mlx-deps.sh\n"
				.. table.concat(lines, "\n", 6, 20) .. "\non stderr\n")
			eq(read(root .. "/argv"), nil, "no download starts")
		end)
	end)

	helpers.it("removes a cache that holds no finished weights", function()
		in_scratch(function(root)
			install_interpreter(root)
			local blob = cache_file(root, "blobs/abc", "part")
			cache_file(root, "snapshots/rev/model.safetensors", "")
			cache_file(root, "snapshots/rev/config.json", "{}")
			local code, output = launch(root)
			eq(code, 0)
			helpers.assert_contains(output, "\nCache incomplet détecté, nettoyage...\n")
			eq(read(blob), nil)
			eq(read(root .. "/home/.cache/huggingface/hub/models--org--model-b/snapshots/rev/config.json"), nil)
		end)
	end)

	for _, name in ipairs({ "model.safetensors", "pytorch_model.bin" }) do
		helpers.it("keeps a cache whose snapshot holds " .. name .. ", minus its partial files", function()
			in_scratch(function(root)
				install_interpreter(root)
				local weights = cache_file(root, "snapshots/rev/" .. name, "weights")
				local finished = cache_file(root, "blobs/abc", "whole")
				local partial = cache_file(root, "blobs/def.1.incomplete", "part")
				local outside = cache_file(root, "refs/main.incomplete", "kept")
				local code, output = launch(root)
				eq(code, 0)
				eq(output:find("Cache incomplet", 1, true), nil)
				eq(read(weights), "weights")
				eq(read(finished), "whole")
				eq(read(partial), nil, "a canceled partial file is lost space")
				eq(read(outside), "kept", "only the blobs folder is swept")
			end)
		end)
	end
end)
