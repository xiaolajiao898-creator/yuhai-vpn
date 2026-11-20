package worldvpn

import (
	"context"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/yuhai-vpn/server/internal/fieldenc"
)

// 迁移 51 之后：续费标记只能落在没记账的 PENDING 上；REVIEW 是合法状态，
// 且停在 REVIEW 的用户不会按旧到期日被删批发账号。
func TestRenewMarkAndReviewIntegration(t *testing.T) {
	dsn, ownerDSN := os.Getenv("TEST_DATABASE_URL"), os.Getenv("TEST_MIGRATE_DATABASE_URL")
	if dsn == "" || ownerDSN == "" {
		t.Skip("set TEST_DATABASE_URL and TEST_MIGRATE_DATABASE_URL to an isolated migrated database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	appCfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	owner, err := pgxpool.New(ctx, ownerDSN)
	if err != nil {
		t.Fatal(err)
	}
	defer owner.Close()
	schema := "worldvpn_renew_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]
	quoted := pgx.Identifier{schema}.Sanitize()
	if _, err = owner.Exec(ctx, "CREATE SCHEMA "+quoted); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		c, stop := context.WithTimeout(context.Background(), 10*time.Second)
		defer stop()
		_, _ = owner.Exec(c, "DROP SCHEMA "+quoted+" CASCADE")
	})
	for _, table := range []string{"users", "subscriptions", "worldvpn_accounts", "worldvpn_grants", "worldvpn_peers"} {
		q := "CREATE TABLE " + pgx.Identifier{schema, table}.Sanitize() + " (LIKE " + pgx.Identifier{"public", table}.Sanitize() + " INCLUDING ALL)"
		if _, err = owner.Exec(ctx, q); err != nil {
			t.Fatal(err)
		}
	}
	role := pgx.Identifier{appCfg.ConnConfig.User}.Sanitize()
	for _, q := range []string{
		"GRANT USAGE ON SCHEMA " + quoted + " TO " + role,
		"GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA " + quoted + " TO " + role,
	} {
		if _, err = owner.Exec(ctx, q); err != nil {
			t.Fatal(err)
		}
	}
	appCfg.ConnConfig.RuntimeParams["search_path"] = schema
	pool, err := pgxpool.NewWithConfig(ctx, appCfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	cipher, err := fieldenc.New("test-key", []byte("0123456789abcdef0123456789abcdef"))
	if err != nil {
		t.Fatal(err)
	}
	store := &PG{Pool: pool, Cipher: cipher}
	now := time.Date(2026, 11, 21, 0, 0, 0, 0, time.UTC)

	var userID, grantID int64
	if err = pool.QueryRow(ctx, `INSERT INTO users(account_no, secret_lookup, invite_code) VALUES ('8302571644', $1, 'INVITECODE12') RETURNING id`, strings.Repeat("ab", 32)).Scan(&userID); err != nil {
		t.Fatal(err)
	}
	if _, err = pool.Exec(ctx, `INSERT INTO subscriptions(user_id, tier, expire_at) VALUES ($1, 1, $2)`, userID, now.AddDate(0, 2, 0)); err != nil {
		t.Fatal(err)
	}
	if err = pool.QueryRow(ctx, `INSERT INTO worldvpn_grants(source, source_id, user_id, period_months, status) VALUES ('ORDER', 1, $1, 1, 'PENDING') RETURNING id`, userID).Scan(&grantID); err != nil {
		t.Fatal(err)
	}
	if err = store.MarkRenewAttempt(ctx, grantID, now, "2026-12-01"); err != nil {
		t.Fatal(err)
	}
	grants, err := store.PendingGrants(ctx, 10)
	if err != nil || len(grants) != 1 || grants[0].RenewAttemptAt == nil || !grants[0].RenewAttemptAt.Equal(now) || grants[0].RenewExpireBefore != "2026-12-01" {
		t.Fatalf("mark not read back: %+v %v", grants, err)
	}
	if err = store.ClearRenewAttempt(ctx, grantID); err != nil {
		t.Fatal(err)
	}
	if grants, _ = store.PendingGrants(ctx, 10); grants[0].RenewAttemptAt != nil || grants[0].RenewExpireBefore != "" {
		t.Fatalf("mark not cleared: %+v", grants[0])
	}
	if err = store.RememberBilling(ctx, grantID, "wvpn-7", "pw"); err != nil {
		t.Fatal(err)
	}
	if err = store.MarkRenewAttempt(ctx, grantID, now, ""); err == nil {
		t.Fatal("a billed grant must not take a new renew mark")
	}

	// REVIEW 是合法状态；有 REVIEW 时旧到期日过了也不删批发账号。
	if err = store.FinishGrant(ctx, grantID, "REVIEW", "renew outcome unknown"); err != nil {
		t.Fatal(err)
	}
	if err = store.SaveAccount(ctx, account{UserID: userID, Username: "wvpn-7", Password: "pw", Status: "ACTIVE",
		ExpireAt: now.Add(-time.Hour), Source: "ORDER", Sandbox: true}); err != nil {
		t.Fatal(err)
	}
	rows, err := store.AccountsToDisable(ctx, now)
	if err != nil || len(rows) != 0 {
		t.Fatalf("account under review picked for deletion: %+v %v", rows, err)
	}
	if err = store.FinishGrant(ctx, grantID, "DONE", ""); err != nil {
		t.Fatal(err)
	}
	if rows, err = store.AccountsToDisable(ctx, now); err != nil || len(rows) != 1 {
		t.Fatalf("expired account without review should be disabled: %+v %v", rows, err)
	}
	if _, err = pool.Exec(ctx, `UPDATE worldvpn_grants SET status='BOGUS' WHERE id=$1`, grantID); err == nil {
		t.Fatal("status check constraint lost")
	}

	// docs/批发续费人工核对.md 里的 SQL 原样执行：查询能跑，两种改法各改一条、改完能被 worker 读回。
	runbook := runbookSQL(t)
	var reviewID int64
	if err = pool.QueryRow(ctx, `INSERT INTO worldvpn_grants(source, source_id, user_id, period_months, status) VALUES ('ORDER', 2, $1, 1, 'PENDING') RETURNING id`, userID).Scan(&reviewID); err != nil {
		t.Fatal(err)
	}
	toReview := func() {
		t.Helper()
		if err := store.MarkRenewAttempt(ctx, reviewID, now, "2026-12-01"); err != nil {
			t.Fatal(err)
		}
		if err := store.FinishGrant(ctx, reviewID, "REVIEW", "renew outcome unknown"); err != nil {
			t.Fatal(err)
		}
	}
	exec := func(key string) int64 {
		t.Helper()
		q := strings.ReplaceAll(runbook[key], "<grant_id>", "$1")
		if strings.HasPrefix(strings.TrimSpace(strings.SplitN(q, "\n", 2)[1]), "SELECT") {
			rows, err := pool.Query(ctx, q, reviewID)
			if err != nil {
				t.Fatalf("%s: %v", key, err)
			}
			n := int64(0)
			for rows.Next() {
				n++
			}
			rows.Close()
			if err := rows.Err(); err != nil {
				t.Fatalf("%s: %v", key, err)
			}
			return n
		}
		tag, err := pool.Exec(ctx, q, reviewID)
		if err != nil {
			t.Fatalf("%s: %v", key, err)
		}
		return tag.RowsAffected()
	}
	pendingByID := func() *grant {
		t.Helper()
		grants, err := store.PendingGrants(ctx, 10)
		if err != nil {
			t.Fatal(err)
		}
		for i := range grants {
			if grants[i].ID == reviewID {
				return &grants[i]
			}
		}
		return nil
	}

	toReview()
	// 第一步的列表查询不带编号参数，单独执行。
	listRows, err := pool.Query(ctx, runbook["列出"])
	if err != nil {
		t.Fatalf("list query: %v", err)
	}
	listed := 0
	for listRows.Next() {
		listed++
	}
	listRows.Close()
	if listed != 1 {
		t.Fatalf("list query found %d REVIEW rows, want 1", listed)
	}
	if n := exec("已续上"); n != 1 {
		t.Fatalf("confirm update affected %d rows", n)
	}
	if g := pendingByID(); g == nil || g.RenewAttemptAt == nil || g.RenewExpireBefore != ManualRenewConfirmed {
		t.Fatalf("confirmed grant not read back as verified renewal: %+v", g)
	}
	if n := exec("已续上"); n != 0 {
		t.Fatal("confirm update must not touch a grant that is no longer REVIEW")
	}

	toReview()
	if n := exec("没续上"); n != 1 {
		t.Fatalf("retry update affected %d rows", n)
	}
	if g := pendingByID(); g == nil || g.RenewAttemptAt != nil || g.RenewExpireBefore != "" {
		t.Fatalf("retried grant still carries a renew mark: %+v", g)
	}
	if n := exec("处理后"); n != 1 {
		t.Fatalf("check query returned %d rows", n)
	}
}

// runbookSQL 取出 docs/批发续费人工核对.md 里的 SQL 代码块，按每块第一行注释里的关键词分开。
func runbookSQL(t *testing.T) map[string]string {
	t.Helper()
	doc, err := os.ReadFile("../../../docs/批发续费人工核对.md")
	if err != nil {
		t.Fatal(err)
	}
	out := map[string]string{}
	parts := strings.Split(string(doc), "```sql\n")
	for _, part := range parts[1:] {
		block := strings.SplitN(part, "```", 2)[0]
		first := strings.SplitN(block, "\n", 2)[0]
		for _, key := range []string{"列出", "已续上", "没续上", "处理后"} {
			if strings.HasPrefix(first, "-- "+key) {
				out[key] = block
			}
		}
	}
	for _, key := range []string{"列出", "已续上", "没续上", "处理后"} {
		if out[key] == "" {
			t.Fatalf("runbook block %q missing from docs/批发续费人工核对.md", key)
		}
	}
	if !strings.Contains(out["已续上"], "'"+ManualRenewConfirmed+"'") {
		t.Fatal("runbook confirm marker differs from ManualRenewConfirmed")
	}
	return out
}
