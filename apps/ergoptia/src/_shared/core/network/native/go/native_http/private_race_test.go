//go:build darwin || linux

// apps/ergoptia/src/_shared/core/network/native/go/native_http/private_race_test.go
package nativehttp

import (
	"errors"
	"io"
	"os"
	"strings"
	"testing"
	"time"
)

// A pair of files that changes while it is read is refused, whatever it holds.
func TestPrivateFilesThatChangeWhileReadAreRefused(t *testing.T) {
	original := readPrivate
	defer func() { readPrivate = original }()
	for name, change := range map[string]func(*privateBootstrap){
		"touched":          func(p *privateBootstrap) { os.Chtimes(p.network, time.Unix(1, 0), time.Unix(1, 0)) },
		"opened to others": func(p *privateBootstrap) { os.Chmod(p.network, 0o644) },
		"removed":          func(p *privateBootstrap) { os.Remove(p.network) },
		"replaced": func(p *privateBootstrap) {
			content, _ := os.ReadFile(p.network)
			os.Rename(p.network, p.network+".old")
			os.WriteFile(p.network, content, 0o600)
		},
		"linked":        func(p *privateBootstrap) { os.Link(p.network, p.network+".copy") },
		"folder opened": func(p *privateBootstrap) { os.Chmod(p.folder, 0o755) },
		"folder moved":  func(p *privateBootstrap) { os.Rename(p.folder, p.folder+"-moved") },
		"grown": func(p *privateBootstrap) {
			info, _ := os.Stat(p.network)
			file, _ := os.OpenFile(p.network, os.O_APPEND|os.O_WRONLY, 0)
			io.WriteString(file, " ")
			file.Close()
			os.Chtimes(p.network, time.Now(), info.ModTime())
		},
		"nothing": func(*privateBootstrap) {},
	} {
		files := newPrivateBootstrap(t)
		reads := 0
		readPrivate = func(source io.Reader) ([]byte, error) {
			data, err := io.ReadAll(source)
			if reads++; reads == 2 {
				change(files)
			}
			return data, err
		}
		snapshot, err := readBootstrapFiles(files.network, files.device, files.inode, files.session, files.admitted, files.store)
		if accepted := name == "nothing"; (snapshot != nil) != accepted || (err == nil) != accepted || err != nil && reasonOf(err) != "protocol" {
			t.Errorf("%s: %+v, %v", name, snapshot, err)
		}
	}
}

func TestPrivateFilesReadInPartAreRefused(t *testing.T) {
	original := readPrivate
	defer func() { readPrivate = original }()
	for name, answer := range map[string]func([]byte) ([]byte, error){
		"shorter than its file": func(data []byte) ([]byte, error) { return data[:len(data)-1], nil },
		"failed":                func(data []byte) ([]byte, error) { return data, errors.New("input/output error") },
	} {
		files := newPrivateBootstrap(t)
		// A final space keeps the shortened answer valid by itself.
		content, _ := os.ReadFile(files.network)
		files.write(t, files.network, append(content, ' '))
		readPrivate = func(source io.Reader) ([]byte, error) {
			data, err := io.ReadAll(source)
			if err != nil || !strings.HasSuffix(string(data), " ") {
				return data, err
			}
			return answer(data)
		}
		if snapshot, err := readBootstrapFiles(files.network, files.device, files.inode, files.session, files.admitted, files.store); snapshot != nil || reasonOf(err) != "protocol" {
			t.Errorf("%s: %v", name, err)
		}
	}
}

func TestSessionKeyMustBeWholeHexadecimal(t *testing.T) {
	bytes, session, payload, store := bootstrapLiteral()
	for suffix, accepted := range map[string]bool{"": true, "zz": false, "0": false} {
		changed := *session
		changed.Token = strings.Repeat("ab", 32) + suffix
		encoded := []byte(strings.Replace(string(bytes), session.Token, changed.Token, 1))
		key := []byte(strings.Repeat("\xab", 32))
		if snapshot, err := decodeNetworkBootstrap(signedPayload(encoded, key, payload), encoded, &changed, store); (snapshot != nil) != accepted || !accepted && reasonOf(err) != "protocol" {
			t.Errorf("suffix %q: %v", suffix, err)
		}
	}
}
