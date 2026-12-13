# Peblo 0.1.0 验证报告

| 检查项 | 结果 |
| --- | --- |
| TypeScript 类型检查与 Web 构建 | 通过 |
| Vitest | 51/51 |
| Playwright WebKit | 33/33 |
| PebloCore 单元测试 | 12/12 |
| PebloTests 宿主测试 | 19/19 |
| 许可证审计 | 426 个包，0 项违规 |
| Mac App Store 模拟归档 | 通过 |

`Peblo.app` 和 `PebloQuickLook.appex` 的 Bundle ID 分别为 `com.chieworks.app.peblo` 和 `com.chieworks.app.peblo.QuickLook`。归档检查通过了应用名称、Markdown UTI、沙盒权限、隐私清单、离线资源、许可证和 arm64、x86_64 双架构校验。这些架构检查证明产物包含两个静态 slice，自动化发布 gate 只覆盖当前 runner 能力和静态完整性，不代表 Intel Mac 真机运行已验收。

本轮使用 ad-hoc 签名。完整 XCUITest、Finder 预览、导出文件兼容性、离线与性能验收、Intel Mac 真机运行、分发签名和 TestFlight 安装仍待验证。
