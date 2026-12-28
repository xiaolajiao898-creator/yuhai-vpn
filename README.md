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
| in_progress | android-lab (28, pages) |  |
| in_progress | android-lab (35, tunnel) |  |
| in_progress | android-lab (33, tunnel) |  |
| in_progress | android-lab (33, pages) |  |
| in_progress | android-lab (28, tunnel) |  |

## android-28-pages

### 安卓：页面、动画、性能

| 结果 | 项目 | 说明 |
|---|---|---|
| 📏 | 系统 | 安卓 9（API 28），x86_64 |
| ✅ | 深色，全部页面 | 16 页 （32.9 秒） |
| ✅ | 浅色，全部页面 | 16 页 （31.6 秒） |
| ✅ | 没登录的页面 | 4 页 （11.1 秒） |
| ✅ | 首页：试用中 | 1 页 （5.9 秒） |
| ✅ | 首页：没有套餐 | 1 页 （6.0 秒） |
| ✅ | 首页：到期 | 1 页 （5.9 秒） |
| ✅ | 首页：流量用完 | 1 页 （5.9 秒） |
| ✅ | 首页：断网 | 1 页 （5.9 秒） |
| 📏 | 连接动画的帧数（模拟器没有显卡，只能看有没有卡死） | {"frames": 157, "seconds": 8.5971, "fps": 18.26197206034593, "build_ms": {"p50": 1.885, "p90": 12.006, "max": 38.426}, "raster_ms": {"p50": 39.267, "p90": 67.343, "max": 168.959}} |
| ✅ | 点连接、连上、断开 | 演示连接 2.0 秒 （20.2 秒） |
| ✅ | 连不上时的提示 | HANDSHAKE_TIMEOUT 当前网络可能拦截了 UDP，请换网络或用手机热点 （16.7 秒） |
| ✅ | 线路页滑动 | {"frames": 145, "seconds": 6.137694, "fps": 23.624507836330714, "build_ms": {"p50": 1.346, "p90": 4.175, "max": 9.66}, "raster_ms": {"p50": 16.095, "p90": 17.959, "max": 109.518}} （12.6 秒） |
| ✅ | 首页放两分钟 | 内存 128 MB → 127 MB，CPU 约 52%（一个核算 100%） |
| ✅ | 首页一直开着 |  （122.5 秒） |
| ✅ | 小屏（720x1280） | 6 页 （16.2 秒） |
| ✅ | 大字（720x1600） | 6 页 （16.9 秒） |
| ✅ | 高分屏（1080x2400） | 6 页 （17.1 秒） |
| ✅ | 平板（1200x1920） | 6 页 （16.7 秒） |
| ✅ | 没有崩溃 |  |



## android-28-pages-real

### 安卓：正式代码的测试包

| 结果 | 项目 | 说明 |
|---|---|---|
| 📏 | 冷启动 | [708, 991, 728] 毫秒（模拟器） |
| ✅ | App 还活着 |  |
| ✅ | 没有崩溃 |  |


