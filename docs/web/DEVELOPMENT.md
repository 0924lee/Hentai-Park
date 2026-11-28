# Web 工程与发布

[开发说明入口](../DEVELOPMENT.md) · [部署](../../clients/web/DEPLOYMENT.md) · [Web 设计](../design/WEB.md) · [插件协议](../SOURCE_API.md)

## 构建与目录

Web 位于 `clients/web`，独立 pnpm workspace，不改变 Android 的 Node 或构建流程。以下命令从仓库根目录执行，需要 Node.js 24.22.3+（24.x）及 pnpm 10.33.2：

```sh
pnpm --dir clients/web install --frozen-lockfile
pnpm --dir clients/web verify:structure
pnpm --dir clients/web typecheck
pnpm --dir clients/web build
pnpm --dir clients/web --filter @hentai-park/browser-worker exec playwright install chromium
pnpm --dir clients/web start
pnpm --dir clients/web dev
```

Linux 原生运行还需 Playwright 系统库，可使用 `playwright install --with-deps chromium`。Dockerfile 已安装匹配锁文件的 Chromium 和系统库，不需要宿主机安装浏览器。镜像目前包含构建工具与完整依赖树。

`assets/sources/*.js`、`assets/runtime/park_runtime.js` 是唯一人工维护来源。`build` 生成被忽略的 `clients/web/assets` 副本、polyfill、应用版本和兼容索引，使用真实 SourceHost/QuickJS inspect 计算 manifest 与 SHA-256。插件声明和共享 SDK 原样使用；版本读取根 `pubspec.yaml`。`sources:index` 也重新复制共享资产。启动、开发与 Windows 启动器在产物缺失或共享资产变化时重建，普通 Web 源码修改后执行 `build`。

运行路径从脚本位置确定，`.env` 固定读取 `clients/web/.env`，相对 `DATA_DIR` 和 `DOWNLOAD_DIR` 相对 `clients/web` 解释。默认数据位于 `clients/web/data`。启动器保留项目路径隔离的互斥、Windows Job Object 子进程回收、关闭通知及浏览器自动打开。

所有测试、夹具、截图和验收产物仅放根 `test/`，不纳入 Git。根 `/test/` 规则与 Web 依赖、产物、数据忽略规则必须保留。

## 发布流水线

从默认分支手动运行 `web-release.yml`。镜像版本取自 `clients/web/package.json`，与原生客户端独立。工作流先执行 Web 检查并构建 linux/amd64 镜像；启用发布后构建 linux/amd64 与 linux/arm64，并推送到 Docker Hub。可用架构以对应标签的镜像清单为准。

构建任务仅需仓库读取权限。发布任务在 `release` 环境中读取 `DOCKERHUB_USERNAME` 和 `DOCKERHUB_TOKEN`，目标镜像由仓库变量 `DOCKERHUB_IMAGE` 指定。稳定版发布版本号和 `latest` 标签，每个构建附源码提交标签；固定部署产物使用镜像 digest。

## 工程文档

[架构](WEB_ARCHITECTURE.md) · [API](WEB_API.md) · [数据](WEB_DATA.md) · [插件宿主](WEB_PLUGIN_HOST.md) · [浏览器行为](WEB_NATIVE_BEHAVIOR.md) · [功能](WEB_FEATURES.md) · [验证方法](ACCEPTANCE.md)
