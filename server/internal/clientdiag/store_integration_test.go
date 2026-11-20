package clientdiag

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// 迁移 50 之后：线路、国家、耗时能写进去，后台能按国家/线路/结果筛出来。
func TestInsertAndFilterIntegration(t *testing.T) {
	dsn, ownerDSN := os.Getenv("TEST_DATABASE_URL"), os.Getenv("TEST_MIGRATE_DATABASE_URL")
	if dsn == "" || ownerDSN == "" {
		t.Skip("set TEST_DATABASE_URL and TEST_MIGRATE_DATABASE_URL to an isolated migrated database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	owner, err := pgxpool.New(ctx, ownerDSN)
	if err != nil {
		t.Fatal(err)
	}
	defer owner.Close()
	// 用一个不会和别的测试撞上的用户号，测完删掉（应用角色没有 DELETE 权限，用迁移角色删）。
	const user = int64(990000000 + 50)
	t.Cleanup(func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		_, _ = owner.Exec(c, `DELETE FROM client_connect_diagnostics WHERE user_id=$1`, user)
	})
	store := &PG{Pool: pool}
	for _, r := range []Report{
		{UserID: user, DeviceID: 1, AppVersion: "1.0.5+160", Platform: "WINDOWS", Stage: "handshake", ErrorCode: "HANDSHAKE_TIMEOUT", LineID: "w11", CountryCode: "JP", ElapsedMS: 15000},
		{UserID: user, DeviceID: 1, AppVersion: "1.0.5+160", Platform: "WINDOWS", Stage: StageConnected, LineID: "w12", CountryCode: "SG", ElapsedMS: 2100},
		{UserID: user, DeviceID: 2, AppVersion: "1.0.4+156", Platform: "ANDROID", Stage: "connect", ErrorCode: "NO_PLAN", LineID: "w11", CountryCode: "JP"},
	} {
		row, err := Normalize(r)
		if err != nil {
			t.Fatal(err)
		}
		if err := store.Insert(ctx, row); err != nil {
			t.Fatal(err)
		}
	}
	check := func(f Filter, want int) []Item {
		t.Helper()
		f.UserID = user
		if err := f.Validate(); err != nil {
			t.Fatal(err)
		}
		items, total, err := store.List(ctx, f, 20, 0)
		if err != nil || int(total) != want || len(items) != want {
			t.Fatalf("filter %+v: total=%d items=%d err=%v", f, total, len(items), err)
		}
		return items
	}
	check(Filter{}, 3)
	jp := check(Filter{Country: "jp"}, 2)
	if jp[0].LineID != "w11" || jp[0].CountryCode != "JP" {
		t.Fatalf("row: %+v", jp[0])
	}
	check(Filter{LineID: "w12"}, 1)
	check(Filter{Outcome: "ok"}, 1)
	check(Filter{Outcome: "fail"}, 2)
	check(Filter{Platform: "windows"}, 2)
	check(Filter{AppVersion: "1.0.5"}, 2)
	ok := check(Filter{Outcome: "ok", Country: "SG"}, 1)
	if ok[0].ElapsedMS != 2100 || ok[0].Stage != StageConnected {
		t.Fatalf("connected row: %+v", ok[0])
	}
	check(Filter{ErrorCode: "NO_PLAN", DeviceID: 2}, 1)
}
