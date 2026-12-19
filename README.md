# aFileWeb

用 Android 手机在局域网内浏览电脑上的文件。电脑端运行 Java 和 Nginx，手机端使用 Flutter。目录按需读取，支持多个共享入口、文件搜索、图片预览和视频播放。无需数据库。

[下载 JAR 和 APK](https://github.com/ryh114514/aFileWeb/releases/latest) · [Java 服务端](theSrcFinder/) · [Flutter 客户端](mobile/)

## 在电脑上运行

1. 准备 Java 17 或更高版本和 Nginx。要显示视频封面和时长，请把 FFmpeg 和 FFprobe 加入 PATH，FFmpeg 需要支持 libwebp。
2. 建一个单独的服务目录，把 `app.jar` 放在里面。将 [share.example.json](theSrcFinder/config/share.example.json) 复制为该目录下的 `config/share.json`。
3. 修改 `roots`，为每个共享入口填写名称和已存在的绝对路径。将 `serverId` 改成这台电脑独有的 UUID。Windows 可用 PowerShell 的 `[guid]::NewGuid()` 生成。电脑换 IP 后继续使用同一标识。
4. 在服务目录运行 `java -jar app.jar`。本机访问 [服务信息](http://127.0.0.1:18081/files/info) 应返回版本号 2 和电脑标识。
5. 把 [Nginx 示例](deploy/files.conf.example) 中的 `server` 块放进 Nginx 的 `http` 块，或在其中 include 这个文件。将示例地址 `192.0.2.10` 替换为手机的局域网 IP。执行 `nginx -t`，检查通过后启动或重载 Nginx。现在可以在电脑上验证 [Nginx 入口](http://127.0.0.1:11451/files/info)。

服务对允许访问的设备提供只读浏览和下载，包括共享文件夹里的隐藏文件。只共享愿意提供的目录。应用没有账户登录，示例使用明文 HTTP，请仅在可信局域网使用。不要把端口映射到公网。

## 在手机上连接

安装 `app-release.apk`，让手机和电脑接入同一个局域网。在附近的电脑列表里点选服务器。若网络屏蔽广播，可以手动填写 `http://电脑局域网地址:11451`，无需加路径。防火墙需允许手机访问 TCP 11451，自动发现还需 UDP 11453。Java 的 HTTP 端口 18081 仅监听本机。

- 打开文件夹只加载当前层。点路径导航、下拉刷新，或按修改时间排序。搜索默认包含当前目录的子目录，也可切换到全部共享入口。搜索排序仅作用于已加载的结果。
- 视频封面和时长按需生成，缓存在服务工作目录下的 `video-cache/`。点视频后可切换横屏全屏，按返回键先退出全屏。图片预览会加载原图。
- 修改共享配置后重启 Java 并让手机重新连接。手机地址变化后，请同步修改 Nginx 白名单。收到 403 时先核对手机 IP，遇到 502 时先检查 Java 是否正常启动。

## 外部配置

| 字段 | 说明 |
| --- | --- |
| `roots` | 数组，每项包含 `name` 和 `path`。可跨盘，名称和路径不能重复。旧配置仍可单独使用 `root`。 |
| `downloadPrefix` | 通常留空，文件链接跟随手机的连接地址。特殊代理可指定完整 HTTP 或 HTTPS 基础地址。 |
| `discovery` | 是否响应局域网发现。关闭后使用手动连接。 |
| `publicPort` | 自动发现返回的 HTTP 入口端口，与 Nginx 的监听端口一致。 |
| `serverId` | 供手机识别电脑的稳定标识，不作为身份凭证。 |

## 从源码构建

- 在 `theSrcFinder/` 下运行 `mvn clean package`，或使用 Maven Wrapper。JAR 输出到 `target/`。直接从工程启动时同样需要准备 `config/share.json`。
- [Flutter 构建与测试](mobile/README.md) 使用 Android 作为已验证的目标平台。
- `myui/` 是早期 Vue 项目，保留作历史参考。当前部署不依赖它，旧客户端与新版接口不兼容。
