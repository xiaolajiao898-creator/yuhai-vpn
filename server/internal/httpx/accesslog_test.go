package httpx

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/gin-gonic/gin"
)

func captureAccessLog(t *testing.T, r *gin.Engine, req func() *httptest.ResponseRecorder) map[string]any {
	t.Helper()
	var logs bytes.Buffer
	prior := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(prior) })
	req()
	for _, line := range strings.Split(strings.TrimSpace(logs.String()), "\n") {
		var row map[string]any
		if json.Unmarshal([]byte(line), &row) == nil && row["msg"] == "http" {
			return row
		}
	}
	t.Fatalf("no access log line in %q", logs.String())
	return nil
}

// 11-14 日志里 device 一直是空串：鉴权中间件写的是 int64，日志却用 GetString 去读。
func TestAccessLogRecordsPrincipalAndClient(t *testing.T) {
	gin.SetMode(gin.TestMode)
	r := gin.New()
	r.Use(RequestIDMiddleware(), AccessLogMiddleware())
	r.POST("/v1/connect/worldvpn", func(c *gin.Context) {
		SetPrincipal(c, 42, 9001)
		Fail(c, NewError(ErrNoPlan, "没有可用套餐"))
	})
	row := captureAccessLog(t, r, func() *httptest.ResponseRecorder {
		w := httptest.NewRecorder()
		req := httptest.NewRequest("POST", "/v1/connect/worldvpn", nil)
		req.Header.Set("X-Platform", "WINDOWS")
		req.Header.Set("X-App-Version", "1.0.3+157\x00\n<script>")
		r.ServeHTTP(w, req)
		return w
	})
	if row["user"] != float64(42) || row["device"] != float64(9001) {
		t.Fatalf("principal missing: %v", row)
	}
	if row["platform"] != "WINDOWS" || row["app_version"] != "1.0.3+157<script>" {
		t.Fatalf("client headers: %v", row)
	}
	if row["code"] != float64(40301) || row["path"] != "/v1/connect/worldvpn" {
		t.Fatalf("result code/path: %v", row)
	}
	if _, ok := row["raw_path"]; ok {
		t.Fatal("matched routes must not log raw_path")
	}
}

func TestAccessLogKeepsRawPathForUnmatchedRoutes(t *testing.T) {
	gin.SetMode(gin.TestMode)
	r := gin.New()
	r.Use(RequestIDMiddleware(), AccessLogMiddleware())
	long := strings.Repeat("A", 44)
	row := captureAccessLog(t, r, func() *httptest.ResponseRecorder {
		w := httptest.NewRecorder()
		r.ServeHTTP(w, httptest.NewRequest("GET", "/v1/worldvpn/line/"+long+"?token=secret-value", nil))
		return w
	})
	if row["status"] != float64(404) || row["path"] != "" {
		t.Fatalf("unexpected: %v", row)
	}
	raw, _ := row["raw_path"].(string)
	if raw != "/v1/worldvpn/line/:long" || strings.Contains(raw, "secret") || strings.Contains(raw, long) {
		t.Fatalf("raw_path = %q", raw)
	}
	if row["user"] != float64(0) || row["device"] != float64(0) {
		t.Fatalf("anonymous principal: %v", row)
	}
}

func TestSafeTokenAndRawPath(t *testing.T) {
	if got := SafeToken("  ANDROIDé\t ", 16); got != "ANDROID" {
		t.Fatalf("SafeToken = %q", got)
	}
	if got := SafeToken(strings.Repeat("9", 40), 32); len(got) != 32 {
		t.Fatalf("SafeToken length = %d", len(got))
	}
	if got := RawPath(""); got != "/" {
		t.Fatalf("RawPath empty = %q", got)
	}
	if got := RawPath("/" + strings.Repeat("a/", 80)); len(got) > 96 {
		t.Fatalf("RawPath not clipped: %d", len(got))
	}
	if CodeOf(nil) != 0 || CodeOf(NewError(ErrNoPlan, "x")) != ErrNoPlan || CodeOf(bytes.ErrTooLarge) != ErrInternal {
		t.Fatal("CodeOf mapping")
	}
}
