package main

import (
	"errors"
	"testing"
)

func TestJobBookTracksFailuresAndRecovery(t *testing.T) {
	b := newJobBook()
	if n := b.record("worldvpn_sync", 120, errors.New("boom")); n != 0 {
		t.Fatalf("failure reported recovery %d", n)
	}
	b.record("worldvpn_sync", 80, errors.New("boom"))
	b.record("deposit_settle", 900, nil)
	attrs := b.heartbeat()
	got := map[string]any{}
	for i := 0; i+1 < len(attrs); i += 2 {
		got[attrs[i].(string)] = attrs[i+1]
	}
	if got["runs"] != 3 || got["fails"] != 2 || got["failing"] != "worldvpn_sync" || got["slowest"] != "deposit_settle" || got["slowest_ms"] != int64(900) {
		t.Fatalf("heartbeat: %v", got)
	}
	// 窗口清零，但连续失败数留着；下一次成功报告恢复。
	attrs = b.heartbeat()
	got = map[string]any{}
	for i := 0; i+1 < len(attrs); i += 2 {
		got[attrs[i].(string)] = attrs[i+1]
	}
	if got["runs"] != 0 || got["failing"] != "worldvpn_sync" {
		t.Fatalf("second window: %v", got)
	}
	if n := b.record("worldvpn_sync", 50, nil); n != 2 {
		t.Fatalf("recovered after %d, want 2", n)
	}
	if n := b.record("worldvpn_sync", 50, nil); n != 0 {
		t.Fatalf("second success reported recovery %d", n)
	}
}
