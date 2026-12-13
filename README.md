# WristFeed IPA

私有客户端仓库，包含 iPhone 和 Apple Watch 的 SwiftUI 代码、片单测试与构建脚本。中转服务独立部署，账号登录文件和同步配对码均不在仓库中。

## 获取安装包

在 Actions 中打开 Build WristFeed IPA，选择成功的运行记录，从 Artifacts 下载压缩包。推送到 main 会自动构建，也可以点击 Run workflow 手动构建。

| 文件 | 功能 |
| --- | --- |
| WristFeed-unsigned.ipa | 通过 WatchConnectivity 将片单发到配对手机 |
| WristFeed-iCloud-unsigned.ipa | 在配对直连基础上加入 iCloud 键值存储 |

两个版本使用相同的应用标识，选一个签名安装。签名时请保留内嵌手表应用及配对关系。iCloud 版的两个目标都必须获得同一个 iCloud 键值存储标识的权限。签名工具不支持此权限时请选择直连版。

## 本地构建

需要安装 Xcode、iOS 和 watchOS SDK、XcodeGen 的 Mac。运行 `bash scripts/build.sh` 或 `bash scripts/build.sh --icloud`。产物位于 dist 目录。构建会运行片单测试，校验内嵌应用的平台和配对标识。

## 手表操作

上滑下一条，下滑回看，轻点暂停。转动数码表冠可换片或回看。右滑或长按打开菜单，表冠此时用于滚动菜单。

- 首行「播放与同步」采用 54 点整行触控区。「切换横屏」会顺时针旋转画面 90 度，切换后保持原播放进度，手势方向和菜单保持不变。方向会自动保存。
- 优先使用低码率视频。可用时分段播放，失败时下载本地文件重试。「预载下一条」默认开启，仅在网络允许时准备一条不超过 6 MiB 的视频，可手动关闭。

喜欢和收藏先保存在手表。同步抖音账号需要新版中转和单独配对。
