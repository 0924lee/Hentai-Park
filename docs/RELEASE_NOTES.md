## 中文

### 新功能
- 在作品详情选择多个标签后，可在支持的站点搜索同时包含这些标签的作品；订阅入口也会随站点支持的功能显示。

### 改进
- 折叠屏和分屏布局会按可用窗口、铰链及系统栏调整；从发现页返回时可继续浏览原来的位置。
- Windows 可从文章详情阅读正文，从游戏详情进入在线游戏或资源渠道，从角色卡打开或开始本地酒馆会话。
- Windows 与移动端可交换阅读标注、酒馆资源、编辑历史和会话；Web 与 Android 可交换收藏分类、进度、历史、标注、订阅、酒馆、共享设置和选择导出的站点登录状态。部分项目无法恢复时会显示提示。

### 修复
- 修复 Android 视频全屏后意外转回竖屏并重新加载，以及分屏、切到后台后播放和恢复进度异常的问题。
- 修复部分网络下媒体无法连接，以及 iOS 中文字体回退与小说排版异常的问题。
- 修复 Windows 分发包缺少界面资源导致的启动崩溃，以及备份恢复被中断后设置、站点会话与书库状态不一致的问题。
- Web 导出的备份会排除酒馆模型连接、参数和 API 密钥；导入旧文件时会保留本机模型配置。

### 插件更新
- E-Hentai 0.0.23、nhentai 0.0.14、禁漫天堂 0.0.13、绅士漫画 0.0.9 支持按多个标签筛选作品。
- 51吃瓜网、黑料网、每日大赛均更新至 0.0.11，改进帖子视频解析。
- yande.re 0.0.11、Gelbooru 0.0.11 和 HentaiHaven 0.0.6 改进作品详情读取，yande.re 同时修复原图读取。
- 哔咔漫画 0.0.14 修复列表解析与分页判断。

### 注意事项
- 旧版 Web 备份仍可能含有模型密钥。升级不会清除旧文件中的密钥；如果文件曾对外分享，请在模型服务端更换密钥。

## English

### New
- Select multiple tags on a work’s detail page to find works matching all of them on supported sites. Subscription actions also reflect each site’s capabilities.

### Improvements
- Foldable and split-screen layouts adapt to the window, hinge and system bars. Returning to Discover restores your browsing position.
- On Windows, open the article body, launch an online game or choose a resource channel from the detail page. Character cards can open or start a local Tavern conversation.
- Windows and mobile can exchange reading notes, Tavern resources, edit history and conversations. Web and Android can exchange favorite categories, progress, history, notes, subscriptions, Tavern data, shared settings and optional site sign-in data. Restore reports identify items the destination could not import.

### Fixes
- Fixed Android video unexpectedly switching back to portrait and reloading after entering fullscreen, and playback and resume issues in split screen or after backgrounding the app.
- Fixed media connection failures on some networks and Chinese font fallback and novel layout issues on iOS.
- Fixed a Windows startup crash caused by missing interface resources and inconsistent settings, site sessions and library data after an interrupted restore.
- Web backups exclude Tavern model connections, parameters and API keys. Importing an older backup preserves the local model configuration.

### Plugin updates
- E-Hentai 0.0.23, nhentai 0.0.14, JM 0.0.13 and WNACG 0.0.9 support filtering works by multiple tags.
- 51CG, Heiliao and MRDS have been updated to 0.0.11 with improved video parsing in posts.
- yande.re 0.0.11, Gelbooru 0.0.11 and HentaiHaven 0.0.6 improve detail loading. yande.re also fixes loading original images.
- Picacomic 0.0.14 fixes list parsing and pagination.

### Notes
- Older Web backups may still contain model API keys. Updating the app leaves those files intact. If you shared such a file, rotate the key with your model provider.
