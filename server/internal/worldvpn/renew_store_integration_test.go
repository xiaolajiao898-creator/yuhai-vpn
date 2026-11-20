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
}
