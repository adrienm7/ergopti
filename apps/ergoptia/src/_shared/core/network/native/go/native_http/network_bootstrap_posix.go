//go:build darwin || linux

package nativehttp

import (
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
)

func openCertificateFile(path string) (*os.File, error) {
	return os.OpenFile(path, os.O_RDONLY|syscall.O_NONBLOCK|syscall.O_CLOEXEC, 0)
}

func samePrivateIdentity(left, right os.FileInfo, directory bool) bool {
	a, aOK := left.Sys().(*syscall.Stat_t)
	b, bOK := right.Sys().(*syscall.Stat_t)
	return aOK && bOK && a.Dev == b.Dev && a.Ino == b.Ino && a.Uid == uint32(os.Geteuid()) && b.Uid == a.Uid &&
		left.Mode().IsDir() == directory && right.Mode().IsDir() == directory &&
		(directory && left.Mode().Perm() == 0700 && right.Mode().Perm() == 0700 ||
			!directory && left.Mode().IsRegular() && right.Mode().IsRegular() && left.Mode().Perm() == 0600 && right.Mode().Perm() == 0600 && a.Nlink == 1 && b.Nlink == 1)
}

// privateInfo describes an open file that is still the private one at its path.
func privateInfo(file *os.File, path string, directory bool) (os.FileInfo, bool) {
	opened, err := file.Stat()
	named, namedErr := os.Lstat(path)
	if err != nil || namedErr != nil || !samePrivateIdentity(opened, named, directory) {
		return nil, false
	}
	return opened, true
}

// readPrivate is replaced only by tests that change a file while it is read.
var readPrivate = io.ReadAll

// readBootstrapFiles is also exercised by real POSIX FD tests on Linux. Only
// the Darwin caller can supply loadNativeSession's qualified image authority.
func readBootstrapFiles(path, device, inode, sessionPath string, admitted *Session, store bootstrapStore) (*networkSnapshot, error) {
	policy, err := nativeBootstrapPolicy()
	if err != nil {
		return nil, err
	}
	directory := filepath.Join(os.Getenv("HOME"), "Library/Application Support/Ergoptia/ollama-native-sessions")
	nonce := strings.TrimSuffix(strings.TrimPrefix(filepath.Base(sessionPath), "daemon-"), ".json")
	if !lowerHex(nonce, 32) || sessionPath != filepath.Join(directory, "daemon-"+nonce+".json") || path != filepath.Join(directory, "network-"+nonce+".json") {
		return nil, fail("protocol")
	}
	// A number that does not parse does not print back as its own text either.
	expectedDevice, _ := strconv.ParseUint(device, 10, 32)
	if strconv.FormatUint(expectedDevice, 10) != device {
		return nil, fail("protocol")
	}
	expectedInode, _ := strconv.ParseUint(inode, 10, 64)
	if expectedInode == 0 || strconv.FormatUint(expectedInode, 10) != inode {
		return nil, fail("protocol")
	}
	open := func(selected string, flags int) (*os.File, error) {
		fd, err := syscall.Open(selected, flags|syscall.O_RDONLY|syscall.O_NOFOLLOW|syscall.O_CLOEXEC|syscall.O_NONBLOCK, 0)
		if err != nil {
			return nil, fail("protocol")
		}
		return os.NewFile(uintptr(fd), selected), nil
	}
	dir, err := open(directory, syscall.O_DIRECTORY)
	if err != nil {
		return nil, err
	}
	defer dir.Close()
	if _, private := privateInfo(dir, directory, true); !private {
		return nil, fail("protocol")
	}
	read := func(selected string, maximum int64, expected bool) ([]byte, error) {
		file, err := open(selected, 0)
		if err != nil {
			return nil, err
		}
		defer file.Close()
		initial, private := privateInfo(file, selected, false)
		if !private || initial.Size() <= 0 || initial.Size() > maximum {
			return nil, fail("protocol")
		}
		identity := initial.Sys().(*syscall.Stat_t)
		if expected && (uint64(uint32(identity.Dev)) != expectedDevice || uint64(identity.Ino) != expectedInode) {
			return nil, fail("protocol")
		}
		data, err := readPrivate(io.LimitReader(file, maximum+1))
		after, private := privateInfo(file, selected, false)
		if err != nil || !private || int64(len(data)) != initial.Size() || after.Size() != initial.Size() || after.ModTime() != initial.ModTime() {
			return nil, fail("protocol")
		}
		return data, nil
	}
	sessionBytes, err := read(sessionPath, 4096, false)
	if err != nil {
		return nil, err
	}
	data, err := read(path, int64(policy.MaximumBytes), true)
	if err != nil {
		return nil, err
	}
	result, refusal := decodeNetworkBootstrap(data, sessionBytes, admitted, store)
	if _, private := privateInfo(dir, directory, true); !private {
		return nil, fail("protocol")
	}
	return result, refusal
}
