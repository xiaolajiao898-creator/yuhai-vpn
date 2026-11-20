-- +goose Up
-- 连接诊断加线路、国家和耗时，后台「连接诊断」可以按国家/线路筛选。
-- 只追加列和索引，不改 00049 已有的列和权限（表级授权已覆盖新列）。
-- stage 没有 CHECK：成功连上的上报用 stage='connected'，由 API 校验取值。
ALTER TABLE client_connect_diagnostics
  ADD COLUMN line_id      TEXT    NOT NULL DEFAULT '',
  ADD COLUMN country_code TEXT    NOT NULL DEFAULT '',
  ADD COLUMN elapsed_ms   INTEGER NOT NULL DEFAULT 0;

ALTER TABLE client_connect_diagnostics
  ADD CONSTRAINT client_connect_diagnostics_line_len CHECK (char_length(line_id) <= 64),
  ADD CONSTRAINT client_connect_diagnostics_country CHECK (country_code = '' OR country_code ~ '^[A-Z]{2}$'),
  ADD CONSTRAINT client_connect_diagnostics_elapsed CHECK (elapsed_ms BETWEEN 0 AND 600000);

CREATE INDEX client_connect_diagnostics_by_country ON client_connect_diagnostics (country_code, created_at DESC);
CREATE INDEX client_connect_diagnostics_by_line ON client_connect_diagnostics (line_id, created_at DESC);

-- +goose Down
DROP INDEX IF EXISTS client_connect_diagnostics_by_line;
DROP INDEX IF EXISTS client_connect_diagnostics_by_country;
ALTER TABLE client_connect_diagnostics DROP CONSTRAINT IF EXISTS client_connect_diagnostics_elapsed;
ALTER TABLE client_connect_diagnostics DROP CONSTRAINT IF EXISTS client_connect_diagnostics_country;
ALTER TABLE client_connect_diagnostics DROP CONSTRAINT IF EXISTS client_connect_diagnostics_line_len;
ALTER TABLE client_connect_diagnostics DROP COLUMN IF EXISTS elapsed_ms;
ALTER TABLE client_connect_diagnostics DROP COLUMN IF EXISTS country_code;
ALTER TABLE client_connect_diagnostics DROP COLUMN IF EXISTS line_id;
