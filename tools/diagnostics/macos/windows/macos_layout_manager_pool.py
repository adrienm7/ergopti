# tools/diagnostics/macos/windows/macos_layout_manager_pool.py
"""Qualify the real LayoutManager using an explicit private source-pinned observer."""

import hashlib
import json
from pathlib import Path
import platform
import re
import secrets
import shutil
import time

import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "processes"))

import macos_owned_process as owner
from macos_webview_binding import exact, require, revision
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated path projection)

CONTRACT = "native.layout-manager-controller-pool"
OBSERVATION = "private source-pinned observer; read-only Lua upvalue inspection"
GC_SCOPE = "unmeasured; actual controller deliberately retained"
INPUT_SCOPE = "not attempted; no physical input, synthetic key or AppleEvent"
BUSINESS_SCOPE = "registry snapshot and refresh controlled; no TIS, install, select or network"
IDENTITY_SCOPE = "private read-only dispatch stack; raw native name and exact webView observed"
WEAK_SCOPE = "per-window lease receiver and domain; pooled dispatcher retained"
DEPENDENCIES = (
    "apps/ergoptia/src/macos/layouts/ui/layout_manager/init.lua",
    "apps/ergoptia/src/macos/core/ui/ui/webview_controller_pool.lua",
    "apps/ergoptia/src/macos/core/ui/ui/builder.lua",
    "apps/ergoptia/src/macos/core/ui/ui/webview_close_owner.lua",
    "apps/ergoptia/src/macos/core/events/timer_scheduler.lua",
    "apps/ergoptia/src/macos/core/timing/engine/deferred_work.lua",
    "apps/ergoptia/src/_shared/layouts/engine/manager_bridge.lua",
    "apps/ergoptia/src/macos/layouts/engine/registry/registry.lua",
    rel("lab.ui", "layout_manager/strings.json"),
    rel("lab.ui", "layout_manager/index.html"),
    rel("lab.ui", "layout_manager/script.js"),
    rel("lab.ui", "layout_manager/style.css"),
    rel("lab.ui", "host_bridge.js"),
)


def validate(result, pid, version, nonce, source_revision, architecture, source_digest):
    """Require all native observations and retain the private-observer qualification."""
    require(type(result) is dict, "LayoutManager receipt is not an object")
    require(
        result.get("status") == "ok",
        "LayoutManager observation failed: " + str(result.get("errors")),
    )
    fixed = {
        "schema_version": 1,
        "contract": CONTRACT,
        "observation": OBSERVATION,
        "native_identity": IDENTITY_SCOPE,
        "weak_scope": WEAK_SCOPE,
        "nonce": nonce,
        "source_revision": source_revision,
        "source_manifest_digest": source_digest,
        "pid": pid,
        "version": version,
        "arch": architecture,
        "status": "ok",
        "errors": [],
        "native_input": INPUT_SCOPE,
        "business_scope": BUSINESS_SCOPE,
        "ucc_userdata_gc": GC_SCOPE,
        "native_apis_unmodified": True,
        "business_ports_restored": True,
        "a_retired_before_b_open": True,
        "same_ucc_exact": True,
        "distinct_views": True,
        "a_refresh_count_unchanged": True,
    }
    require(
        result.keys() == fixed.keys() | {"product_timer_baseline", "product_timer_final", "a", "b"},
        "LayoutManager receipt schema differs",
    )
    for key, value in fixed.items():
        require(
            exact(result[key], value),
            "LayoutManager native identity or measurement differs: " + key,
        )
    require(architecture in ("arm64", "x86_64"), "LayoutManager architecture unsupported")
    baseline = result["product_timer_baseline"]
    require(type(baseline) is int and baseline >= 0, "LayoutManager timer baseline missing")
    require(
        type(result["product_timer_final"]) is int and result["product_timer_final"] == baseline,
        "LayoutManager product timer cleanup debt remains",
    )
    wanted = {
        "host_pid": pid,
        "visible_before": True,
        "native_policy_observed": True,
        "retained_before": True,
        "business_refreshes": 2,
        "javascript_completed": True,
        "ax_close_ack": True,
        "userdata_consumed": True,
        "receiver_collected": True,
        "domain_collected": True,
        "product_timer_retired": True,
    }
    for name in ("a", "b"):
        case = result[name]
        require(
            type(case) is dict and case.keys() == wanted.keys() | {"window_id", "native_message"},
            "LayoutManager case schema differs: " + name,
        )
        require(
            type(case["window_id"]) is int and case["window_id"] > 0,
            "LayoutManager native window identity missing",
        )
        for key, value in wanted.items():
            require(
                exact(case[key], value),
                "LayoutManager case observation differs: " + name + "." + key,
            )
        require(
            exact(
                case["native_message"],
                {
                    "name": "layout_manager_bridge",
                    "webview_type": "userdata",
                    "webview_exact": True,
                    "dispatcher_exact": True,
                    "message_parameter_observed": True,
                },
            ),
            "LayoutManager actual native message observation differs: " + name,
        )


def source_identity(repo):
    """Hash the concrete owners; the parent additionally freezes the complete driver/assets."""
    sources = {}
    for relative in DEPENDENCIES:
        path = repo / relative
        require(
            path.is_file() and not path.is_symlink(),
            "LayoutManager source unavailable: " + relative,
        )
        sources[relative] = hashlib.sha256(path.read_bytes()).hexdigest()
    encoded = json.dumps(sources, sort_keys=True, separators=(",", ":")).encode()
    return sources, hashlib.sha256(encoded).hexdigest()


def check_logs(output):
    """Reject actual native binding failures and retain every diagnostic byte."""
    for name in ("launch.stdout", "launch.stderr", "console.txt"):
        path = output / name
        require(
            path.is_file() and not path.is_symlink(),
            "LayoutManager native log missing: " + name,
        )
        require(
            path.stat().st_size <= 1024 * 1024,
            "LayoutManager native log exceeds its bound",
        )
        text = path.read_text(encoding="utf-8")
        require(
            re.search(
                r"\b(?:error|exception|ERRRUN)\b|NOREF/REFNIL|C stack overflow|\bNS\w*Exception\b|assertion failure",
                text,
                re.I,
            )
            is None,
            "LayoutManager native runtime failure in " + name,
        )


def supervise(
    group,
    output,
    version,
    nonce,
    source_revision,
    architecture,
    source_digest,
    unchanged,
    timeout=45,
):
    """Require the receipt from the live reserved child, then another live runloop interval."""
    deadline = time.monotonic() + timeout
    while True:
        require(
            group.observe_exit() is None,
            "LayoutManager native owner exited before observation",
        )
        path = output / "result.json"
        if path.exists():
            require(
                not path.is_symlink() and path.stat().st_size <= 32768,
                "LayoutManager result redirected or oversized",
            )
            captured = path.read_bytes()
            result = json.loads(captured)
            validate(
                result,
                group.process.pid,
                version,
                nonce,
                source_revision,
                architecture,
                source_digest,
            )
            check_logs(output)
            unchanged()
            time.sleep(0.5)
            require(
                group.observe_exit() is None,
                "LayoutManager native owner exited after receipt",
            )
            require(
                not path.is_symlink() and path.read_bytes() == captured,
                "LayoutManager result changed after observation",
            )
            check_logs(output)
            unchanged()
            return {
                "native_execution": "executed",
                "native_process_observed": True,
                "result": result,
            }
        require(
            time.monotonic() < deadline,
            "LayoutManager native observation exceeded its deadline",
        )
        time.sleep(0.05)


def validate_retirement(receipt):
    """An accepted receipt cannot erase live native-process or cleanup debt."""
    retired = receipt.get("native_owner")
    require(
        type(retired) is dict
        and retired.get("closed") is True
        and retired.get("reservation_lost") is False
        and retired.get("live_group_members") == []
        and type(retired.get("worker_pid")) is int
        and retired["worker_pid"] > 0
        and type(retired.get("group_id")) is int
        and retired["group_id"] == retired["worker_pid"],
        "LayoutManager native owner retirement incomplete",
    )
    require(
        receipt.get("status") == "ok"
        and receipt.get("native_execution") == "executed"
        and receipt.get("native_process_observed") is True
        and receipt.get("operation_error") is None
        and receipt.get("cleanup_errors") == [],
        "LayoutManager observation or cleanup incomplete",
    )
    return retired["worker_pid"]


def qualify(repo, executable, scratch, output, version, unchanged, observe_owned, native):
    """Use the existing disposable profile/exact process-group supervisor without a new workflow."""
    source_revision = revision(repo)
    architecture = platform.machine()
    require(
        architecture in ("arm64", "x86_64"),
        "LayoutManager native host architecture unavailable",
    )
    sources, source_digest = source_identity(repo)
    work, destination = scratch / "layout-manager-pool", output / "layout-manager-pool"
    work.mkdir(mode=0o700)
    destination.mkdir(mode=0o700)
    module = work / "macos_layout_manager_pool.lua"
    shutil.copyfile(Path(__file__).with_suffix(".lua"), module)
    observer = work / "macos_layout_manager_pool_observer.lua"
    shutil.copyfile(Path(__file__).with_name(observer.name), observer)
    nonce = secrets.token_hex(16)
    context = work / "layout-manager-config.json"
    owner.exclusive_receipt(
        context,
        {
            "production_root": str(repo / "apps/ergoptia/src"),
            "expected_version": version,
            "nonce": nonce,
            "source_revision": source_revision,
            "source_manifest_digest": source_digest,
            "output_dir": str(destination),
        },
    )
    startup = work / "layout-start.lua"
    startup.write_text(
        'local directory=assert(debug.getinfo(1,"S").source:match("^@(.+)/[^/]+$"))\n'
        'local json=require("hs.json")\n'
        'local config=assert(json.read(directory.."/layout-manager-config.json"))\n'
        "local output=assert(config.output_dir)\n"
        'dofile(directory.."/macos_layout_manager_pool.lua").run(config,function(result,evaluations)\n'
        ' local file=assert(io.open(output.."/console.txt","wb"))\n'
        " assert(file:write(hs.console.getConsole())); assert(file:close())\n"
        ' assert(json.write(evaluations,output.."/evaluations.json",true,true))\n'
        ' assert(json.write(result,output.."/result.json.tmp",true,true))\n'
        ' assert(os.rename(output.."/result.json.tmp",output.."/result.json"))\n'
        "end)\n",
        encoding="utf-8",
    )
    payload = {
        path: hashlib.sha256(path.read_bytes()).hexdigest()
        for path in (module, observer, context, startup)
    }

    def frozen():
        unchanged()
        require(
            revision(repo) == source_revision and source_identity(repo) == (sources, source_digest),
            "LayoutManager production source changed",
        )
        require(
            all(
                not path.is_symlink() and hashlib.sha256(path.read_bytes()).hexdigest() == digest
                for path, digest in payload.items()
            ),
            "LayoutManager diagnostic payload changed",
        )

    receipt = {}
    try:
        frozen()
        receipt = observe_owned(
            executable,
            startup,
            destination,
            lambda group: supervise(
                group,
                destination,
                version,
                nonce,
                source_revision,
                architecture,
                source_digest,
                frozen,
            ),
            native,
        )
        pid = validate_retirement(receipt)
        validate(
            receipt.get("result"),
            pid,
            version,
            nonce,
            source_revision,
            architecture,
            source_digest,
        )
        check_logs(destination)
        frozen()
    except BaseException as error:
        receipt.update(status="error", qualification_error=str(error) or type(error).__name__)
        raise
    finally:
        receipt.update(
            source_revision=source_revision,
            architecture=architecture,
            source_manifest=sources,
            source_manifest_digest=source_digest,
            ucc_userdata_gc=GC_SCOPE,
            observation=OBSERVATION,
        )
        try:
            check_logs(destination)
        except Exception as error:
            receipt.update(status="error", final_log_error=str(error))
        owner.exclusive_receipt(destination / "supervisor.json", receipt)
    require(receipt.get("status") == "ok", "LayoutManager final native logs refused")
    return receipt
