# 智律通 Juriona

面向 [Juriona](https://github.com/geekou/juriona) 的 Flutter 客户端。使用 Flutter 3.50.3、Prism UI 0.2.0。运行 `flutter pub get`、`flutter test`、`flutter analyze`，再用 `flutter run -d linux` 或对应设备启动。Linux 需要 GTK3、libsecret 开发包及已解锁的系统密钥环，Windows 需要 Visual Studio 桌面 C++ 工具链，苹果平台需要 Xcode 和签名，Android 需要 Android SDK。发布前请确认 Prism UI 的 GPL-3.0 许可义务。

登录页填写受信任的 HTTPS 服务地址，支持反代路径，可省略 `/api/v1`。安卓模拟器调试宿主机可填写 `http://10.0.2.2:9852`。明文连接仅用于调试，凭据配置要求 HTTPS。使用管理员签发的邮箱邀请码注册。启动后端 Worker 以处理文件扫描及 Agent 运行。

`lib/core` 负责网络和令牌轮换，`pages` 放平台框架、登录及个人中心，`views` 放工作台等业务视图，`features` 放案件及 AI，`ui`、`widgets`、`l10n` 放图标、共享组件和中文文案。移动端使用底部导航，AI 历史从左侧展开；桌面按可用空间折叠侧栏、切换案件分栏。普通聊天通过 POST 流式接收回复，Agent 通过 SSE 接收结果。AI 内容及工具结果请由律师复核。

## 邮件与会话

「我的 → 设置」中配置邮箱授权码。在「我的邮箱」中先保存草稿，再从「草稿与发送」添加已通过扫描、有权限的案件文档。当前接口未返回已有附件清单，也不支持单独移除附件。无法确认历史附件时请新建草稿。发送状态为待核实时，先通过邮箱核实，标记已发送只更新状态。

在 AI 页点击模式胶囊切换普通对话和 Agent，左上角打开会话列表。手机端在会话的「更多」菜单中可重命名、置顶、多选和删除。新 Agent 会话可选择关联案件；首次发送后要切换案件请新建会话。不同模式与会话的输入草稿仅保留在本次登录的内存中。

移动端开启「智能搜索」后，发送消息会为 `deepseek-flash` 启用 DeepSeek 的内置联网工具，并展示模型返回的来源。两种模式均可在用户确认后上传照片或文件作为临时附件（需 `deepseek-flash`，单文件至多 8 MiB、每条合计至多 24 MiB）。Agent 可为当前会话选择模型和思考强度，也可选用已通过扫描且有权外发的案件材料。上述功能需要已应用 `00016_ai_chat_extensions.sql` 和 `00017_ai_session_pins.sql` 的 Juriona API 和 Worker。

## 图标和持续集成

`assets_source/icon.jpg` 为提供的图标原图，Linux 上可通过 `python3 tool/icons.py` 重新生成各尺寸资源（需 GdkPixbuf）。Linux 桌面菜单集成需要把包内 share 目录下的图标和 desktop 文件安装至相应 XDG 路径，并让 `juriona` 可执行文件在 PATH 中可用。

GitHub Actions 对拉取请求执行分析与测试。手动触发或推送 v 开头的标签后分别生成五端测试产物，保存在 Actions Artifacts。Android 沿用 Flutter 模板测试签名，iOS 为未签名应用包，macOS 未公证。上架或正式分发前需自行配置签名及相应证书。

## 使用提示

在「案件材料」可新建文件夹，进入文件夹后上传；名称旁的铅笔可直接改名。跨设备同步文件夹需要对应的 Juriona API 和 `00018_document_folders.sql`。点击「下载到本机」后，在系统保存窗口选择本机目录。

在「日程待办」点击日期筛选，点击同一天取消。文书模板可编辑副本，保存为本人主办案件中的私人 TXT 文件。录音转写需确认外发并启动后端 Worker。普通聊天断线后核对已保存记录，不自动重发。AI 提案必须手动复核后才写入。

新版案件表单、案件统计、近期开庭、客户关联案件和常用导航需要应用 Juriona 后端 `00019`–`00023` 迁移。法规目录同步和原版下载还需在 API 与 Worker 上开启 `JURIONA_FLK_ENABLED=true`；系统管理员可在法规目录发起同步。移动端从「法规」左上角菜单进入「常用导航」，桌面端从左侧栏进入。

案件材料和法规原版可在应用内预览 PDF、DOCX 正文、常用图片及 UTF-8 文本，材料也可播放常见音视频格式。完整 DOCX 排版及未支持的格式可下载后用本机软件查看。PDF 的构建需要 Clang 等原生工具链；Linux 的音视频播放需要安装 libmpv，构建另需 `libmpv-dev`、`libepoxy-dev`。
