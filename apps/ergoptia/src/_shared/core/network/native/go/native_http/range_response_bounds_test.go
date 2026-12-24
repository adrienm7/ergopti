// apps/ergoptia/src/_shared/core/network/native/go/native_http/range_response_bounds_test.go
package nativehttp

import (
	"io"
	"net/http"
	"strings"
	"testing"
)

// The text reaches the pull's error line, the only place a user can see why a
// download stopped: each refusal names what was received and what was asked.
func TestAlignRangeRefusalsNameWhatWasReceived(t *testing.T) {
	for _, c := range []struct {
		status                        int
		contentRange, body, complaint string
	}{
		{http.StatusPartialContent, "", "456789", "partial response without a usable Content-Range"},
		{http.StatusPartialContent, "bytes 4-9", "456789", "partial response without a usable Content-Range"},
		{http.StatusPartialContent, "items bytes 4-9/10", "456789", "partial response without a usable Content-Range"},
		{http.StatusPartialContent, "bytes 5-9/10", "56789", "partial response starts at 5, not at 4"},
		{http.StatusPartialContent, "bytes 99999999999999999999-9/10", "", "partial response starts at 99999999999999999999, not at 4"},
		{http.StatusOK, "", "012", "skipping to offset 4 of a full response: EOF"},
		{http.StatusForbidden, "bytes 4-9/10", "456789", "unexpected status 403 for a blob range"},
	} {
		err := AlignRange(rangeResponse(c.status, c.contentRange, c.body), 4, func() {})
		if err == nil || err.Error() != c.complaint {
			t.Errorf("%d %q: %v, want %q", c.status, c.contentRange, err, c.complaint)
		}
	}
}

// chunkedBody serves one chunk per read, as a network does.
type chunkedBody struct{ chunks []string }

func (b *chunkedBody) Read(output []byte) (int, error) {
	if len(b.chunks) == 0 {
		return 0, io.EOF
	}
	count := copy(output, b.chunks[0])
	b.chunks = b.chunks[1:]
	return count, nil
}

func (*chunkedBody) Close() error { return nil }

func TestAlignRangeFeedsTheWatchdogForEveryChunkItSkips(t *testing.T) {
	progress := 0
	response := rangeResponse(http.StatusOK, "", "")
	response.Body = &chunkedBody{chunks: []string{"01", "23", "45", "67"}}
	if err := AlignRange(response, 6, func() { progress++ }); err != nil {
		t.Fatal(err)
	}
	rest, err := io.ReadAll(response.Body)
	if err != nil || string(rest) != "67" || progress != 3 {
		t.Fatalf("rest %q after %d reports: %v", rest, progress, err)
	}
	if err := AlignRange(rangeResponse(http.StatusOK, "", strings.Repeat("a", 3)), 0, func() { t.Error("nothing was skipped") }); err != nil {
		t.Fatalf("the first part of a full response was refused: %v", err)
	}
}
