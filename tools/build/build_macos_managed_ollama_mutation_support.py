"""Fakes and fixtures shared by the mutation tests of build_macos_managed_ollama."""

import hashlib
import importlib.util
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from mutation_support import HERE, SHARED, rel

TOOL = HERE / "build-macos-managed-ollama.py"


SPEC = importlib.util.spec_from_file_location("managed_producer", TOOL)


PRODUCER = importlib.util.module_from_spec(SPEC)


SPEC.loader.exec_module(PRODUCER)


CONTRACT_PATH = rel("ai", "data/managed_ollama_runtime.json")


RELEASE_PATH = rel("ai", "data/ollama_release.json")


BRIDGE = f"{SHARED}/core/network/native/go/native_http"


PACKAGE = "github.com/ollama/ollama/internal/ergoptinativehttp"


IMPORT_LINE = f'\tnativehttp "{PACKAGE}"\n'


OLD_PULL = """\tch := make(chan any)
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
"""


NEW_PULL = """\tctx, cancel := context.WithCancel(c.Request.Context())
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
"""


HEADER = "package x\n\nimport (\n"


UPSTREAM = {
    "cmd/cmd.go": "func RunServer(_ *cobra.Command, _ []string) error {\n",
    "server/images.go": "\treturn c.Do(req)\n",
    "transfer/download.go": "\td := &downloader{\n"
    "\t\tclient:       cmp.Or(opts.Client, checkedClient(opts.BaseURL, opts.AllowPrivateHosts)),\n"
    "d.client.Do(req)\nd.client.Do(req)\n",
    "server/routes.go": '\tr.GET("/api/status", s.StatusHandler)\n'
    "\terr = srvr.Serve(ln)\n"
    "func (s *Server) PullHandler(c *gin.Context) {\n" + OLD_PULL,
    "server/download.go": "\t\tgo download.Run(context.Background(), requestURL, opts.regOpts)\n"
    "\tclient := transfer.NewRedirectClient(requestURL.String(), opts.Insecure)\n"
    "transfer.ValidateRedirectTarget(ctx, loc, requestURL.String(), opts.Insecure)\n"
    "\t\tresp, err := client.Do(req)\n"
    "\t\tn, err := io.CopyN(w, io.TeeReader(resp.Body, part), part.Size-part.Completed.Load())\n"
    "\tctx, b.CancelFunc = context.WithCancel(ctx)\n"
    "\tticker := time.NewTicker(60 * time.Millisecond)\n",
}


PATCHED = {
    "cmd/cmd.go": "func RunServer(_ *cobra.Command, _ []string) (result error) {\n"
    "\tdefer func() {\n\t\tif err := nativehttp.CloseListenerEvent(); result == nil && err != nil "
    "{ result = err }\n\t}()\n"
    "\tif err := nativehttp.ApplyServeEnvironment(); err != nil { return err }\n"
    "\tif err := nativehttp.PrepareListenerEvent(); err != nil { return err }\n",
    "server/images.go": "\tif req.Method == http.MethodGet || req.Method == http.MethodHead {\n"
    "\t\tc.Transport = nativehttp.Wrap(c.Transport)\n\t}\n\treturn nativehttp.Do(c, req)\n",
    "transfer/download.go": "\tclient := *cmp.Or(opts.Client, checkedClient(opts.BaseURL, "
    "opts.AllowPrivateHosts))\n"
    "\tclient.Transport = nativehttp.WrapChecked(client.Transport, opts.BaseURL, "
    "opts.AllowPrivateHosts)\n"
    "\td := &downloader{\n\t\tclient:       &client,\n"
    "nativehttp.Do(d.client, req)\nnativehttp.Do(d.client, req)\n",
    "server/routes.go": '\tr.GET("/api/status", s.StatusHandler)\n'
    '\tr.GET("/api/ergopti-native-http-admission", gin.WrapH(nativehttp.AdmissionHandler()))\n'
    "\tif err := nativehttp.PublishListenerBound(ln); err != nil { return err }\n"
    "\terr = srvr.Serve(ln)\n"
    "func (s *Server) PullHandler(c *gin.Context) {\n"
    "\tfinishNativePull, nativeAdmissionError := nativehttp.BeginPull(c.Request)\n"
    "\tif nativeAdmissionError != nil {\n"
    '\t\tc.AbortWithStatusJSON(http.StatusForbidden, gin.H{"error": "Native pull admission '
    'unavailable"})\n'
    "\t\treturn\n\t}\n"
    "\tnativePullHandedOff := false\n"
    "\tdefer func() { if !nativePullHandedOff { finishNativePull() } }()\n" + NEW_PULL,
    "server/download.go": "\t\tdownloadContext, cancelDownload := "
    "context.WithCancel(context.Background())\n"
    "\t\tdownload.CancelFunc = cancelDownload\n"
    "\t\tretireNativeDownload := nativehttp.TrackBackgroundDownload()\n"
    "\t\tgo func() {\n\t\t\tdefer retireNativeDownload()\n"
    "\t\t\tdownload.Run(downloadContext, requestURL, opts.regOpts)\n\t\t}()\n"
    "\tclient := transfer.NewRedirectClient(requestURL.String(), opts.Insecure)\n"
    '\tclient.Transport = nativehttp.WrapChecked(client.Transport, "", opts.Insecure)\n'
    "\tclient.CheckRedirect = nativehttp.RedirectPolicy(requestURL.String(), opts.Insecure)\n"
    "nativehttp.ValidateRedirectTarget(ctx, loc, requestURL.String(), opts.Insecure)\n"
    "\t\tresp, err := nativehttp.Do(client, req)\n"
    "\t\tif err := nativehttp.AlignRange(resp, part.StartsAt(), func() {\n"
    "\t\t\tpart.lastUpdatedMu.Lock()\n"
    "\t\t\tpart.lastUpdated = time.Now()\n"
    "\t\t\tpart.lastUpdatedMu.Unlock()\n"
    "\t\t}); err != nil {\n\t\t\treturn err\n\t\t}\n\n"
    "\t\tn, err := io.CopyN(w, io.TeeReader(resp.Body, part), part.Size-part.Completed.Load())\n"
    "\tticker := time.NewTicker(60 * time.Millisecond)\n\tdefer ticker.Stop()\n",
}


CAPABILITY_SOURCE = (
    'package main\n\nimport (\n"fmt"\n"os"\n'
    f'nativehttp "{PACKAGE}"\n)\n\n'
    "func init() {\nif len(os.Args) == 2 && os.Args[1] == "
    '"--ergopti-native-http-capability" {\nfmt.Println(nativehttp.Capability())\n'
    "os.Exit(0)\n}\n}\n"
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


class Base(unittest.TestCase):
    def setUp(self):
        owner = tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.tmp = Path(owner.name).resolve()

    def put(self, path, data):
        path = self.tmp / path
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data.encode() if isinstance(data, str) else data)
        return path

    def refused(self, reason, call, *arguments, kind=ValueError, **options):
        with self.assertRaises(kind) as caught:
            call(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)


def event(action, test=None, **extra):
    fields = {"Action": action, "Package": "pkg", **extra}
    if test is not None:
        fields["Test"] = test
    return fields


GOOD = [
    event("start"),
    event("output", Output="x"),
    event("run", "TestA"),
    event("pause", "TestA"),
    event("cont", "TestA"),
    event("run", "TestA/sub"),
    event("output", "TestA", Output="y"),
    event("pass", "TestA/sub"),
    event("pass", "TestA"),
    event("pass"),
]


NAMES = ["TestA", "TestA/sub"]


class Group:
    def __init__(self, returncode=0, closed=True, polls=1):
        self.process = SimpleNamespace(returncode=returncode)
        self.closed, self.polls, self.settled = closed, polls, 0

    def observe_exit(self):
        self.polls -= 1
        return 0 if self.polls <= 0 else None

    def settle(self):
        self.settled += 1
        if isinstance(self.closed, BaseException):
            raise self.closed
        return self.closed

    def receipt(self):
        return {"pgid": 1}
