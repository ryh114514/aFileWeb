# aFileWeb 手机端

已验证环境为 Flutter 3.35.5、Dart 3.9 和 Android。连接方式及电脑端配置参见[项目说明](../README.md)。

在本目录执行以下命令。

```sh
flutter pub get
flutter test
flutter analyze lib test
flutter build apk --release
```

构建产物位于 `build/app/outputs/flutter-apk/app-release.apk`。当前 Android 工程使用应用 ID `com.example.app`，Release 构建沿用本机 Android 调试签名，适合个人测试。不同电脑生成的签名可能不一致，无法直接覆盖安装。不要将私钥或签名配置提交到仓库。
