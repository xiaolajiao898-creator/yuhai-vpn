package worldvpn

import (
	"context"
	"errors"
	"testing"
	"time"
)

// listingAPI 给 fakeAPI 加上 getAccounts，模拟批发侧到期日：每次真正续上就往后推一个月。
type listingAPI struct {
	*fakeAPI
	user    string
	listErr error
	missing bool
}

func (l *listingAPI) GetAccounts(context.Context) ([][3]string, error) {
	if l.listErr != nil {
		return nil, l.listErr
	}
	if l.missing {
		return [][3]string{{"1", "someone-else", "2027-01-01"}}, nil
	}
	exp := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC).AddDate(0, l.fakeAPI.applied, 0)
	return [][3]string{{"1", "someone-else", "2027-01-01"}, {"2", l.user, exp.Format("2006-01-02")}}, nil
}

func renewSetup(now time.Time) (*memStore, *fakeAPI) {
	mem := newMem()
	mem.users[7] = "8302571644"
	mem.sub[7] = now.Add(60 * 24 * time.Hour)
	mem.accounts[7] = account{UserID: 7, Username: "wvpn-7", Password: "pw", Status: "ACTIVE", ExpireAt: now.Add(48 * time.Hour), Source: "ORDER", Sandbox: true}
	mem.grants = []grant{{ID: 1, UserID: 7, Months: 1, Source: "ORDER"}}
	return mem, &fakeAPI{}
}

// 续费请求其实已经在批发侧生效、只是响应丢了：下一轮不能再续一次。
func TestRenewTimeoutAfterChargeIsNotRepeated(t *testing.T) {
	now := time.Date(2026, 11, 21, 0, 0, 0, 0, time.UTC)
	mem, api := renewSetup(now)
	api.renewErrs = []error{appliedButLost{errors.New("worldvpn: renewVPN 请求失败")}}
	svc := &Service{Settings: Settings{Username: "u", Password: "p", Sandbox: true}, API: &listingAPI{fakeAPI: api, user: "wvpn-7"}, Store: mem, Clock: clockAt(now)}
	st, err := svc.RunWithStats(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if st.GrantsFailed != 1 || mem.grants[0].RenewAttemptAt == nil || mem.grants[0].RenewExpireBefore != "2026-12-01" {
		t.Fatalf("first attempt: stats=%+v grant=%+v", st, mem.grants[0])
	}
	if _, err := svc.RunWithStats(context.Background()); err != nil {
		t.Fatal(err)
	}
	if api.renews != 1 || api.applied != 1 || mem.done[1] != "DONE" || !mem.grants[0].Billed {
		t.Fatalf("renewed twice or not billed: renews=%d applied=%d done=%q", api.renews, api.applied, mem.done[1])
	}
}

// 超时但批发侧没生效（到期日没动）：下一轮可以再续，而且只续上一次。
func TestRenewTimeoutWithoutChargeRetries(t *testing.T) {
	now := time.Date(2026, 11, 21, 0, 0, 0, 0, time.UTC)
	mem, api := renewSetup(now)
	api.renewErrs = []error{errors.New("worldvpn: renewVPN 请求失败")}
	svc := &Service{Settings: Settings{Username: "u", Password: "p", Sandbox: true}, API: &listingAPI{fakeAPI: api, user: "wvpn-7"}, Store: mem, Clock: clockAt(now)}
	for i := 0; i < 2; i++ {
		if err := svc.Run(context.Background()); err != nil {
			t.Fatal(err)
		}
	}
	if api.renews != 2 || api.applied != 1 || mem.done[1] != "DONE" {
		t.Fatalf("renews=%d applied=%d done=%q", api.renews, api.applied, mem.done[1])
	}
}

// 上游明确拒绝（余额不足之类）没有扣点：清掉标记，照常重试，不转人工。
func TestRenewRejectedClearsMark(t *testing.T) {
	now := time.Date(2026, 11, 21, 0, 0, 0, 0, time.UTC)
	mem, api := renewSetup(now)
	api.renewErrs = []error{&APIError{Action: "renewVPN", Message: "insufficient credit", Rejected: true}}
	svc := &Service{Settings: Settings{Username: "u", Password: "p", Sandbox: true}, API: api, Store: mem, Clock: clockAt(now)}
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if mem.grants[0].RenewAttemptAt != nil || mem.done[1] != "PENDING" {
		t.Fatalf("rejected attempt left a mark: %+v done=%q", mem.grants[0], mem.done[1])
	}
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if api.renews != 2 || api.applied != 1 || mem.done[1] != "DONE" {
		t.Fatalf("renews=%d applied=%d done=%q", api.renews, api.applied, mem.done[1])
	}
}

// 结果不明又核对不了（没有到期日基线）：转 REVIEW，不再自动续，也不按旧到期日删批发账号。
func TestRenewUnknownOutcomeGoesToReview(t *testing.T) {
	now := time.Date(2026, 11, 21, 0, 0, 0, 0, time.UTC)
	mem, api := renewSetup(now)
	api.renewErrs = []error{errors.New("worldvpn: renewVPN 读取失败")}
	clk := clockAt(now)
	svc := &Service{Settings: Settings{Username: "u", Password: "p", Sandbox: true}, API: api, Store: mem, Clock: clk}
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	st, err := svc.RunWithStats(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if st.GrantsReview != 1 || mem.done[1] != "REVIEW" || api.renews != 1 {
		t.Fatalf("stats=%+v done=%q renews=%d", st, mem.done[1], api.renews)
	}
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if api.renews != 1 {
		t.Fatalf("REVIEW grant renewed again: %d", api.renews)
	}
	acc := mem.accounts[7]
	acc.ExpireAt = now.Add(-time.Hour)
	mem.accounts[7] = acc
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if api.deletes != 0 || mem.accounts[7].Status != "ACTIVE" {
		t.Fatalf("account under review was deleted: deletes=%d status=%s", api.deletes, mem.accounts[7].Status)
	}
}

// 批发列表暂时查不到：30 分钟内只重试核对，不续；过了窗口转 REVIEW。
func TestRenewVerifyWaitsThenReviews(t *testing.T) {
	now := time.Date(2026, 11, 21, 0, 0, 0, 0, time.UTC)
	mem, api := renewSetup(now)
	api.renewErrs = []error{errors.New("worldvpn: renewVPN 请求失败")}
	list := &listingAPI{fakeAPI: api, user: "wvpn-7"}
	adj := &adjustable{t: now}
	svc := &Service{Settings: Settings{Username: "u", Password: "p", Sandbox: true}, API: list, Store: mem, Clock: adj}
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	list.listErr = errors.New("worldvpn: getAccounts 请求失败")
	adj.t = now.Add(10 * time.Minute)
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if api.renews != 1 || mem.done[1] != "PENDING" {
		t.Fatalf("inside window: renews=%d done=%q", api.renews, mem.done[1])
	}
	adj.t = now.Add(31 * time.Minute)
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if api.renews != 1 || mem.done[1] != "REVIEW" {
		t.Fatalf("after window: renews=%d done=%q", api.renews, mem.done[1])
	}
}

// 前一笔续费结果不明时，同一用户后一笔这轮不动，免得后一笔推了到期日让前一笔误判成已扣点。
func TestLaterGrantWaitsForUnresolvedRenew(t *testing.T) {
	now := time.Date(2026, 11, 21, 0, 0, 0, 0, time.UTC)
	mem, api := renewSetup(now)
	mem.grants = append(mem.grants, grant{ID: 2, UserID: 7, Months: 1, Source: "ORDER"})
	api.renewErrs = []error{errors.New("worldvpn: renewVPN 请求失败")}
	svc := &Service{Settings: Settings{Username: "u", Password: "p", Sandbox: true}, API: &listingAPI{fakeAPI: api, user: "wvpn-7"}, Store: mem, Clock: clockAt(now)}
	st, err := svc.RunWithStats(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if st.GrantsHeld != 1 || api.renews != 1 {
		t.Fatalf("later grant ran: stats=%+v renews=%d", st, api.renews)
	}
	if err := svc.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if mem.done[1] != "DONE" || mem.done[2] != "DONE" || api.applied != 2 {
		t.Fatalf("done=%v applied=%d renews=%d", mem.done, api.applied, api.renews)
	}
}

type adjustable struct{ t time.Time }

func (a *adjustable) Now() time.Time { return a.t }

// docs/批发续费人工核对.md 的两种处理：停在 REVIEW 后，人工到批发后台核对，
// 已续上 → 改回 PENDING 并在 renew_expire_before 写「已人工确认续上」，worker 只补记账不再扣点；
// 没续上 → 改回 PENDING 并清掉续费标记，worker 重新续一次。
func TestReviewManualResolution(t *testing.T) {
	toReview := func(t *testing.T, renewErr error) (*memStore, *fakeAPI, *listingAPI, *Service, *adjustable) {
		t.Helper()
		now := time.Date(2026, 11, 21, 0, 0, 0, 0, time.UTC)
		mem, api := renewSetup(now)
		api.renewErrs = []error{renewErr}
		list := &listingAPI{fakeAPI: api, user: "wvpn-7"}
		adj := &adjustable{t: now}
		svc := &Service{Settings: Settings{Username: "u", Password: "p", Sandbox: true}, API: list, Store: mem, Clock: adj}
		if err := svc.Run(context.Background()); err != nil {
			t.Fatal(err)
		}
		list.listErr = errors.New("worldvpn: getAccounts 请求失败")
		adj.t = now.Add(31 * time.Minute)
		if err := svc.Run(context.Background()); err != nil {
			t.Fatal(err)
		}
		if mem.done[1] != "REVIEW" || api.renews != 1 {
			t.Fatalf("setup: done=%q renews=%d", mem.done[1], api.renews)
		}
		list.listErr = nil
		adj.t = now.Add(2 * time.Hour)
		return mem, api, list, svc, adj
	}

	t.Run("批发侧已续上：只补记账", func(t *testing.T) {
		mem, api, _, svc, _ := toReview(t, appliedButLost{errors.New("worldvpn: renewVPN 请求失败")})
		mem.done[1] = "PENDING"
		mem.grants[0].RenewExpireBefore = ManualRenewConfirmed
		if err := svc.Run(context.Background()); err != nil {
			t.Fatal(err)
		}
		if api.renews != 1 || api.applied != 1 || mem.done[1] != "DONE" || !mem.grants[0].Billed {
			t.Fatalf("renews=%d applied=%d done=%q billed=%v", api.renews, api.applied, mem.done[1], mem.grants[0].Billed)
		}
	})

	t.Run("批发侧没续上：重新续一次", func(t *testing.T) {
		mem, api, _, svc, _ := toReview(t, errors.New("worldvpn: renewVPN 请求失败"))
		mem.done[1] = "PENDING"
		mem.grants[0].RenewAttemptAt = nil
		mem.grants[0].RenewExpireBefore = ""
		if err := svc.Run(context.Background()); err != nil {
			t.Fatal(err)
		}
		if api.renews != 2 || api.applied != 1 || mem.done[1] != "DONE" {
			t.Fatalf("renews=%d applied=%d done=%q", api.renews, api.applied, mem.done[1])
		}
	})
}
