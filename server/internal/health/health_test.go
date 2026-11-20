package health

import (
	"context"
	"errors"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/gin-gonic/gin"
)

func TestReadyReportsEachCheckWithoutDetails(t *testing.T) {
	gin.SetMode(gin.TestMode)
	calls := 0
	dbErr := errors.New("dial tcp db.example.invalid:5432: connection refused password=CANARY_DB_PASSWORD")
	r := gin.New()
	r.GET("/readyz", Ready(
		Check{Name: "db", Run: func(context.Context) error { calls++; return dbErr }},
		Check{Name: "redis", Run: func(context.Context) error { return nil }},
	))
	w := httptest.NewRecorder()
	r.ServeHTTP(w, httptest.NewRequest("GET", "/readyz", nil))
	body := w.Body.String()
	if w.Code != 503 || !strings.Contains(body, `"db":"fail"`) || !strings.Contains(body, `"redis":"ok"`) {
		t.Fatalf("%d %s", w.Code, body)
	}
	if strings.Contains(body, "CANARY_DB_PASSWORD") || strings.Contains(body, "example.invalid") {
		t.Fatalf("leaked error detail: %s", body)
	}
	// 2 秒内再探，直接用缓存，不再打数据库。
	w = httptest.NewRecorder()
	r.ServeHTTP(w, httptest.NewRequest("GET", "/readyz", nil))
	if calls != 1 || w.Code != 503 {
		t.Fatalf("cache not used: calls=%d code=%d", calls, w.Code)
	}
}

func TestReadyOKWhenAllChecksPass(t *testing.T) {
	gin.SetMode(gin.TestMode)
	r := gin.New()
	r.GET("/readyz", Ready(Check{Name: "db", Run: func(ctx context.Context) error {
		if _, ok := ctx.Deadline(); !ok {
			return errors.New("no deadline")
		}
		return nil
	}}))
	w := httptest.NewRecorder()
	r.ServeHTTP(w, httptest.NewRequest("GET", "/readyz", nil))
	if w.Code != 200 || !strings.Contains(w.Body.String(), `"status":"ok"`) {
		t.Fatalf("%d %s", w.Code, w.Body.String())
	}
}
