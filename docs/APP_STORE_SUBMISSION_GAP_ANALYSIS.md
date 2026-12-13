# Peblo macOS App Store 上架差异分析与方案

> 审计对象：当前工作区 `Peblo`，审计时间：2026-12-13。\n> 结论基于仓库源码、Xcode 工程、发布脚本和现有验证报告。Apple 规则以官方文档为准，提交前应再次检查 App Store Connect 当时显示的字段和 Xcode 版本要求。

## 结论摘要

项目已经具备可进入发行验证阶段的工程基础，但当前状态还不能直接提交审核。主要缺口集中在三处。

1. **App Store Connect 商品资料尚未在仓库中形成可核对记录**。没有发现应用描述、关键词、支持 URL、隐私政策 URL、版权、年龄分级答案、截图或审核备注。
2. **MAS 分发签名和上传待验证**。需完成真实签名归档、App Privacy 问卷、上传及 TestFlight 安装。
3. **审核前仍需人工验收**。文档兼容性、Finder Quick Look、性能及离线操作需在发行候选版本上实测。

建议采用“先 TestFlight 内测，再提交审核”的路线。先冻结一个三段式版本和唯一构建号，完成真实 MAS 签名归档、上传、处理和干净系统安装，再准备审核提交。

## 本地实现盘点

| 项目 | 当前证据 | 判断 |
|---|---|---|
| App 标识 | 主应用 `com.chieworks.app.peblo`，扩展 `com.chieworks.app.peblo.QuickLook` | 已具备固定标识，需确认开发者账号中已注册且属于同一 Team |
| 最低系统 | `MACOSX_DEPLOYMENT_TARGET = 13.0` | 可作为商店资料中的兼容性说明，需在目标 macOS 13 和当前系统上实测 |
| 架构 | `verify-mas-bundle.sh` 检查 `arm64` 和 `x86_64` | 工程目标明确支持 Universal，仍需对真实分发归档执行检查 |
| 沙盒 | 主应用和 Quick Look 均有 `com.apple.security.app-sandbox = true` | 符合 MAS 基础方向，需验证签名后实际 entitlements 与 profile 一致 |
| 主应用权限 | 网络客户端、用户选择文件读写、作用域书签、打印 | 权限数量偏多，需要在审核备注中解释每一项用途，并确认都属于必要能力 |
| Quick Look 权限 | 仅沙盒 | 权限面较小，符合 data-based preview 设计 |
| 隐私清单 | 主应用声明无追踪、无收集，声明 File Timestamp 和 UserDefaults Required Reason API。扩展声明无追踪、无收集且无 Required Reason API | 结构齐全，但要结合完整依赖和最终归档重新核对。隐私清单不能替代 App Store Connect 的 App Privacy 问卷 |
| 离线资源 | 构建验证要求 WebApp/QuickLook 资源完整并禁止外部资源 URL，主应用要求离线 CSP | 是审核优势。需在断网环境实测所有核心路径 |
| 文件类型 | Markdown UTI、Finder Quick Look 扩展和 AppIcon 已纳入检查 | 需要验证 Finder 注册、双击打开、预览和升级安装行为 |
| 第三方声明 | `LICENSE`、`THIRD_PARTY_NOTICES.txt` 随两个 bundle 打包并有审计脚本 | 已有较好基础，提交前核对最终归档内文件 |
| 发布脚本 | `scripts/package-mas.sh` 支持 archive、导出 PKG、App Store Connect API key 上传 | 需要真实证书、双 profile、Team 和 App ID 才能完成端到端验证 |
| 现有验证 | 许可证审计和 ad-hoc 归档检查通过 | 需验证 Apple Distribution 签名与上传处理结果 |

## 差异清单

状态定义：**已具备** 表示代码或脚本已有明确实现。**待验证** 表示已有实现但缺真实发行环境或人工验证。**缺失** 表示仓库中没有发现交付物。**需决策** 表示需要产品或账号持有人确认。

### A. 必须补齐的商店资料

| Apple 提交项 | 本地状态 | 差异与动作 | 优先级 |
|---|---|---|---|
| App Store Connect 应用记录 | 未发现记录 | 创建 macOS App 记录，绑定 `com.chieworks.app.peblo`。确认 SKU、Team、价格和可售地区 | P0 |
| 名称与副标题 | 主名称已确定 | 在 App Store Connect 填写 `Peblo - Markdown Viewer`，副标题待定 | P0 |
| 描述、关键词、宣传文本 | 未发现 | 以 Markdown 阅读、离线渲染、导出、Quick Look 为核心，避免无法证明的性能或兼容性承诺 | P0 |
| 支持 URL | 未发现 | 提供稳定 HTTPS 页面，至少包含安装、打开文件、权限、问题反馈和版本信息 | P0 |
| 隐私政策 URL | 未发现 | 即使声明不收集数据，也应提供可访问隐私政策页面，说明本地文件处理、网络行为、日志与第三方组件 | P0 |
| App Privacy 问卷 | 未完成 | 根据最终二进制、第三方 SDK 和网络行为填写。当前 xcprivacy 的“无追踪、无收集”不能自动完成问卷 | P0 |
| 截图 | 未发现 | 至少准备一组 macOS 截图，覆盖打开 Markdown、目录/标签、主题、导出或打印、Quick Look。使用最终版本并去除个人文件内容 | P0 |
| 图标 | 已有工程与验证 | 真实归档后检查商店显示效果、透明边缘和各尺寸。`CFBundleIconName = AppIcon` 已存在 | P1 |
| 年龄分级 | 未发现 | 由账号持有人根据实际内容、外部链接、用户生成内容和功能问卷回答 | P0 |
| 分类、版权、版本说明 | 部分已有 | Bundle 分类为 `public.app-category.productivity`。补齐版权人、版本说明和本地化字段 | P1 |
| 审核备注 | 未发现 | 写明首次启动、如何打开 Markdown、如何触发 Quick Look、文件权限弹窗、网络断开仍可用、无账号和无内购等事实 | P0 |
| 贸易合规 | 未发现 | 在 App Store Connect 回答加密出口合规问题。CryptoKit、TLS 或系统加密能力必须按 Apple 当前问卷判断 | P1 |

### B. 签名、归档和上传

| 项目 | 本地状态 | 差异与动作 | 优先级 |
|---|---|---|---|
| Apple Distribution 证书 | 脚本有假设 | 在发行 Team 中创建并导入证书及私钥 | P0 |
| Mac Installer Distribution 证书 | 脚本有假设 | 创建并导入，用于导出 PKG | P0 |
| MAS App profile | 脚本要求 | 为主应用显式 Bundle ID 创建 Mac App Store profile | P0 |
| MAS Extension profile | 脚本要求 | 为 Quick Look Bundle ID 创建独立 profile | P0 |
| Team 与 profile 映射 | 已脚本化 | 用 `MAS_APP_PROFILE`、`MAS_QUICKLOOK_PROFILE`、`APPLE_TEAM_ID` 执行一次真实归档，记录 UUID 和有效期 | P0 |
| 版本策略 | 已有脚本 | 使用三段数字版本，例如 `0.1.0`。每次上传使用未使用的整数 build number。当前 `VERSION = 0.1.0`，Base 配置 build 为 `1` | P0 |
| ExportOptions | 已有 | `method = app-store-connect`、Apple Distribution 和 Mac Installer Distribution 已写入。对真实导出结果执行检查 | P1 |
| 签名后 entitlements | 有检查脚本 | 不能只验证 ad-hoc。对 `.xcarchive` 和导出的 app 检查 Team ID、application identifier、沙盒和扩展签名 | P0 |
| Transporter / API 上传 | 已有脚本 | 使用 App Store Connect API key 上传后等待处理完成，记录处理错误并重新验证构建 | P0 |
| TestFlight | 未完成 | 处理成功后邀请内部测试员，在干净用户环境安装并执行核心流程 | P0 |

### C. 工程和审核风险

| 风险 | 本地证据 | 处理方案 | 优先级 |
|---|---|---|---|
| 权限用途不清 | 主应用有 network client、文件读写、bookmark、print | 在审核备注和帮助页面说明网络权限仅用于 WebKit 工作机制或明确的用户动作，文件权限用于用户选择的 Markdown/资源，书签用于用户授权后的持久访问，打印用于用户触发的导出 | P0 |
| 文件访问体验 | 依赖用户选择和 security-scoped bookmark | 从未授权目录打开、授权、重启后重新访问、撤销授权和权限失败路径都要测试 | P0 |
| 外链行为 | 代码允许用户点击 HTTP/HTTPS 链接后由系统打开 | 审核备注说明文档链接由用户主动点击后交给系统浏览器。确认页面渲染不会自动加载远程内容 | P1 |
| 隐私声明遗漏 | 主应用声明 File Timestamp、UserDefaults。完整依赖含大量第三方资源 | 对最终 app 和 appex 以及依赖做 Required Reason API 复核。App Store Connect 问卷按数据流逐项回答 | P0 |
| Quick Look 未完整验收 | 报告仍列 Finder Quick Look 人工测试 | 在干净系统注册扩展，验证 Space、Finder 预览、深色/浅色、超大文档和异常文件 | P0 |
| 文档兼容性未完成 | 报告列 Word、Pages、LibreOffice 验证 | 对 DOCX、PDF、公式、表格、图表和打印分页执行验收并留存结果 | P0 |
| 性能与离线未完成 | 报告列冷启动、内存、CPU、断网测试 | 断开网络执行打开、渲染、搜索、导出、打印、演示和 Quick Look，记录异常 | P0 |
| 发布验收 | 自动测试见 [验证报告](VERIFICATION_REPORT.md) | 在发行候选版本上完成手工验收 | P0 |
| 最低系统兼容性 | 目标为 macOS 13.0 | 至少在 macOS 13.x 和当前 macOS 测试。特别关注报告中提到的 13.0–13.2 打印路径 | P1 |
| 第三方许可 | 审计通过 | 确认最终 MAS 归档仍包含许可和通知文件，并在帮助菜单可访问 | P1 |

## 建议上架方案

### 阶段 0：冻结发行候选版本

1. 确认版本号、英文和中文商店文案、版权人、分类、价格及可售地区。应用显示名称为 `Peblo`。
2. 确认发行候选版本的测试结果，记录待解决问题。
3. 确认本次提交不包含账号体系、内购、订阅或云同步。若产品实际上包含其中任何一项，需要重新设计商店资料和审核流程。
4. 生成无个人信息的测试文档，覆盖普通 Markdown、图片、代码块、公式、图表、超长文档和异常编码。

### 阶段 1：完成 App Store Connect 基础配置

1. 创建 macOS 应用记录，绑定主 Bundle ID。
2. 补齐名称、副标题、描述、关键词、支持 URL、隐私政策 URL、版权、分类和年龄分级。
3. 上传 macOS 截图和图标，建立英文、简体中文两个本地化版本。
4. 完成 App Privacy 问卷，答案以最终二进制行为为准。当前建议的初始核对方向是无追踪、无收集，但必须由实际数据流确认。
5. 填写审核备注，包含测试文件、核心操作、权限弹窗解释、Quick Look 操作、离线能力和联系方式。
6. 完成出口合规问卷，保留回答截图或记录。

### 阶段 2：真实 MAS 构建

在干净的发行 keychain 中准备证书和 profile，然后执行：

```sh
export APPLE_TEAM_ID='团队 ID'
export MAS_APP_PROFILE='主应用 MAS profile 名称或 UUID'
export MAS_QUICKLOOK_PROFILE='Quick Look MAS profile 名称或 UUID'

make audit test-web test-native
make package-mas-dry-run
scripts/package-mas.sh \
  --version 0.1.0 \
  --build-number 2 \
  --output-dir dist-packages
```

随后执行以下检查。

```sh
pkgutil --check-signature dist-packages/Peblo-0.1.0-mas.pkg
xcrun stapler validate dist-packages/Peblo-0.1.0-mas.pkg  # 若当前 Apple 流程要求对 PKG 执行该检查
```

从 PKG 安装到干净测试用户环境，检查应用和 Quick Look 的签名、版本、架构、沙盒、隐私清单、图标、许可文件、离线资源和文件类型注册。安装路径和测试日志应保留在 RC 记录中。

### 阶段 3：上传与 TestFlight

1. 使用 App Store Connect API key 上传 PKG，或使用 Transporter 完成同等操作。
2. 等待构建处理结束，处理失败时先解决签名、bundle、图标、隐私清单或资源问题，再重新提高 build number 上传。
3. 选择处理成功的构建进入 TestFlight。
4. 内部测试员在没有开发环境和没有本地文件授权缓存的机器上安装。
5. 执行打开、保存、书签、重启、Quick Look、搜索、导出、打印、共享和升级安装测试。
6. 收集崩溃、启动失败、权限异常和渲染异常。通过后再提交审核。

### 阶段 4：提交审核

提交前最后核对以下内容。

- 选择的构建版本和商店版本号一致，build number 是唯一值。
- 所有本地化版本都没有占位文案、空截图或失效链接。
- 审核备注可复制执行，测试文件和联系方式可用。
- 隐私政策 URL、支持 URL 使用 HTTPS 且无需登录。
- 说明用户必须通过系统文件选择器授权目录，避免审核员把权限弹窗理解为功能不可用。
- 说明应用的核心功能在断网时可运行，用户主动点击的外链会交给系统浏览器处理。
- 确认没有在应用内展示开发环境、测试菜单、调试日志或 ad-hoc 签名提示。

## 建议的审核备注草案

> Peblo is a sandboxed Markdown reader for macOS. No account or purchase is required.
>
> To test the main feature, launch the app and choose a local `.md` file or a folder containing Markdown files. The app requests access only after the user selects a file or folder in the system file picker. The access is stored as a security-scoped bookmark so the user can reopen the same location later.
>
> To test Quick Look, select a Markdown file in Finder and press Space.
>
> To test export and printing, open a document and use the Export or Print commands in the app.
>
> The reader bundles its rendering resources locally and does not require network access for document rendering. Links explicitly clicked by the user may be opened by the system browser.
>
> Test documents can be provided on request. Contact: [review contact email].

审核备注必须根据最终实现调整。如果产品增加了网络同步、遥测、账号、内购或远程内容，上述表述不能继续使用。

## 阻塞项与责任边界

### 当前可由代码仓库完成

- 保持沙盒和最小权限设计。
- 持续运行 license、web、native、UI、MAS bundle audit。
- 补充真实归档后的签名和资源检查。
- 完成发行候选版本验收。
- 编写商店文案、审核备注和测试清单模板。

### 必须由开发者账号或人工环境完成

- Apple Developer Team、Bundle ID、证书和两个 MAS provisioning profile。
- App Store Connect 应用记录、价格、地区、税务和协议状态。
- 隐私政策、支持页面和公开联系邮箱。
- 截图、年龄分级、出口合规和 App Privacy 问卷的最终确认。
- Apple 服务器处理、TestFlight 安装和审核提交。

## 官方依据

- [App Store Connect 应用信息](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/)
- [必填的本地化和可编辑属性](https://developer.apple.com/help/app-store-connect/reference/app-information/required-localizable-and-editable-properties/)
- [截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- [上传 App 预览和截图](https://developer.apple.com/help/app-store-connect/manage-app-information/upload-app-previews-and-screenshots/)
- [提交 App 审核](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/)
- [App Sandbox Entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.app-sandbox)
- [Entitlements](https://developer.apple.com/documentation/bundleresources/entitlements)
- [Privacy manifests](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files)
- [Describing use of required reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)
- [App Review Guidelines，2.4.5 Mac App Store additional requirements](https://developer.apple.com/app-store/review/guidelines/)

## 需要特别说明的审计限制

本报告没有访问开发者账号、App Store Connect 后台、证书私钥、provisioning profile 内容或 Apple 服务器处理结果。仓库中的 MAS dry run 和 bundle verifier 能证明工程具备发布路径，不能证明当前 Team 的真实签名、上传处理、TestFlight 安装或 Apple 审核一定通过。最终提交前必须完成一次真实分发归档和 TestFlight 验证。
