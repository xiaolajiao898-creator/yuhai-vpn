# 测试结果 test/lab-core @ 5accfd5

第 11 次运行：https://github.com/xiaolajiao898-creator/yuhai-vpn/actions/runs/52276250270

| 结果 | 任务 | 出错的步骤 |
|---|---|---|
| in_progress | phone (33) |  |
| in_progress | phone (35) |  |
| in_progress | phone (28) | Run reactivecircus/android-emulator-runner@v2.34.0 |

## lab-28

### 安卓：真的隧道

| 结果 | 项目 | 说明 |
|---|---|---|
| ❌ | 划掉 App 再打开 | AssertionError: 读不到屏幕： |
| ❌ | 从通知栏断开 | AssertionError: 读不到屏幕： |
| ✅ | 一分钟没有网 | 没网时写着「重连中 · 已保护」；打开网络后 1 秒可以上网（手机自己连上网要占掉几秒） （75.2 秒） |
| ❌ | 有信号没有网 | AssertionError: 网络恢复后 1.1 秒可以上网，但正在下的东西断了：000 SocketException: Software caused connection abort（域名 1，一共 32437 毫秒）  |
| ❌ | App 划掉以后线路断了 | AssertionError: 线路断了 100 秒，通知栏还写着 '已连接 · 新加坡' |
| ✅ | 熄屏再亮 | 熄屏 40 秒后还能上网 （55.1 秒） |
| ✅ | App 划掉以后，从通知栏断开 | 没有界面也断干净了，通知收走，再打开是未连接 （22.8 秒） |
| ✅ | 没有崩溃 |  |


