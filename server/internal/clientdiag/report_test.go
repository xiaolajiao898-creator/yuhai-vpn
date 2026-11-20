package clientdiag

import (
	"encoding/base64"
	"strings"
	"testing"
)

func TestRedactDropsWireGuardKey(t *testing.T) {
	key := base64.StdEncoding.EncodeToString(bytes32(7))
	if len(key) != 44 {
		t.Fatalf("fixture key length %d", len(key))
	}
	text := "PrivateKey = " + key + "\nservice=STOPPED\nendpoint=vpn.example.com:51820\n"
	out := Redact(text, 500, false)
	if strings.Contains(out, key) || !strings.Contains(out, "[redacted]") {
		t.Fatalf("key leaked: %s", out)
	}
	if !strings.Contains(out, "vpn.example.com:51820") || !strings.Contains(out, "STOPPED") {
		t.Fatalf("useful text dropped: %s", out)
	}
}

func TestNormalizeRejectsUnknownStage(t *testing.T) {
	if _, err := Normalize(Report{UserID: 1, DeviceID: 2, Stage: "panic", ErrorCode: "HANDSHAKE_TIMEOUT"}); err == nil {
		t.Fatal("accepted unknown stage")
	}
	row, err := Normalize(Report{
		UserID: 26, DeviceID: 28, Stage: "handshake", ErrorCode: "HANDSHAKE_TIMEOUT",
		ErrorText: "线路握手超时", ServiceState: "RUNNING", LogSummary: "service=RUNNING",
		AppVersion: "1.1.0+151", Platform: "windows",
	})
	if err != nil || row.Stage != "handshake" || row.AppVersion != "1.1.0+151" || row.Platform != "windows" {
		t.Fatalf("%+v %v", row, err)
	}
}

func TestNormalizeKeepsLogTail(t *testing.T) {
	row, err := Normalize(Report{
		UserID: 1, DeviceID: 2, Stage: "install", ErrorCode: "CONNECT_FAILED",
		LogSummary: strings.Repeat("a", 2500) + "TAIL",
	})
	if err != nil || !strings.HasSuffix(row.LogSummary, "TAIL") || len([]rune(row.LogSummary)) != 2000 {
		got := ""
		if row.LogSummary != "" && len(row.LogSummary) >= 8 {
			got = row.LogSummary[len(row.LogSummary)-8:]
		}
		t.Fatalf("tail %d %q %v", len([]rune(row.LogSummary)), got, err)
	}
}

func bytes32(b byte) []byte {
	out := make([]byte, 32)
	for i := range out {
		out[i] = b
	}
	return out
}

func TestNormalizeLineCountryAndConnected(t *testing.T) {
	row, err := Normalize(Report{UserID: 1, DeviceID: 2, Stage: StageConnected, LineID: "w8521", CountryCode: "jp", ElapsedMS: 3456})
	if err != nil || row.Stage != "connected" || row.LineID != "w8521" || row.CountryCode != "JP" || row.ElapsedMS != 3456 {
		t.Fatalf("%+v %v", row, err)
	}
	if row, err = Normalize(Report{UserID: 1, DeviceID: 2, Stage: "handshake", ElapsedMS: -5}); err != nil || row.ElapsedMS != 0 {
		t.Fatalf("negative elapsed: %+v %v", row, err)
	}
	if row, err = Normalize(Report{UserID: 1, DeviceID: 2, Stage: "handshake", ElapsedMS: 99999999}); err != nil || row.ElapsedMS != maxElapsedMS {
		t.Fatalf("huge elapsed: %+v %v", row, err)
	}
	for _, bad := range []Report{
		{UserID: 1, DeviceID: 2, Stage: "connect", LineID: "w1; DROP TABLE x"},
		{UserID: 1, DeviceID: 2, Stage: "connect", CountryCode: "JPN"},
		{UserID: 1, DeviceID: 2, Stage: "connect", CountryCode: "日本"},
	} {
		if _, err := Normalize(bad); err == nil {
			t.Fatalf("accepted %+v", bad)
		}
	}
}

func TestFilterValidateAndWhere(t *testing.T) {
	f := Filter{UserID: 5, Country: "sg", LineID: "w12", Platform: "WINDOWS", AppVersion: "1.0.5", Outcome: "fail"}
	if err := f.Validate(); err != nil {
		t.Fatal(err)
	}
	where, args := f.where()
	want := "WHERE user_id = $1 AND country_code = $2 AND line_id = $3 AND upper(platform) = upper($4) AND app_version LIKE $5 AND stage <> $6"
	if where != want || len(args) != 6 || args[1] != "SG" || args[4] != "1.0.5%" || args[5] != StageConnected {
		t.Fatalf("where=%q args=%v", where, args)
	}
	if w, a := (Filter{}).where(); w != "WHERE TRUE" || len(a) != 0 {
		t.Fatalf("empty filter: %q %v", w, a)
	}
	for _, bad := range []Filter{
		{Country: "S"}, {LineID: "w1 OR 1=1"}, {AppVersion: "1%"}, {AppVersion: "1_0"},
		{Stage: "panic"}, {Outcome: "maybe"}, {Platform: "WINé"},
	} {
		if err := bad.Validate(); err == nil {
			t.Fatalf("accepted %+v", bad)
		}
	}
}

func TestLegacyHeaderVersionFallsBack(t *testing.T) {
	if !NeedsDeviceVersion("") || !NeedsDeviceVersion("1.0.0+100") || NeedsDeviceVersion("1.0.5+160") {
		t.Fatal("legacy version detection")
	}
}
