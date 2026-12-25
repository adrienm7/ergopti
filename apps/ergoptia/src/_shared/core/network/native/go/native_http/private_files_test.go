//go:build darwin || linux

// private_files_test.go
package nativehttp

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// statedFile is a file seen through a chosen mode and identity.
type statedFile struct {
	mode     fs.FileMode
	identity any
}

func (statedFile) Name() string        { return "stated" }
func (statedFile) Size() int64         { return 1 }
func (statedFile) ModTime() time.Time  { return time.Time{} }
func (f statedFile) Mode() fs.FileMode { return f.mode }
func (f statedFile) IsDir() bool       { return f.mode.IsDir() }
func (f statedFile) Sys() any          { return f.identity }

func TestPrivateIdentityIsOneOwnedObject(t *testing.T) {
	owner := uint32(os.Geteuid())
	identity := func(device, inode, links uint64, user uint32) *syscall.Stat_t {
		result := &syscall.Stat_t{Uid: user, Ino: inode}
		// The widths of these two fields differ between the systems.
		for range device {
			result.Dev++
		}
		for range links {
			result.Nlink++
		}
		return result
	}
	file := statedFile{0o600, identity(1, 2, 1, owner)}
	folder := statedFile{fs.ModeDir | 0o700, identity(1, 2, 5, owner)}
	with := func(base statedFile, mode fs.FileMode, seen any) statedFile {
		if seen != nil {
			base.identity = seen
		}
		base.mode = mode
		return base
	}
	for name, c := range map[string]struct {
		left, right os.FileInfo
		directory   bool
		same        bool
	}{
		"one file":                {file, file, false, true},
		"one folder":              {folder, folder, true, true},
		"file asked as a folder":  {file, file, true, false},
		"folder asked as a file":  {folder, folder, false, false},
		"file then folder":        {file, folder, false, false},
		"folder then file":        {folder, file, true, false},
		"another device":          {file, with(file, 0o600, identity(2, 2, 1, owner)), false, false},
		"another inode":           {file, with(file, 0o600, identity(1, 3, 1, owner)), false, false},
		"another owner":           {with(file, 0o600, identity(1, 2, 1, owner+1)), with(file, 0o600, identity(1, 2, 1, owner+1)), false, false},
		"owner changed":           {file, with(file, 0o600, identity(1, 2, 1, owner+1)), false, false},
		"linked before":           {with(file, 0o600, identity(1, 2, 2, owner)), file, false, false},
		"linked after":            {file, with(file, 0o600, identity(1, 2, 2, owner)), false, false},
		"readable before":         {with(file, 0o644, nil), file, false, false},
		"readable after":          {file, with(file, 0o644, nil), false, false},
		"not writable":            {with(file, 0o400, nil), with(file, 0o400, nil), false, false},
		"pipe before":             {with(file, fs.ModeNamedPipe|0o600, nil), file, false, false},
		"pipe after":              {file, with(file, fs.ModeNamedPipe|0o600, nil), false, false},
		"open folder before":      {with(folder, fs.ModeDir|0o755, nil), folder, true, false},
		"open folder after":       {folder, with(folder, fs.ModeDir|0o755, nil), true, false},
		"unknown identity before": {statedFile{0o600, "none"}, file, false, false},
		"unknown identity after":  {file, statedFile{0o600, "none"}, false, false},
	} {
		if samePrivateIdentity(c.left, c.right, c.directory) != c.same {
			t.Errorf("%s: same=%v, want %v", name, !c.same, c.same)
		}
	}
}

// privateBootstrap is one valid pair of files, as the daemon owner writes it.
type privateBootstrap struct {
	home, folder, nonce, session, network, device, inode string
	admitted                                             *Session
	store                                                bootstrapStore
}

func newPrivateBootstrap(t *testing.T) *privateBootstrap {
	t.Helper()
	bytes, session, payload, store := bootstrapLiteral()
	files := &privateBootstrap{home: t.TempDir(), nonce: strings.Repeat("a", 32), admitted: session, store: store}
	t.Setenv("HOME", files.home)
	files.folder = filepath.Join(files.home, sessionFolder)
	if err := os.MkdirAll(files.folder, 0o700); err != nil {
		t.Fatal(err)
	}
	files.session = filepath.Join(files.folder, "daemon-"+files.nonce+".json")
	files.network = filepath.Join(files.folder, "network-"+files.nonce+".json")
	files.write(t, files.session, bytes)
	files.write(t, files.network, signBootstrap(bytes, payload))
	files.identify(t)
	return files
}

func (p *privateBootstrap) write(t *testing.T, path string, content []byte) {
	t.Helper()
	if err := os.WriteFile(path, content, 0o600); err != nil {
		t.Fatal(err)
	}
}

func (p *privateBootstrap) identify(t *testing.T) {
	t.Helper()
	info, err := os.Lstat(p.network)
	if err != nil {
		t.Fatal(err)
	}
	identity := info.Sys().(*syscall.Stat_t)
	p.device, p.inode = strconv.FormatUint(uint64(uint32(identity.Dev)), 10), strconv.FormatUint(uint64(identity.Ino), 10)
}

func (p *privateBootstrap) rename(t *testing.T, session, network string) {
	t.Helper()
	for from, to := range map[*string]string{&p.session: session, &p.network: network} {
		target := filepath.Join(p.folder, to)
		if err := os.Rename(*from, target); err != nil {
			t.Fatal(err)
		}
		*from = target
	}
}

// openFiles names each open descriptor with the file behind it: a number alone
// also changes when an earlier test's connection ends meanwhile.
func openFiles(t *testing.T) map[string]bool {
	t.Helper()
	entries, err := os.ReadDir("/dev/fd")
	if err != nil {
		t.Fatal(err)
	}
	files := map[string]bool{}
	for _, entry := range entries {
		// The listing's own descriptor is closed again by now.
		if info, err := os.Stat("/dev/fd/" + entry.Name()); err == nil {
			identity := info.Sys().(*syscall.Stat_t)
			files[fmt.Sprintf("%s:%d:%d", entry.Name(), identity.Dev, identity.Ino)] = true
		}
	}
	return files
}

// stayedOpen lists the descriptors opened since a listing and not closed.
func stayedOpen(t *testing.T, before map[string]bool) []string {
	t.Helper()
	var kept []string
	for file := range openFiles(t) {
		if !before[file] {
			kept = append(kept, file)
		}
	}
	return kept
}

func TestPrivateBootstrapFilesAreReadOnlyAtTheirExactPlace(t *testing.T) {
	long, _ := strconv.ParseUint(strconv.Itoa(1<<32), 10, 64)
	for name, c := range map[string]struct {
		change   func(*testing.T, *privateBootstrap)
		accepted bool
	}{
		"as written":           {func(*testing.T, *privateBootstrap) {}, true},
		"another home":         {func(t *testing.T, p *privateBootstrap) { t.Setenv("HOME", t.TempDir()) }, false},
		"unclean network path": {func(_ *testing.T, p *privateBootstrap) { p.network = p.folder + "//" + filepath.Base(p.network) }, false},
		"unclean session path": {func(_ *testing.T, p *privateBootstrap) { p.session = p.folder + "//" + filepath.Base(p.session) }, false},
		"network elsewhere": {func(t *testing.T, p *privateBootstrap) {
			elsewhere := filepath.Join(p.home, filepath.Base(p.network))
			os.Rename(p.network, elsewhere)
			p.network = elsewhere
		}, false},
		"session elsewhere": {func(t *testing.T, p *privateBootstrap) {
			elsewhere := filepath.Join(p.home, filepath.Base(p.session))
			os.Rename(p.session, elsewhere)
			p.session = elsewhere
		}, false},
		"another session prefix": {func(t *testing.T, p *privateBootstrap) {
			p.rename(t, "server-"+p.nonce+".json", filepath.Base(p.network))
		}, false},
		"another session suffix": {func(t *testing.T, p *privateBootstrap) {
			p.rename(t, "daemon-"+p.nonce+".text", filepath.Base(p.network))
		}, false},
		"short nonce": {func(t *testing.T, p *privateBootstrap) {
			p.rename(t, "daemon-"+p.nonce[:30]+".json", "network-"+p.nonce[:30]+".json")
		}, false},
		"uppercase nonce": {func(t *testing.T, p *privateBootstrap) {
			p.rename(t, "daemon-"+strings.ToUpper(p.nonce)+".json", "network-"+strings.ToUpper(p.nonce)+".json")
		}, false},
		"two nonces": {func(t *testing.T, p *privateBootstrap) {
			p.rename(t, filepath.Base(p.session), "network-"+strings.Repeat("b", 32)+".json")
		}, false},
		"padded device": {func(_ *testing.T, p *privateBootstrap) { p.device = "0" + p.device }, false},
		"named device":  {func(_ *testing.T, p *privateBootstrap) { p.device = "disk" }, false},
		"wrapped device": {func(_ *testing.T, p *privateBootstrap) {
			value, _ := strconv.ParseUint(p.device, 10, 64)
			p.device = strconv.FormatUint(value+long, 10)
		}, false},
		"another device": {func(_ *testing.T, p *privateBootstrap) {
			value, _ := strconv.ParseUint(p.device, 10, 64)
			p.device = strconv.FormatUint(value+1, 10)
		}, false},
		"no inode":         {func(_ *testing.T, p *privateBootstrap) { p.inode = "0" }, false},
		"named inode":      {func(_ *testing.T, p *privateBootstrap) { p.inode = "node" }, false},
		"missing network":  {func(_ *testing.T, p *privateBootstrap) { os.Remove(p.network) }, false},
		"missing session":  {func(_ *testing.T, p *privateBootstrap) { os.Remove(p.session) }, false},
		"missing folder":   {func(_ *testing.T, p *privateBootstrap) { os.Rename(p.folder, p.folder+"-moved") }, false},
		"readable session": {func(_ *testing.T, p *privateBootstrap) { os.Chmod(p.session, 0o644) }, false},
		"empty session":    {func(t *testing.T, p *privateBootstrap) { p.write(t, p.session, nil) }, false},
		"another session":  {func(_ *testing.T, p *privateBootstrap) { other := *p.admitted; other.Port = "1"; p.admitted = &other }, false},
		"linked folder": {func(t *testing.T, p *privateBootstrap) {
			os.Rename(p.folder, p.folder+"-moved")
			os.Symlink(p.folder+"-moved", p.folder)
		}, false},
	} {
		t.Run(name, func(t *testing.T) {
			files := newPrivateBootstrap(t)
			c.change(t, files)
			before := openFiles(t)
			snapshot, err := readBootstrapFiles(files.network, files.device, files.inode, files.session, files.admitted, files.store)
			if (snapshot != nil) != c.accepted || (err == nil) != c.accepted || err != nil && reasonOf(err) != "protocol" {
				t.Errorf("accepted=%v, %v", snapshot != nil, err)
			}
			if kept := stayedOpen(t, before); len(kept) != 0 {
				t.Errorf("files stayed open: %q", kept)
			}
		})
	}
}

func TestPrivateBootstrapFileSizes(t *testing.T) {
	for size, accepted := range map[int]bool{4096: true, 4097: false} {
		files := newPrivateBootstrap(t)
		bytes, _, payload, _ := bootstrapLiteral()
		padded := append(bytes, strings.Repeat(" ", size-len(bytes))...)
		files.write(t, files.session, padded)
		files.write(t, files.network, signBootstrap(padded, payload))
		if _, err := readBootstrapFiles(files.network, files.device, files.inode, files.session, files.admitted, files.store); (err == nil) != accepted {
			t.Errorf("a session of %d bytes: %v", size, err)
		}
	}
	files := newPrivateBootstrap(t)
	content, _ := os.ReadFile(files.network)
	for limit, accepted := range map[int]bool{len(content): true, len(content) - 1: false} {
		t.Run(strconv.Itoa(limit), func(t *testing.T) {
			embedded(t, &bootstrapPolicyBytes, `"maximum_metadata_bytes": 1048576`, `"maximum_metadata_bytes": `+strconv.Itoa(limit))
			if _, err := readBootstrapFiles(files.network, files.device, files.inode, files.session, files.admitted, files.store); (err == nil) != accepted {
				t.Errorf("%v", err)
			}
		})
	}
	embedded(t, &bootstrapPolicyBytes, `"schema_version": 1`, `"schema_version": 2`)
	if snapshot, err := readBootstrapFiles(files.network, files.device, files.inode, files.session, files.admitted, files.store); snapshot != nil || reasonOf(err) != "protocol" {
		t.Errorf("without a policy: %v", err)
	}
}
