# 测试结果 test/app-remake-1224 @ 5731858

第 58 次运行：https://github.com/xiaolajiao898-creator/yuhai-vpn/actions/runs/52304276723

| 结果 | 任务 | 出错的步骤 |
|---|---|---|
| success | Windows x64 installer |  |
| in_progress | Install, connect, upgrade, uninstall (main) |  |
| in_progress | Install, connect, upgrade, uninstall (official) |  |

## windows-official

### Windows：安装包和真的隧道

| 结果 | 项目 | 说明 |
|---|---|---|
| 📏 | 系统 | Microsoft Windows Server 2025 Datacenter 10.0.26100，屏幕 1920×1080 |
| ✅ | 静默安装 |  （8.1 秒） |
| 📏 | 测试机的网卡 | Ethernet 3 10.1.0.8 |
| ✅ | 装了 WireGuard 组件，再连 | 3.9 秒连上，标记对，隧道服务不随开机启动 （27.3 秒） |
| ✅ | 上次没断干净，再打开 App | 再打开时收掉了留下的隧道，网络恢复，带钥匙的配置删了 （3.8 秒） |


