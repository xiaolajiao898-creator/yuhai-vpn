# 测试结果 test/lab-core @ 5accfd5

第 11 次运行：https://github.com/xiaolajiao898-creator/yuhai-vpn/actions/runs/52276250270

| 结果 | 任务 | 出错的步骤 |
|---|---|---|
| in_progress | phone (33) | Run reactivecircus/android-emulator-runner@v2.34.0 |
| failure | phone (35) | Run reactivecircus/android-emulator-runner@v2.34.0 |
| failure | phone (28) | Run reactivecircus/android-emulator-runner@v2.34.0 |

## lab-33

### 安卓：真的隧道

| 结果 | 项目 | 说明 |
|---|---|---|
| ✅ | 划掉 App 再打开 | 划掉后隧道和通知都在；重新打开接上了原来的线路，时长 11 → 25 秒，流量接着算 （35.3 秒） |
| ✅ | 从通知栏断开 | 从通知栏断开，界面跟着变，本地网络恢复 （14.1 秒） |
| ✅ | 一分钟没有网 | 没网时写着「重连中 · 已保护」；打开网络后 11 秒可以上网（手机自己连上网要占掉几秒） （87.3 秒） |
| ✅ | 有信号没有网 | 0 秒后写着「None」；网络恢复后 0.5 秒可以上网，还是原来那条隧道，正在下的东西接着下完了 （59.6 秒） |
| ❌ | App 划掉以后线路断了 | AssertionError: 线路断了 101 秒，通知栏还写着 '已连接 · 新加坡' |
| ✅ | 熄屏再亮 | 熄屏 40 秒后还能上网 （57.0 秒） |
| ✅ | App 划掉以后，从通知栏断开 | 没有界面也断干净了，通知收走，再打开是未连接 （23.8 秒） |
| ✅ | 没有崩溃 |  |


