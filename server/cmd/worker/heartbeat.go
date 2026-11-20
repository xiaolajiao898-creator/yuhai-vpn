package main

import (
	"context"
	"log/slog"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// heartbeatEvery：worker 多久打一行心跳。之前成功只记 DEBUG，线上看不出 worker 还活着。
const heartbeatEvery = 10 * time.Minute

// jobBook 记每个任务这一段时间跑了几次、失败几次、最慢多久，以及连续失败了几次。
type jobBook struct {
	mu    sync.Mutex
	stats map[string]*jobStat
}

type jobStat struct {
	runs, fails int   // 本次心跳窗口内
	maxMS       int64 // 本次心跳窗口内最慢一次
	streak      int   // 连续失败次数，成功后清零
}

func newJobBook() *jobBook { return &jobBook{stats: map[string]*jobStat{}} }

// record 记一次运行。返回值：这次成功、且之前连续失败了 n 次（n>0 时调用方记「已恢复」）。
func (b *jobBook) record(name string, ms int64, err error) (recoveredAfter int) {
	b.mu.Lock()
	defer b.mu.Unlock()
	st := b.stats[name]
	if st == nil {
		st = &jobStat{}
		b.stats[name] = st
	}
	st.runs++
	if ms > st.maxMS {
		st.maxMS = ms
	}
	if err != nil {
		st.fails++
		st.streak++
		return 0
	}
	recoveredAfter = st.streak
	st.streak = 0
	return recoveredAfter
}

// heartbeat 汇总本窗口并清零窗口计数（连续失败数保留）。返回日志字段。
func (b *jobBook) heartbeat() []any {
	b.mu.Lock()
	defer b.mu.Unlock()
	runs, fails := 0, 0
	var failing []string
	slowest, slowestMS := "", int64(0)
	for name, st := range b.stats {
		runs += st.runs
		fails += st.fails
		if st.streak > 0 {
			failing = append(failing, name)
		}
		if st.maxMS > slowestMS {
			slowest, slowestMS = name, st.maxMS
		}
		st.runs, st.fails, st.maxMS = 0, 0, 0
	}
	sort.Strings(failing)
	return []any{"runs", runs, "fails", fails, "failing", strings.Join(failing, ","), "slowest", slowest, "slowest_ms", slowestMS}
}

// runHeartbeat 每 10 分钟打一行 worker heartbeat：各任务跑了几次、失败几次、谁在连续失败、
// 数据库能不能答话，以及批发开通还有几笔没处理完（REVIEW 要人工核对，单独 WARN）。
func runHeartbeat(ctx context.Context, book *jobBook, pool *pgxpool.Pool, started time.Time) {
	t := time.NewTicker(heartbeatEvery)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			attrs := append([]any{"uptime_s", int64(time.Since(started).Seconds())}, book.heartbeat()...)
			attrs = append(attrs, "db", dbState(ctx, pool))
			pending, review, ok := grantBacklog(ctx, pool)
			if ok {
				attrs = append(attrs, "wv_pending", pending, "wv_review", review)
			}
			slog.Info("worker heartbeat", attrs...)
			if ok && review > 0 {
				slog.Warn("worldvpn grants waiting for review", "count", review)
			}
		}
	}
}

func dbState(ctx context.Context, pool *pgxpool.Pool) string {
	c, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	if err := pool.Ping(c); err != nil {
		return "fail"
	}
	return "ok"
}

func grantBacklog(ctx context.Context, pool *pgxpool.Pool) (pending, review int, ok bool) {
	c, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	err := pool.QueryRow(c, `SELECT count(*) FILTER (WHERE status='PENDING'), count(*) FILTER (WHERE status='REVIEW') FROM worldvpn_grants`).Scan(&pending, &review)
	return pending, review, err == nil
}
