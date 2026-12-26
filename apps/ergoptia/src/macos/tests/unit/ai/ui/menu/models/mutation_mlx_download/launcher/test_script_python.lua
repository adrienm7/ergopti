--- tests/unit/ai/ui/menu/models/mutation_mlx_download/launcher/test_script_python.lua

--- ==============================================================================
--- MODULE: MLX Download Python Script
--- DESCRIPTION:
--- Runs the Python downloader against fake Hugging Face modules, and reads the
--- sizes and counts it reports, its messages and its exit file.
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
local SCANNED = "exit file False waits [2, 2]\n"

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

--- Fake Hugging Face client: it holds the size watcher between two scans, so the
--- cache never changes under a scan, and reports whether the watcher ended.
local HUB = [=[
import atexit, os, sys, threading

_paused = threading.Event()
_resume = threading.Event()
_waits = []
_real_wait = threading.Event.wait

def _wait(self, timeout=None):
    if threading.current_thread() is threading.main_thread():
        return _real_wait(self, timeout)
    _waits.append(timeout)
    _paused.set()
    _real_wait(_resume, 10)
    _resume.clear()
    return self.is_set()

threading.Event.wait = _wait

def _after_scan():
    _real_wait(_paused, 10)
    _paused.clear()

@atexit.register
def _report_watcher():
    watchers = [t for t in threading.enumerate() if t is not threading.main_thread()]
    _resume.set()
    for watcher in watchers:
        watcher.join(1)
    print("watcher alive", any(w.is_alive() for w in watchers), flush=True)

def snapshot_download(repo, max_workers=None):
    exit_file = os.path.join(os.environ["FAKE_ROOT"], "download.log.exit")
    blobs = os.path.expanduser("~/.cache/huggingface/hub/models--org--model-b/blobs")
    _after_scan()
    print("call", repo, max_workers, "transport", os.environ.get("TRANSPORT"), "trust", os.environ.get("TRUST"), flush=True)
    print("own group", os.getpgrp() == os.getpid(), "watcher daemon", [t.daemon for t in threading.enumerate()][1:], flush=True)
    os.makedirs(blobs, exist_ok=True)
    if os.path.islink(os.path.join(blobs, "oldlink")):
        os.unlink(os.path.join(blobs, "oldlink"))
    for name, size in (("new1", 7), ("new2", 5), ("half.incomplete", 90), ("x.lock", 3), ("empty", 0), ("zero", 2), ("oldlink", 1)):
        with open(os.path.join(blobs, name), "w") as f:
            f.write("x" * size)
    os.symlink(os.path.join(blobs, "new1"), os.path.join(blobs, "link"))
    if os.environ.get("LIST_ERROR"):
        def _refuse(path):
            raise OSError("listing refused")
        os.listdir = _refuse
    _resume.set()
    _after_scan()
    print("exit file", os.path.exists(exit_file), "waits", _waits, flush=True)
    if os.environ.get("HUB_ERROR"):
        raise RuntimeError(os.environ["HUB_ERROR"])
    if os.environ.get("HUB_EXIT"):
        sys.exit(5)
]=]

--- Fake certificate module; it can also make one cached blob unreadable.
local TRUST = [=[
import os

def inject_into_ssl():
    os.environ["TRUST"] = "injected"

_getsize = os.path.getsize

def _guarded(path):
    if os.environ.get("SIZE_ERROR") and path.endswith("/old"):
        raise OSError("size refused")
    return _getsize(path)

os.path.getsize = _guarded
]=]

--- Runs the Python downloader against the fake client.
--- @param root string Scratch folder.
--- @param environment string|nil Extra variables.
--- @param plan_transport boolean|nil False for the environment-driven client.
--- @return number code
--- @return string output Standard output, error included.
local function download(root, environment, plan_transport)
	local _, downloader = generate({}, root, function(world)
		if plan_transport == false then world.on.transport = "false" end
	end)
	local modules = root .. "/modules"
	eq(shell("/bin/mkdir -p " .. quote(modules .. "/first")), 0)
	write(modules .. "/huggingface_hub.py", HUB)
	write(modules .. "/truststore.py", TRUST)
	-- The native transport folder comes first on the import path: a module of the
	-- same name further down must lose to it.
	write(modules .. "/managed_http.py", "raise RuntimeError('the wrong transport was imported')\n")
	write(modules .. "/first/managed_http.py",
		"import os\ndef install_huggingface_transport(): os.environ['TRANSPORT'] = 'native'\n")
	local source = read(downloader)
	local native = helpers.driver_root():gsub("/$", "") .. "/core/network/adapters"
	if plan_transport ~= false then
		local start, stop = source:find('"' .. native .. '"', 1, true)
		helpers.assert_not_nil(start, "the downloader imports the driver's own network folder")
		source = source:sub(1, start) .. modules .. "/first" .. source:sub(stop)
		write(downloader, source)
	else
		eq(source:find("managed_http", 1, true), nil)
	end
	local code = shell("cd / && HOME=" .. quote(root .. "/home") .. " FAKE_ROOT=" .. quote(root)
		.. " PYTHONDONTWRITEBYTECODE=1 PYTHONIOENCODING=utf-8 PYTHONPATH=" .. quote(modules)
		.. " " .. (environment or "") .. " python3 -u " .. quote(downloader)
		.. " > " .. quote(root .. "/out") .. " 2>&1")
	return code, read(root .. "/out")
end

--- What the fake client prints when it is called, then after its second scan.
local CALLED = "call org/model-b 8 transport native trust injected\nown group True watcher daemon [True]\n"





-- ====================================
-- ====================================
-- ======= 1/ Python Downloader =======
-- ====================================
-- ====================================

helpers.describe("MLX Python downloader script", function()
	helpers.it("downloads through the native transport and reports size and finished files", function()
		in_scratch(function(root)
			local old = cache_file(root, "blobs/old", "0123456789")
			cache_file(root, "blobs/zero", "")
			eq(shell("/bin/ln -s " .. quote(old) .. " " .. quote((old:gsub("old$", "oldlink")))), 0)
			local code, output = download(root)
			eq(code, 0, output)
			eq(output, "__BYTES__:10\n__FILECOUNT__:0\n" .. CALLED
				.. "__BYTES__:118\n__FILECOUNT__:4\n" .. SCANNED .. "Terminé !\nwatcher alive False\n")
			eq(read(root .. "/download.log.exit"), "0", "the exit file proves the success")
		end)
	end)

	helpers.it("keeps counting when a blob cannot be measured", function()
		in_scratch(function(root)
			cache_file(root, "blobs/old", "0123456789")
			local code, output = download(root, "SIZE_ERROR=1")
			eq(code, 0, output)
			eq(output, "__BYTES__:0\n__FILECOUNT__:0\n" .. CALLED
				.. "__BYTES__:108\n__FILECOUNT__:4\n" .. SCANNED .. "Terminé !\nwatcher alive False\n")
		end)
	end)

	helpers.it("reports a scan that fails and scans again", function()
		in_scratch(function(root)
			local code, output = download(root, "LIST_ERROR=1")
			eq(code, 0, output)
			eq(output, "__BYTES__:0\n__FILECOUNT__:0\n" .. CALLED
				.. "__BYTES__:108\n__BYTES__:ERROR:listing refused\n" .. SCANNED
				.. "Terminé !\nwatcher alive False\n")
		end)
	end)

	helpers.it("still ends cleanly when the exit file cannot be written", function()
		in_scratch(function(root)
			eq(shell("/bin/mkdir " .. quote(root .. "/download.log.exit")), 0)
			local code, output = download(root)
			eq(code, 0, output)
			helpers.assert_contains(output, "exit file True waits [2, 2]\nTerminé !\nwatcher alive False\n")
		end)
	end)

	helpers.it("leaves the client to the exported relay when the transport is not managed", function()
		in_scratch(function(root)
			local code, output = download(root, nil, false)
			eq(code, 0, output)
			helpers.assert_contains(output, "call org/model-b 8 transport None trust injected\n")
		end)
	end)

	helpers.it("explains a gated model, whichever way the refusal is worded", function()
		for _, refusal in ipairs({ "error 401", "error 403", "Gated repo", "UNAUTHORIZED" }) do
			in_scratch(function(root)
				local code, output = download(root, "HUB_ERROR=" .. quote(refusal))
				eq(code, 1)
				eq(output:sub(select(2, output:find(SCANNED, 1, true)) + 1), "\n❌ ERREUR : Ce modèle est PRIVÉ (Gated) par son créateur.\n"
					.. "Pour le télécharger, vous devez :\n"
					.. "1. Créer un compte sur HuggingFace.co et accepter les conditions du modèle.\n"
					.. "2. Dans le menu LLM, utilisez le bouton : 🔑 Connexion HuggingFace.\n"
					.. "   Option manuelle: huggingface-cli login\nwatcher alive False\n")
				eq(read(root .. "/download.log.exit"), "1")
			end)
		end
	end)

	helpers.it("prints the traceback of any other failure", function()
		in_scratch(function(root)
			local code, output = download(root, "HUB_ERROR='disk on fire'")
			eq(code, 1)
			helpers.assert_contains(output, "\n\n--- ERREUR HUGGINGFACE ---\nTraceback (most recent call last):\n")
			helpers.assert_contains(output, "RuntimeError: disk on fire\nwatcher alive False\n")
			eq(output:find("PRIV", 1, true), nil)
			eq(read(root .. "/download.log.exit"), "1")
		end)
	end)
end)

helpers.describe("MLX Python downloader script, part 2", function()
	helpers.it("writes a failure exit file when the interpreter leaves early", function()
		in_scratch(function(root)
			local code, output = download(root, "HUB_EXIT=1")
			eq(code, 5, output)
			eq(read(root .. "/download.log.exit"), "1")
		end)
	end)

	helpers.it("names a dependency that does not import", function()
		in_scratch(function(root)
			download(root)
			os.remove(root .. "/download.log.exit")
			write(root .. "/modules/huggingface_hub.py", "raise ImportError('half installed')\n")
			local code = shell("HOME=" .. quote(root .. "/home") .. " PYTHONPATH=" .. quote(root .. "/modules")
				.. " python3 -u " .. quote(root .. "/download.py") .. " > " .. quote(root .. "/out") .. " 2>&1")
			local output = read(root .. "/out")
			eq(code, 1)
			helpers.assert_contains(output, "--- ERREUR DEPENDANCES ---\nTraceback (most recent call last):\n")
			eq(output:sub(-#"ImportError: half installed\n"), "ImportError: half installed\n", "nothing runs after it")
			eq(read(root .. "/download.log.exit"), "1")
		end)
	end)
end)
