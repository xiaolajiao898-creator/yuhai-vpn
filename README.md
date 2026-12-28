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
| success | android-lab (35, pages) |  |
| success | android-lab (28, pages) |  |
| in_progress | android-lab (35, tunnel) |  |
| in_progress | android-lab (33, tunnel) |  |
| in_progress | android-lab (33, pages) |  |
| in_progress | android-lab (28, tunnel) |  |

## android-33-pages

### 安卓：页面、动画、性能

| 结果 | 项目 | 说明 |
|---|---|---|
| 📏 | 系统 | 安卓 13（API 33），x86_64 |
| ✅ | 深色，全部页面 | 16 页 （36.8 秒） |
| ✅ | 浅色，全部页面 | 16 页 （34.6 秒） |
| ✅ | 没登录的页面 | 4 页 （11.8 秒） |
| ✅ | 首页：试用中 | 1 页 （6.7 秒） |
| ✅ | 首页：没有套餐 | 1 页 （6.7 秒） |
| ✅ | 首页：到期 | 1 页 （6.5 秒） |
| ✅ | 首页：流量用完 | 1 页 （6.6 秒） |
| ✅ | 首页：断网 | 1 页 （6.6 秒） |
| 📏 | 连接动画的帧数（模拟器没有显卡，只能看有没有卡死） | {"frames": 55, "seconds": 10.222465, "fps": 5.380307000317438, "build_ms": {"p50": 1.115, "p90": 19.252, "max": 88.165}, "raster_ms": {"p50": 19.753, "p90": 212.598, "max": 317.517}} |
| ✅ | 点连接、连上、断开 | 演示连接 1.6 秒 （21.1 秒） |
| ✅ | 连不上时的提示 | HANDSHAKE_TIMEOUT 当前网络可能拦截了 UDP，请换网络或用手机热点 （17.1 秒） |
| ✅ | 线路页滑动 | {"frames": 69, "seconds": 5.725633, "fps": 12.05106928788485, "build_ms": {"p50": 0.609, "p90": 8.437, "max": 13.816}, "raster_ms": {"p50": 82.72, "p90": 110.75, "max": 128.246}} （11.7 秒） |
| ✅ | 首页放两分钟 | 内存 146 MB → 144 MB，CPU 约 0%（一个核算 100%） |
| ✅ | 首页一直开着 |  （122.5 秒） |
| ✅ | 小屏（720x1280） | 6 页 （17.2 秒） |
| ✅ | 大字（720x1600） | 6 页 （17.7 秒） |
| ✅ | 高分屏（1080x2400） | 6 页 （18.8 秒） |
| ✅ | 平板（1200x1920） | 6 页 （18.7 秒） |
| ✅ | 没有崩溃 |  |



## android-33-pages-real

### 安卓：正式代码的测试包

| 结果 | 项目 | 说明 |
|---|---|---|
| 📏 | 冷启动 | [764, 801, 785] 毫秒（模拟器） |
| ✅ | App 还活着 |  |
| ✅ | 没有崩溃 |  |


