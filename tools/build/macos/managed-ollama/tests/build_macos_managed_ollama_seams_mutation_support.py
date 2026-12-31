# tools/build/macos/managed-ollama/tests/build_macos_managed_ollama_seams_mutation_support.py
"""A minimal upstream Ollama tree holding exactly the reviewed seams, and its patched form.

PATCHED is the reviewed Go the producer must hand to the compiler: any change
to a hook has to be reviewed here too.
"""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests"))
from mutation_support import ROOT, SHARED

_IDENTIFIERS = ROOT / SHARED / "core/text/data/identifiers.json"
# The Go module path of the upstream imports starts with the forge host.
_FORGE = json.loads(_IDENTIFIERS.read_text(encoding="utf-8"))["hosts"]["github"]
_NATIVE_HTTP = f"{_FORGE}/ollama/ollama/internal/ergoptinativehttp"

IMPORT_BLOCK = "import (\n)\n"
PATCHED_IMPORT_BLOCK = f'import (\n\tnativehttp "{_NATIVE_HTTP}"\n)\n'

_PULL_HEAD = "func (s *Server) PullHandler(c *gin.Context) {\n"

_UPSTREAM_BODIES = {
    "cmd/cmd.go": """func RunServer(_ *cobra.Command, _ []string) error {
}
""",
    "server/images.go": """\treturn c.Do(req)
""",
    "transfer/download.go": """\td := &downloader{
\t\tclient:       cmp.Or(opts.Client, checkedClient(opts.BaseURL, opts.AllowPrivateHosts)),
\t}
\ta, _ := d.client.Do(req)
\tb, _ := d.client.Do(req)
""",
    "server/routes.go": (
        """\tr.GET("/api/status", s.StatusHandler)
\terr = srvr.Serve(ln)
"""
        + _PULL_HEAD
        + """\tch := make(chan any)
\tgo func() {
\t\tdefer close(ch)
\t\tfn := func(r api.ProgressResponse) {
\t\t\tch <- r
\t\t}

\t\tregOpts := &registryOptions{
\t\t\tInsecure: req.Insecure,
\t\t}

\t\tctx, cancel := context.WithCancel(c.Request.Context())
\t\tdefer cancel()

\t\tif err := PullModel(ctx, name.DisplayShortest(), runner, regOpts, fn); err != nil {
\t\t\tch <- gin.H{"error": err.Error()}
\t\t\treturn
\t\t}

\t\tif s.modelCaches != nil && s.modelCaches.show != nil {
\t\t\ts.modelCaches.show.invalidateLocal(name)
\t\t}
\t}()
}
"""
    ),
    "server/download.go": """\tctx, b.CancelFunc = context.WithCancel(ctx)
\tticker := time.NewTicker(60 * time.Millisecond)
\tclient := transfer.NewRedirectClient(requestURL.String(), opts.Insecure)
\terr := transfer.ValidateRedirectTarget(ctx, loc, requestURL.String(), opts.Insecure)
\t\tresp, err := client.Do(req)
\t\tn, err := io.CopyN(w, io.TeeReader(resp.Body, part), part.Size-part.Completed.Load())
\t\tgo download.Run(context.Background(), requestURL, opts.regOpts)
""",
}

_PATCHED_BODIES = {
    "cmd/cmd.go": """func RunServer(_ *cobra.Command, _ []string) (result error) {
\tdefer func() {
\t\tif err := nativehttp.CloseListenerEvent(); result == nil && err != nil { result = err }
\t}()
\tif err := nativehttp.ApplyServeEnvironment(); err != nil { return err }
\tif err := nativehttp.PrepareListenerEvent(); err != nil { return err }
}
""",
    "server/images.go": """\tif req.Method == http.MethodGet || req.Method == http.MethodHead {
\t\tc.Transport = nativehttp.Wrap(c.Transport)
\t}
\treturn nativehttp.Do(c, req)
""",
    "transfer/download.go": """\tclient := *cmp.Or(opts.Client, checkedClient(opts.BaseURL, opts.AllowPrivateHosts))
\tclient.Transport = nativehttp.WrapChecked(client.Transport, opts.BaseURL, opts.AllowPrivateHosts)
\td := &downloader{
\t\tclient:       &client,
\t}
\ta, _ := nativehttp.Do(d.client, req)
\tb, _ := nativehttp.Do(d.client, req)
""",
    "server/routes.go": (
        """\tr.GET("/api/status", s.StatusHandler)
\tr.GET("/api/ergopti-native-http-admission", gin.WrapH(nativehttp.AdmissionHandler()))
\tif err := nativehttp.PublishListenerBound(ln); err != nil { return err }
\terr = srvr.Serve(ln)
"""
        + _PULL_HEAD
        + """\tfinishNativePull, nativeAdmissionError := nativehttp.BeginPull(c.Request)
\tif nativeAdmissionError != nil {
\t\tc.AbortWithStatusJSON(http.StatusForbidden, gin.H{"error": "Native pull admission unavailable"})
\t\treturn
\t}
\tnativePullHandedOff := false
\tdefer func() { if !nativePullHandedOff { finishNativePull() } }()
\tctx, cancel := context.WithCancel(c.Request.Context())
\tch := make(chan any)
\tnativePullHandedOff = true
\tgo func() {
\t\tdefer finishNativePull()
\t\tdefer close(ch)
\t\tdefer cancel()
\t\tfn := func(r api.ProgressResponse) {
\t\t\tselect {
\t\t\tcase ch <- r:
\t\t\tcase <-ctx.Done():
\t\t\t}
\t\t}

\t\tregOpts := &registryOptions{
\t\t\tInsecure: req.Insecure,
\t\t}

\t\tif err := PullModel(ctx, name.DisplayShortest(), runner, regOpts, fn); err != nil {
\t\t\tselect {
\t\t\tcase ch <- gin.H{"error": err.Error()}:
\t\t\tcase <-ctx.Done():
\t\t\t}
\t\t\treturn
\t\t}

\t\tif s.modelCaches != nil && s.modelCaches.show != nil {
\t\t\ts.modelCaches.show.invalidateLocal(name)
\t\t}
\t}()
}
"""
    ),
    "server/download.go": """\tticker := time.NewTicker(60 * time.Millisecond)
\tdefer ticker.Stop()
\tclient := transfer.NewRedirectClient(requestURL.String(), opts.Insecure)
\tclient.Transport = nativehttp.WrapChecked(client.Transport, "", opts.Insecure)
\tclient.CheckRedirect = nativehttp.RedirectPolicy(requestURL.String(), opts.Insecure)
\terr := nativehttp.ValidateRedirectTarget(ctx, loc, requestURL.String(), opts.Insecure)
\t\tresp, err := nativehttp.Do(client, req)
\t\tif err := nativehttp.AlignRange(resp, part.StartsAt(), func() {
\t\t\tpart.lastUpdatedMu.Lock()
\t\t\tpart.lastUpdated = time.Now()
\t\t\tpart.lastUpdatedMu.Unlock()
\t\t}); err != nil {
\t\t\treturn err
\t\t}

\t\tn, err := io.CopyN(w, io.TeeReader(resp.Body, part), part.Size-part.Completed.Load())
\t\tdownloadContext, cancelDownload := context.WithCancel(context.Background())
\t\tdownload.CancelFunc = cancelDownload
\t\tretireNativeDownload := nativehttp.TrackBackgroundDownload()
\t\tgo func() {
\t\t\tdefer retireNativeDownload()
\t\t\tdownload.Run(downloadContext, requestURL, opts.regOpts)
\t\t}()
""",
}

UPSTREAM = {name: "package p\n\n" + IMPORT_BLOCK + body for name, body in _UPSTREAM_BODIES.items()}
PATCHED = {
    name: "package p\n\n" + PATCHED_IMPORT_BLOCK + body for name, body in _PATCHED_BODIES.items()
}

CAPABILITY_SOURCE = """package main

import (
"fmt"
"os"
nativehttp "@NATIVE_HTTP@"
)

func init() {
if len(os.Args) == 2 && os.Args[1] == "--ergopti-native-http-capability" {
fmt.Println(nativehttp.Capability())
os.Exit(0)
}
}
""".replace("@NATIVE_HTTP@", _NATIVE_HTTP)
