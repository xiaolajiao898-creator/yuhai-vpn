package clientdiag

import (
	"context"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/yuhai-vpn/server/internal/httpx"
)

var errBad = httpx.NewError(httpx.ErrBadRequest, "诊断内容无效")

// Report 是一条已经去掉私钥的连接诊断：失败时一条，连上后也一条（stage=connected）。
type Report struct {
	UserID       int64
	DeviceID     int64
	AppVersion   string
	Platform     string
	Stage        string
	ErrorCode    string
	ErrorText    string
	ServiceState string
	LogSummary   string
	LineID       string
	CountryCode  string
	ElapsedMS    int64
}

// Item 是后台列表里的一行。编号用十进制字符串，避免后台页面把大整数收成浮点。
type Item struct {
	ID           string    `json:"id"`
	UserID       string    `json:"user_id"`
	DeviceID     string    `json:"device_id"`
	AppVersion   string    `json:"app_version"`
	Platform     string    `json:"platform"`
	Stage        string    `json:"stage"`
	ErrorCode    string    `json:"error_code"`
	ErrorText    string    `json:"error_text"`
	ServiceState string    `json:"service_state"`
	LogSummary   string    `json:"log_summary"`
	LineID       string    `json:"line_id"`
	CountryCode  string    `json:"country_code"`
	ElapsedMS    int64     `json:"elapsed_ms"`
	CreatedAt    time.Time `json:"created_at"`
}

// StageConnected 是「这次连上了」的上报，用来和失败放在一起算成功率。
const StageConnected = "connected"

var stages = map[string]bool{
	"prepare": true, "install": true, "service": true, "handshake": true, "connect": true,
	StageConnected: true,
}

var keyPattern = regexp.MustCompile(`[A-Za-z0-9+/]{43}=`)
var privateKeyLine = regexp.MustCompile(`(?i)(private\s*key\s*[=:]\s*)\S+`)
var errorCodePattern = regexp.MustCompile(`^[A-Za-z0-9_.:-]{1,64}$`)
var lineIDPattern = regexp.MustCompile(`^[A-Za-z0-9_.:-]{1,64}$`)
var countryPattern = regexp.MustCompile(`^[A-Z]{2}$`)

// maxElapsedMS：客户端报的耗时超过 10 分钟按 10 分钟记（与库里约束一致）。
const maxElapsedMS = 600000

// Redact 去掉 WireGuard 私钥，并丢掉控制字符。日志只留尾部。
func Redact(raw string, limit int, tail bool) string {
	text := strings.Map(func(r rune) rune {
		if r == '\n' || r == '\t' || r == '\r' || r >= 0x20 {
			return r
		}
		return -1
	}, raw)
	text = keyPattern.ReplaceAllString(text, "[redacted]")
	text = privateKeyLine.ReplaceAllString(text, "${1}[redacted]")
	text = strings.TrimSpace(text)
	runes := []rune(text)
	if limit > 0 && len(runes) > limit {
		if tail {
			text = string(runes[len(runes)-limit:])
		} else {
			text = string(runes[:limit])
		}
	}
	return text
}

// Normalize 校验客户端上报，并把密钥从每一段文本里去掉。
func Normalize(in Report) (Report, error) {
	in.Stage = strings.TrimSpace(in.Stage)
	if !stages[in.Stage] {
		return Report{}, errBad
	}
	in.ErrorCode = strings.TrimSpace(in.ErrorCode)
	if in.ErrorCode != "" && !errorCodePattern.MatchString(in.ErrorCode) {
		return Report{}, errBad
	}
	in.ErrorText = Redact(in.ErrorText, 500, false)
	in.ServiceState = Redact(in.ServiceState, 200, false)
	in.LogSummary = Redact(in.LogSummary, 2000, true)
	in.AppVersion = token(in.AppVersion, 32)
	in.Platform = token(in.Platform, 16)
	in.LineID = strings.TrimSpace(in.LineID)
	if in.LineID != "" && !lineIDPattern.MatchString(in.LineID) {
		return Report{}, errBad
	}
	in.CountryCode = strings.ToUpper(strings.TrimSpace(in.CountryCode))
	if in.CountryCode != "" && !countryPattern.MatchString(in.CountryCode) {
		return Report{}, errBad
	}
	if in.ElapsedMS < 0 {
		in.ElapsedMS = 0
	}
	if in.ElapsedMS > maxElapsedMS {
		in.ElapsedMS = maxElapsedMS
	}
	if in.UserID <= 0 || in.DeviceID <= 0 {
		return Report{}, errBad
	}
	return in, nil
}

func token(v string, n int) string {
	v = strings.TrimSpace(v)
	var b strings.Builder
	for _, r := range v {
		if r > 127 || unicode.IsControl(r) {
			continue
		}
		b.WriteRune(r)
		if b.Len() >= n {
			break
		}
	}
	return b.String()
}

// PG 把诊断追加进 client_connect_diagnostics，并给后台分页列出。
type PG struct {
	Pool *pgxpool.Pool
}

func (p *PG) Insert(ctx context.Context, row Report) error {
	_, err := p.Pool.Exec(ctx, `
INSERT INTO client_connect_diagnostics
  (user_id, device_id, app_version, platform, stage, error_code, error_text, service_state, log_summary,
   line_id, country_code, elapsed_ms)
VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
		row.UserID, row.DeviceID, row.AppVersion, row.Platform, row.Stage,
		row.ErrorCode, row.ErrorText, row.ServiceState, row.LogSummary,
		row.LineID, row.CountryCode, row.ElapsedMS)
	return err
}

// legacyVersion 是 1.0.4 及以前客户端写死在请求头里的版本号，不代表真实安装版本。
const legacyVersion = "1.0.0+100"

// DeviceAppVersion 取设备注册时记下的真实版本号（注册请求体里是 PackageInfo 读出来的）。
// 老客户端请求头写死 1.0.0+100，诊断里用它补上。查不到返回空串。
func (p *PG) DeviceAppVersion(ctx context.Context, userID, deviceID int64) string {
	var v *string
	if err := p.Pool.QueryRow(ctx, `SELECT app_version FROM devices WHERE id=$1 AND user_id=$2`, deviceID, userID).Scan(&v); err != nil || v == nil {
		return ""
	}
	return token(*v, 32)
}

// NeedsDeviceVersion 判断请求头里的版本号是否不可信，需要回落到设备表。
func NeedsDeviceVersion(header string) bool {
	return header == "" || header == legacyVersion
}

// Filter 是后台列表的筛选条件，空值表示不筛。
type Filter struct {
	UserID     int64
	DeviceID   int64
	Country    string // 两位国家代码
	LineID     string
	Platform   string
	AppVersion string // 前缀匹配：填 1.0.5 能查到 1.0.5+160
	Stage      string
	ErrorCode  string
	Outcome    string // ok = 只看连上的；fail = 只看失败的
}

// Validate 校验后台传来的筛选值，格式不对直接拒绝，不拼进 SQL。
func (f *Filter) Validate() error {
	f.Country = strings.ToUpper(strings.TrimSpace(f.Country))
	if f.Country != "" && !countryPattern.MatchString(f.Country) {
		return errBad
	}
	for _, v := range []string{f.LineID, f.ErrorCode} {
		if v != "" && !lineIDPattern.MatchString(v) {
			return errBad
		}
	}
	if f.Platform != "" && token(f.Platform, 16) != f.Platform {
		return errBad
	}
	if f.AppVersion != "" && (token(f.AppVersion, 32) != f.AppVersion || strings.ContainsAny(f.AppVersion, `%_\`)) {
		return errBad
	}
	if f.Stage != "" && !stages[f.Stage] {
		return errBad
	}
	if f.Outcome != "" && f.Outcome != "ok" && f.Outcome != "fail" {
		return errBad
	}
	return nil
}

func (f Filter) where() (string, []any) {
	var conds []string
	var args []any
	add := func(cond string, v any) {
		args = append(args, v)
		conds = append(conds, strings.ReplaceAll(cond, "?", "$"+itoa(len(args))))
	}
	if f.UserID > 0 {
		add("user_id = ?", f.UserID)
	}
	if f.DeviceID > 0 {
		add("device_id = ?", f.DeviceID)
	}
	if f.Country != "" {
		add("country_code = ?", f.Country)
	}
	if f.LineID != "" {
		add("line_id = ?", f.LineID)
	}
	if f.Platform != "" {
		add("upper(platform) = upper(?)", f.Platform)
	}
	if f.AppVersion != "" {
		add("app_version LIKE ?", f.AppVersion+"%")
	}
	if f.Stage != "" {
		add("stage = ?", f.Stage)
	}
	if f.ErrorCode != "" {
		add("error_code = ?", f.ErrorCode)
	}
	switch f.Outcome {
	case "ok":
		add("stage = ?", StageConnected)
	case "fail":
		add("stage <> ?", StageConnected)
	}
	if len(conds) == 0 {
		return "WHERE TRUE", args
	}
	return "WHERE " + strings.Join(conds, " AND "), args
}

func (p *PG) List(ctx context.Context, f Filter, limit, offset int) ([]Item, int64, error) {
	where, args := f.where()
	var total int64
	if err := p.Pool.QueryRow(ctx, "SELECT count(*) FROM client_connect_diagnostics "+where, args...).Scan(&total); err != nil {
		return nil, 0, err
	}
	limitPos := len(args) + 1
	offsetPos := len(args) + 2
	args = append(args, limit, offset)
	query := "SELECT id, user_id, device_id, app_version, platform, stage, error_code, error_text, service_state, log_summary, line_id, country_code, elapsed_ms, created_at FROM client_connect_diagnostics " +
		where + " ORDER BY created_at DESC, id DESC LIMIT $" + itoa(limitPos) + " OFFSET $" + itoa(offsetPos)
	rows, err := p.Pool.Query(ctx, query, args...)
	if err != nil {
		return nil, 0, err
	}
	defer rows.Close()
	out := []Item{}
	for rows.Next() {
		var item Item
		var id, user, device int64
		var elapsed int32
		if err := rows.Scan(&id, &user, &device, &item.AppVersion, &item.Platform, &item.Stage, &item.ErrorCode, &item.ErrorText, &item.ServiceState, &item.LogSummary, &item.LineID, &item.CountryCode, &elapsed, &item.CreatedAt); err != nil {
			return nil, 0, err
		}
		item.ID = itoa64(id)
		item.UserID = itoa64(user)
		item.DeviceID = itoa64(device)
		item.ElapsedMS = int64(elapsed)
		item.ErrorText = Redact(item.ErrorText, 500, false)
		item.LogSummary = Redact(item.LogSummary, 2000, true)
		item.ServiceState = Redact(item.ServiceState, 200, false)
		out = append(out, item)
	}
	return out, total, rows.Err()
}

func itoa(n int) string {
	return strconv.Itoa(n)
}

func itoa64(n int64) string {
	return strconv.FormatInt(n, 10)
}
