package worldvpn

import (
	"log/slog"
	"strconv"
	"time"

	"github.com/gin-gonic/gin"

	"github.com/yuhai-vpn/server/internal/auth"
	"github.com/yuhai-vpn/server/internal/httpx"
)

// Handler 把批发线路接到 App 已有的登录态上。未配置时返回 50303，不访问 WorldVPN。
type Handler struct {
	Svc *Service
	MW  *auth.Middleware
}

func (h *Handler) Mount(v1 *gin.RouterGroup) {
	dev := func(c *gin.Context) string { return strconv.FormatInt(httpx.DeviceID(c), 10) }
	v1.GET("/worldvpn/lines", h.MW.S1(), h.MW.RateLimit("worldvpn_lines_dev", 20, time.Minute, false, dev), h.lines)
	v1.POST("/connect/worldvpn", h.MW.S2(), h.MW.RateLimit("worldvpn_connect_dev", 30, time.Minute, false, dev), h.connect)
	v1.POST("/connect/worldvpn/release", h.MW.S2(), h.MW.RateLimit("worldvpn_release_dev", 30, time.Minute, false, dev), h.release)
}

func (h *Handler) lines(c *gin.Context) {
	if h.Svc == nil {
		httpx.Fail(c, httpx.NewError(httpx.ErrMaintenance, "批发线路未配置"))
		return
	}
	items, err := h.Svc.Lines(WithRequestID(c.Request.Context(), httpx.RequestID(c)), httpx.UserID(c))
	if err != nil {
		httpx.Fail(c, err)
		return
	}
	c.Header("Cache-Control", "private, no-cache")
	httpx.OK(c, gin.H{"lines": items})
}

type connectInput struct {
	LineID string `json:"line_id"`
}

func (h *Handler) connect(c *gin.Context) {
	start := time.Now()
	var in connectInput
	var err error
	defer func() { h.logResult(c, "worldvpn connect", in.LineID, start, err) }()
	if h.Svc == nil {
		err = httpx.NewError(httpx.ErrMaintenance, "批发线路未配置")
		httpx.Fail(c, err)
		return
	}
	if bindErr := c.ShouldBindJSON(&in); bindErr != nil {
		err = httpx.NewError(httpx.ErrBadRequest, "参数格式错误")
		httpx.Fail(c, err)
		return
	}
	var out Issued
	out, err = h.Svc.Connect(WithRequestID(c.Request.Context(), httpx.RequestID(c)), httpx.UserID(c), httpx.DeviceID(c), in.LineID)
	if err != nil {
		httpx.Fail(c, err)
		return
	}
	c.Header("Cache-Control", "no-store")
	httpx.OK(c, out)
}

func (h *Handler) release(c *gin.Context) {
	start := time.Now()
	var err error
	defer func() { h.logResult(c, "worldvpn release", "", start, err) }()
	if h.Svc == nil {
		httpx.OK(c, gin.H{"released": false})
		return
	}
	if err = h.Svc.Release(c.Request.Context(), httpx.UserID(c), httpx.DeviceID(c)); err != nil {
		httpx.Fail(c, err)
		return
	}
	c.Header("Cache-Control", "no-store")
	httpx.OK(c, gin.H{"released": true})
}

// logResult 每次连接、释放都记一行结果（成功也记），按线路、国家、版本就能查出哪条线在失败。
// 不记口令、配置和对端地址。4xx 是用户侧原因（没套餐、设备满了），记 INFO；5xx 记 WARN。
func (h *Handler) logResult(c *gin.Context, msg, lineID string, start time.Time, err error) {
	result, level := "ok", slog.LevelInfo
	if err != nil {
		code := httpx.CodeOf(err)
		result = strconv.Itoa(int(code))
		if code.HTTPStatus() >= 500 {
			level = slog.LevelWarn
		}
	}
	attrs := []any{
		"request_id", httpx.RequestID(c),
		"user", httpx.UserID(c),
		"device", httpx.DeviceID(c),
		"platform", httpx.SafeToken(c.GetHeader(httpx.HeaderPlatform), 16),
		"app_version", httpx.SafeToken(c.GetHeader(httpx.HeaderAppVersion), 32),
		"ms", time.Since(start).Milliseconds(),
		"result", result,
	}
	if lineID != "" {
		attrs = append(attrs, "line", httpx.SafeToken(lineID, 24))
		if h.Svc != nil {
			attrs = append(attrs, "country", h.Svc.LineCountry(lineID))
		}
	}
	slog.Log(c.Request.Context(), level, msg, attrs...)
}
