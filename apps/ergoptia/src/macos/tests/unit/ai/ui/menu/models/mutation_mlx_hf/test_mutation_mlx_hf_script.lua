--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_script.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Login Script Mutation Guards
--- DESCRIPTION:
--- Runs the Python program handed to the login task under a real interpreter,
--- with the network, the developer tools and git replaced by recorders, and
--- asserts what it requests, writes, stores and reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local HARNESS = [==[
import io, os, ssl, stat, subprocess, sys, urllib.error, urllib.request, warnings

script, report, mode, token_line = sys.argv[1:5]
out = open(report, "w", encoding="utf-8")

def note(key, value):
    out.write(key + "=" + str(value).replace("\n", "\\n") + "\n")

context = object()
ssl.create_default_context = lambda: context

class Response:
    status = 200

def urlopen(request, **options):
    note("url", request.full_url)
    for name, value in sorted(request.header_items()):
        note("header", name + ": " + value)
    note("timeout", options.get("timeout"))
    note("context", options.get("context") is context)
    if mode in ("http401", "http200error"):
        raise urllib.error.HTTPError(request.full_url, 401 if mode == "http401" else 200,
                                     "refused", {}, None)
    if mode == "offline":
        raise OSError("network down")
    if mode == "status204":
        response = Response()
        response.status = 204
        return response
    return Response()

def stream(value):
    return {subprocess.DEVNULL: "devnull", subprocess.PIPE: "pipe"}.get(value, value)

def run(argv, **options):
    note("run", " ".join(argv))
    note("run_streams", "%s,%s" % (stream(options.get("stdout")), stream(options.get("stderr"))))
    note("run_timeout", options.get("timeout"))
    class Result:
        returncode = 2 if mode == "notools" else 0
    return Result()

class Popen:
    def __init__(self, argv, **options):
        note("popen", " ".join(argv))
        note("popen_streams", ",".join(str(stream(options.get(k))) for k in ("stdin", "stdout", "stderr")))
        note("popen_text", options.get("text"))
    def communicate(self, input=None, timeout=None):
        note("credential", input)
        note("credential_timeout", timeout)

urllib.request.urlopen = urlopen
subprocess.run = run
subprocess.Popen = Popen
os.umask(0o022)
os.environ.pop("PYTHONWARNINGS", None)
sys.stdin = io.StringIO(token_line + "\nsecond line\n")
captured_out, captured_err = io.StringIO(), io.StringIO()
real_out, real_err = sys.stdout, sys.stderr
sys.stdout, sys.stderr = captured_out, captured_err
code = "none"
with open(script, encoding="utf-8") as source:
    program = compile(source.read(), "hf_login", "exec")
with warnings.catch_warnings(record=True) as seen:
    warnings.simplefilter("always")
    try:
        exec(program, {"__name__": "__main__"})
    except SystemExit as stop:
        code = stop.code
    warnings.warn("probe")
    note("warnings", [str(entry.message) for entry in seen])
sys.stdout, sys.stderr = real_out, real_err
note("exit", code)
note("pythonwarnings", os.environ.get("PYTHONWARNINGS"))
note("stdout", captured_out.getvalue())
note("stderr", captured_err.getvalue())
path = os.path.join(os.path.expanduser("~"), ".huggingface", "token")
if os.path.exists(path):
    note("saved", open(path, encoding="utf-8").read())
    note("permissions", oct(stat.S_IMODE(os.stat(path).st_mode)))
out.close()
]==]

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

local function quote(text)
	return "'" .. text:gsub("'", "'\\''") .. "'"
end

--- The program the login task would run.
local function login_script()
	local script
	with(nil, function(fx)
		helpers.assert_eq(fx.obj._process_hf_token("hf_x", fx.on_done), true)
		script = fx.tasks[1].args[3]
	end)
	return script
end

--- Runs the program once and returns its report as key -> list of values.
--- @param mode string Behaviour of the replaced network and tools.
--- @param token string First stdin line.
--- @param existing_home boolean Whether HOME already holds the token folder.
local function execute(mode, token, existing_home)
	local root = helpers.temp_dir() .. "/hf-login-" .. tostring(os.time()) .. "-"
		.. tostring({}):match("0x(%x+)")
	-- A HOME two levels deep that does not exist yet: the script must create it all
	local home = root .. "/users/me"
	assert(os.execute("/bin/mkdir -p " .. quote(root)))
	if existing_home then assert(os.execute("/bin/mkdir -p " .. quote(home .. "/.huggingface"))) end
	write(root .. "/script.py", login_script())
	write(root .. "/harness.py", HARNESS)
	local ran = os.execute("HOME=" .. quote(home) .. " python3 -I " .. quote(root .. "/harness.py")
		.. " " .. quote(root .. "/script.py") .. " " .. quote(root .. "/report") .. " " .. quote(mode)
		.. " " .. quote(token))
	local report = {}
	local handle = io.open(root .. "/report", "rb")
	local text = handle and handle:read("*a") or ""
	if handle then handle:close() end
	assert(os.execute("/bin/rm -rf " .. quote(root)))
	assert(ran, "the harness failed")
	for key, value in text:gmatch("([%w_]+)=([^\n]*)") do
		report[key] = report[key] or {}
		table.insert(report[key], value)
	end
	return report, home
end

local function one(report, key)
	helpers.assert_eq(#(report[key] or {}), 1, key)
	return report[key][1]
end

local CREDENTIAL = "protocol=https\\nhost=huggingface.co\\nusername=oauth2config\\npassword=hf_secret\\n"

helpers.describe("MLX HuggingFace login program", function()
	helpers.it("validates the token, saves it privately and stores it for git", function()
		local report, home = execute("ok", "  hf_secret  ", false)
		helpers.assert_eq(one(report, "url"), "https://huggingface.co/api/whoami-v2")
		helpers.assert_eq(report.header,
			{ "Authorization: Bearer hf_secret", "User-agent: huggingface/hub" })
		helpers.assert_eq(one(report, "timeout"), "10")
		helpers.assert_eq(one(report, "context"), "True")
		helpers.assert_eq(one(report, "saved"), "hf_secret")
		helpers.assert_eq(one(report, "permissions"), "0o600")
		helpers.assert_eq(one(report, "run"), "/usr/bin/xcode-select -p")
		helpers.assert_eq(one(report, "run_streams"), "devnull,devnull")
		helpers.assert_eq(one(report, "run_timeout"), "5")
		helpers.assert_eq(one(report, "popen"), "/usr/bin/git credential-osxkeychain store")
		helpers.assert_eq(one(report, "popen_streams"), "pipe,pipe,pipe")
		helpers.assert_eq(one(report, "popen_text"), "True")
		helpers.assert_eq(one(report, "credential"), CREDENTIAL)
		helpers.assert_eq(one(report, "credential_timeout"), "5")
		helpers.assert_eq(one(report, "exit"), "0")
		helpers.assert_eq(one(report, "stdout"), "Connexion HuggingFace réussie\\n")
		helpers.assert_eq(one(report, "stderr"),
			"Token saved to " .. home .. "/.huggingface/token\\n")
		helpers.assert_eq(one(report, "warnings"), "[]", "warnings would reach the task output")
		helpers.assert_eq(one(report, "pythonwarnings"), "ignore")
	end)

	helpers.it("overwrites over an existing token folder", function()
		local report = execute("ok", "hf_secret", true)
		helpers.assert_eq(one(report, "exit"), "0")
		helpers.assert_eq(one(report, "saved"), "hf_secret")
	end)

	helpers.it("still succeeds without developer tools, and never runs git", function()
		local report = execute("notools", "hf_secret", false)
		helpers.assert_eq(one(report, "exit"), "0")
		helpers.assert_nil(report.popen)
		helpers.assert_true(one(report, "stderr"):find(
			"Note: Git credential save skipped: no developer tools for git\\n", 1, true) ~= nil)
	end)

	helpers.it("accepts a success status carried by an HTTP error", function()
		helpers.assert_eq(one(execute("http200error", "hf_secret", false), "exit"), "0")
	end)

	for mode, message in pairs({
		http401 = "Token validation failed: HTTP 401\\n",
		status204 = "Token validation failed: HTTP 204\\n",
		offline = "Erreur HuggingFace: network down\\n",
	}) do
		helpers.it("saves nothing when the server answers " .. mode, function()
			local report = execute(mode, "hf_secret", false)
			helpers.assert_eq(one(report, "exit"), "1")
			helpers.assert_eq(one(report, "stderr"), message)
			helpers.assert_nil(report.saved)
			helpers.assert_nil(report.popen)
		end)
	end

	helpers.it("validates a one-character token like any other", function()
		helpers.assert_eq(one(execute("ok", "x", false), "saved"), "x")
	end)

	helpers.it("refuses a blank stdin line without any request", function()
		local report = execute("ok", "   ", false)
		helpers.assert_eq(one(report, "exit"), "1")
		helpers.assert_eq(one(report, "stderr"), "Erreur: Token vide\\n")
		helpers.assert_nil(report.url)
		helpers.assert_nil(report.saved)
	end)
end)
