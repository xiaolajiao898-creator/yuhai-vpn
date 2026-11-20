-- +goose Up
-- 续费是「先在批发侧扣点、再写本地账」。两步之间超时、断线或写库失败，下一轮会再调一次
-- renewVPN，多扣一个月的点数。这里在调 renewVPN 之前先记下「要续了」和续费前批发侧的到期日：
-- 下一轮发现记过却没记账，先对到期日——变了说明上次已经扣过，只补记账；没变才再续；
-- 对不上就停在 REVIEW，等人工核对，不再自动扣第二次。
-- 只追加列、放宽状态取值，不改 00046/00047 的其它约束和权限（表级授权已覆盖新列）。
ALTER TABLE worldvpn_grants
  ADD COLUMN renew_attempt_at    TIMESTAMPTZ,
  ADD COLUMN renew_expire_before TEXT NOT NULL DEFAULT '';

ALTER TABLE worldvpn_grants
  ADD CONSTRAINT worldvpn_grants_renew_expire_len CHECK (char_length(renew_expire_before) <= 64);

ALTER TABLE worldvpn_grants DROP CONSTRAINT worldvpn_grants_status_check;
ALTER TABLE worldvpn_grants
  ADD CONSTRAINT worldvpn_grants_status_check CHECK (status IN ('PENDING','DONE','SKIPPED','REVIEW'));

-- +goose Down
-- 还有 REVIEW 的记录时拒绝回滚：改回 PENDING 会再自动续一次，正是这次要防的多扣点。
-- +goose StatementBegin
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM worldvpn_grants WHERE status = 'REVIEW') THEN
    RAISE EXCEPTION 'worldvpn_grants 还有 REVIEW 记录，先人工核对后改成 DONE 或 SKIPPED 再回滚';
  END IF;
END
$$;
-- +goose StatementEnd
ALTER TABLE worldvpn_grants DROP CONSTRAINT worldvpn_grants_status_check;
ALTER TABLE worldvpn_grants
  ADD CONSTRAINT worldvpn_grants_status_check CHECK (status IN ('PENDING','DONE','SKIPPED'));
ALTER TABLE worldvpn_grants DROP CONSTRAINT IF EXISTS worldvpn_grants_renew_expire_len;
ALTER TABLE worldvpn_grants DROP COLUMN IF EXISTS renew_expire_before;
ALTER TABLE worldvpn_grants DROP COLUMN IF EXISTS renew_attempt_at;
