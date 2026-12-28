# 测试结果 test/app-remake-1224 @ 5731858

第 131 次运行：https://github.com/xiaolajiao898-creator/yuhai-vpn/actions/runs/52304276696

| 结果 | 任务 | 出错的步骤 |
|---|---|---|
| success | contracts |  |
| success | mobile |  |
| success | android-x64 |  |
| success | admin-web |  |
| success | lab-tools |  |
| success | server |  |
| success | website |  |
| success | android-x64-emulator |  |
| in_progress | android-lab (35, pages) |  |
| success | android-lab (28, pages) |  |
| in_progress | android-lab (35, tunnel) |  |
| in_progress | android-lab (33, tunnel) |  |
| in_progress | android-lab (33, pages) |  |
| in_progress | android-lab (28, tunnel) |  |

## android-35-pages

### 安卓：页面、动画、性能

| 结果 | 项目 | 说明 |
|---|---|---|
| 📏 | 系统 | 安卓 15（API 35），x86_64 |
| ✅ | 深色，全部页面 | 16 页 （37.9 秒） |
| ✅ | 浅色，全部页面 | 16 页 （35.9 秒） |
| ✅ | 没登录的页面 | 4 页 （12.9 秒） |
| ✅ | 首页：试用中 | 1 页 （7.2 秒） |
| ✅ | 首页：没有套餐 | 1 页 （7.1 秒） |
| ✅ | 首页：到期 | 1 页 （7.4 秒） |
| ✅ | 首页：流量用完 | 1 页 （7.0 秒） |
| ✅ | 首页：断网 | 1 页 （7.3 秒） |
| 📏 | 连接动画的帧数（模拟器没有显卡，只能看有没有卡死） | {"frames": 57, "seconds": 10.744116, "fps": 5.305229392534481, "build_ms": {"p50": 1.067, "p90": 10.231, "max": 145.562}, "raster_ms": {"p50": 34.722, "p90": 187.475, "max": 288.823}} |
| ✅ | 点连接、连上、断开 | 演示连接 1.8 秒 （21.8 秒） |
| ✅ | 连不上时的提示 | HANDSHAKE_TIMEOUT 当前网络可能拦截了 UDP，请换网络或用手机热点 （17.8 秒） |
| ✅ | 线路页滑动 | {"frames": 63, "seconds": 5.633385, "fps": 11.183329383665416, "build_ms": {"p50": 0.847, "p90": 7.449, "max": 52.78}, "raster_ms": {"p50": 87.396, "p90": 117.978, "max": 147.778}} （12.4 秒） |
| ✅ | 首页放两分钟 | 内存 154 MB → 157 MB，CPU 约 0%（一个核算 100%） |
| ✅ | 首页一直开着 |  （123.0 秒） |
| ✅ | 小屏（720x1280） | 6 页 （17.8 秒） |
| ✅ | 大字（720x1600） | 6 页 （18.5 秒） |
| ✅ | 高分屏（1080x2400） | 6 页 （18.9 秒） |
| ✅ | 平板（1200x1920） | 6 页 （19.7 秒） |
| ✅ | 没有崩溃 |  |



## android-35-pages-real

### 安卓：正式代码的测试包

| 结果 | 项目 | 说明 |
|---|---|---|
| 📏 | 冷启动 | [940, 894, 815] 毫秒（模拟器） |
| ✅ | App 还活着 |  |
| ✅ | 没有崩溃 |  |


