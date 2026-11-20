// Package health 提供 /readyz：除了进程活着（/healthz），还要数据库、Redis 真能答话。
package health

import (
	"context"
	"log/slog"
	"net/http"
	"sync"
	"time"

	"github.com/gin-gonic/gin"

	"github.com/yuhai-vpn/server/internal/safelog"
)

// Check 是一项依赖检查，返回 nil 表示可用。
type Check struct {
	Name string
	Run  func(ctx context.Context) error
}

const (
	checkTimeout = time.Second
	cacheFor     = 2 * time.Second
)

type result struct {
	at     time.Time
	ok     bool
	checks map[string]string
}

// Ready 返回 GET /readyz 的处理函数：每项依赖 1 秒内答复才算就绪（200），否则 503。
// 结果缓存 2 秒，探活再密也打不到数据库上；响应只有每项 ok/fail，不带错误细节。
// 状态变化时记一行日志（变坏 WARN、恢复 INFO），不每次探活都记。
func Ready(checks ...Check) gin.HandlerFunc {
	var mu sync.Mutex
	var last result
	now := time.Now
	return func(c *gin.Context) {
		mu.Lock()
		defer mu.Unlock()
		if last.at.IsZero() || now().Sub(last.at) >= cacheFor {
			next := evaluate(c.Request.Context(), checks)
			next.at = now()
			if !last.at.IsZero() && next.ok != last.ok {
				if next.ok {
					slog.Info("readiness recovered", "checks", next.checks)
				} else {
					slog.Warn("readiness failed", "checks", next.checks)
				}
			}
			last = next
		}
		status, word := http.StatusOK, "ok"
		if !last.ok {
			status, word = http.StatusServiceUnavailable, "fail"
		}
		c.Header("Cache-Control", "no-store")
		c.JSON(status, gin.H{"status": word, "checks": last.checks})
	}
}

func evaluate(parent context.Context, checks []Check) result {
	out := result{ok: true, checks: make(map[string]string, len(checks))}
	for _, ch := range checks {
		ctx, cancel := context.WithTimeout(parent, checkTimeout)
		err := ch.Run(ctx)
		cancel()
		if err != nil {
			out.ok = false
			out.checks[ch.Name] = "fail"
			slog.Debug("readiness check failed", "check", ch.Name, "err", safelog.Error(err))
			continue
		}
		out.checks[ch.Name] = "ok"
	}
	return out
}
