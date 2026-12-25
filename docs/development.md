# Japan Driver 开发文档

## 技术概览

- Flutter Web
- Riverpod 状态管理
- GoRouter 页面路由
- remoooo.com 后端用户数据存储（Firebase ID Token 鉴权）
- Firebase Auth / Google 登录
- Google Cloud Translation Basic v2 多语言直连翻译
- Nginx 静态部署

项目优先支持 Web，同时保留 Flutter 的移动端和桌面端复用能力。

## 本地环境

当前 Flutter SDK 路径：

```bash
/Users/remosama/development/flutter/bin/flutter
```

安装依赖并启动 Web 应用：

```bash
/Users/remosama/development/flutter/bin/flutter pub get
/Users/remosama/development/flutter/bin/flutter run -d chrome
```

## Firebase 配置

Google 登录所需配置保存在项目根目录的 `.firebase-config.json`。该文件已被 Git 忽略，本地模板为 `.firebase-config.example.json`。

新环境中先创建配置文件：

```bash
cp .firebase-config.example.json .firebase-config.json
```

然后填写对应 Firebase Web 项目的配置。Firebase Console 中还需要：

- 启用 Authentication 的 Google 登录提供方。
- 将 `remoooo.com` 加入 Authorized domains。

带 Firebase 配置构建：

```bash
/Users/remosama/development/flutter/bin/flutter build web \
  --base-href /jp-driver/ \
  --dart-define-from-file=.firebase-config.json
```

## 题库数据

本地题库位于 `scraped/`，包含题目、图片和相关资源。该目录不会提交到 Git，但 Flutter 构建时会将其打包进 `build/web`。

因此：

- 修改本地 `scraped/` 后重新部署，线上题库会一起更新。
- Git push 不会单独上传题库。
- 在另一台电脑开发时，需要另外准备 `scraped/` 目录。

### 构建时精简题库

`scraped/` 里的 JSON 保留抓取到的全部字段，其中一半以上网页用不到。`pubspec.yaml` 给每个题库文件配置了 asset transformer（`bin/slim_question_bank.dart`），`flutter run`、`flutter test` 和 `flutter build` 会自动去掉这些字段和多余的 ruby 标签，不会修改 `scraped/` 里的原文件。

该脚本列出的是要删除的字段。以后在题库里新增字段时会自动保留，不需要改脚本。

### 内置字体

Flutter Web 不能使用设备上的字体。如果应用没有自带日文字体，浏览器会在答题过程中不断从 Google Fonts 下载字体碎片，文字会延迟显示。因此仓库自带 `assets/fonts/NotoSansJP-subset.woff2`，只包含题库和界面用到的字符。

字体里没有的字符（例如简体中文翻译）仍会从 Google Fonts 下载，所以新增少量题目时不必更新字体。大量新增题目后可以重新生成：

```bash
pip install fonttools brotli
python3 scripts/build_app_font.py 'NotoSansJP[wght].ttf'
```

源字体来自 [google/fonts](https://github.com/google/fonts/tree/main/ofl/notosansjp)，许可证见 `assets/fonts/OFL.txt`。

### 多小问题型

危险预测场景题在 JSON 中仍作为一个大题保存，并通过 `subquestions` 保存 3 个独立的判断小问。当前题库包含：

- 卒検前一问一答：30 个场景题。
- 卒検前测试形式：30 个场景题。
- 第二阶段「危険予測ディスカッション」：97 个场景题。

每个 `subquestions` 元素必须包含 `text`、`ruby_html` 和 `answer`。修改或重新抓取题库后，应运行 `flutter test`；题库测试会检查全部 157 条场景题均包含 3 个小问，避免抓取结果再次退化成单一 ○/×。

### 中文译文

全部题目的中文译文保存在 `scraped/translations_zh_full.json`，和题库一样不提交到 Git。运行以下命令，把译文写入 7 个题库 JSON 的 `question_zh`、`explanation_zh` 和 `subquestions[].text_zh`：

```bash
python3 scripts/apply_chinese_translations.py
```

重新抓取题库后需要再运行一次。脚本可以重复运行，不会修改日文原文和答案。译文按题目 ID 对应，并核对日文原文；原文有变化的题目不会套用旧译文，而是列出来等待重新翻译。只想检查、不写入时加 `--check`。

修改译文时，编辑 `translations_zh_full.json` 后重新运行脚本，不要直接改题库 JSON。

脚本的测试：

```bash
python3 scripts/test_apply_chinese_translations.py
```

## 用户数据后端

登录后，客户端通过 `Authorization: Bearer <Firebase ID Token>` 调用
`https://remoooo.com/jp-driver-api/v1/progress`。后端使用 Google Secure Token
公钥验证 Token，并只按验签结果中的 `uid` 读取或保存进度、收藏、评论和答题记录。
客户端传入的用户 ID 不参与服务端数据归属判断。

每次上传都会替换该用户的整份数据。因此客户端必须先读取到云端数据，才能修改和上传；读取失败时会自动重试，期间不会上传。所有修改都要经过 `ProgressController._update`，不要直接基于空数据保存。上传失败的修改会保留在页面里，稍后自动重试。

多台设备可以同时使用同一个帐号。客户端上传时用 `baseUpdatedAt` 说明自己是基于哪个版本修改的；如果其他设备已经保存了新版本，后端返回 409 和最新数据，客户端用 `ProgressStore.merge` 把双方的修改合并后重新上传：

- 答题次数相加，收藏、评论和答题记录按各自的增删合并；同一套题的未完成进度以较晚保存的为准。
- 数据里的 `saveIds` 记录最近的上传。上传成功但响应丢失时，客户端靠它判断后端是否已经保存，避免重复计算答题次数。
- 页面重新获得焦点时会读取一次最新数据。

不带 `baseUpdatedAt` 的旧版网页仍然可以保存，但会像以前一样覆盖整份数据。新版网页也可以配合没有版本检查的旧后端使用，只是没有冲突保护，所以网页和后端可以按任意顺序部署。

第一次读取不到云端数据时，客户端会将旧版 SharedPreferences 中当前帐号的
数据上传到后端，成功后删除旧本地副本。

部署后端：

```bash
./scripts/deploy_backend_remoooo.sh
```

脚本以 `remo` 登录并通过 sudo 操作，依次构建镜像、在镜像里运行后端测试、备份数据库，然后替换容器。新版本无法启动时会自动换回旧版本。替换期间保存功能会中断几秒，网页会自动重试。

- 数据库在服务器的 `/srv/remoooo/jp-driver-api/data`，每次部署前的备份在 `/srv/remoooo/jp-driver-api/backups`。
- 上一个版本的容器会保留为 `jp-driver-api-previous`。要手动换回，先删除 `jp-driver-api`，再把它改回原名并启动。
- nginx 的 `/jp-driver-api/` 规则写在服务器的 `/etc/nginx/snippets/remoooo-apps.conf`，内容与 `server/nginx-jp-driver-api.inc` 相同，脚本不会修改它。

题库内容目前用于私有验证。公开发布前需要确认题目、图片和音频的使用授权。

## 检查与构建

```bash
/Users/remosama/development/flutter/bin/flutter analyze
/Users/remosama/development/flutter/bin/flutter test
/Users/remosama/development/flutter/bin/flutter build web \
  --release \
  --base-href /jp-driver/ \
  --dart-define-from-file=.firebase-config.json
```

### 猴子测试

`test/monkey_test.dart` 会随机点击、滑动、返回、刷新、调整窗口、断网和重连，并检查有没有报错、卡住的页面、重复打开的页面，以及云端学习记录有没有丢失。`flutter test` 只运行 8 个随机种子，改动练习或进度保存的代码后可以多跑一些：

```bash
flutter test test/monkey_test.dart --dart-define=MONKEY_SEEDS=100
```

`test/progress_sync_test.dart` 会让三台设备同时随机修改进度，并逐项核对最后的结果，可以用 `--dart-define=SYNC_SEEDS=300` 多跑一些。

失败信息会给出种子编号和最后几步操作。同一个种子每次操作都相同，可以这样重现：

```bash
flutter test test/monkey_test.dart \
  --dart-define=MONKEY_FIRST_SEED=<种子编号> --dart-define=MONKEY_SEEDS=1 \
  --dart-define=MONKEY_STEPS=<当时的步数>
```

翻译功能配置参见 [translation_backend.md](translation_backend.md)。当前实现不使用 Firebase Functions；翻译结果缓存在当前浏览器本地。

在本地预览已经构建的版本：

```bash
python3 -m http.server 8787 --directory build/web
```

## 部署

网站部署地址：<https://remoooo.com/jp-driver/>

代码或题库修改完成后，在项目根目录运行：

```bash
./scripts/deploy_remoooo.sh
```

部署脚本会自动：

1. 读取本地 `.firebase-config.json`。
2. 根据题库 JSON 生成 `assets/question_bank_manifest.json`。
3. 以 `/jp-driver/` 为基础路径构建 Flutter Web release。
4. 将 `build/web/` 同步到服务器。
5. 检查配置并重新加载 Nginx。

可通过环境变量覆盖部署参数：

```bash
FLUTTER_BIN=/path/to/flutter \
SSH_KEY=/path/to/key.pem \
REMOTE=user@example.com \
REMOTE_DIR=/path/on/server \
./scripts/deploy_remoooo.sh
```

当前默认值定义在 `scripts/deploy_remoooo.sh` 中。

脚本以 `remo` 登录并通过 sudo 操作。它还会把 `server/nginx-jp-driver-static.inc`
上传到 `/etc/nginx/snippets/jp-driver-static.conf`，检查配置后重新加载 Nginx。该配置让 `/jp-driver/assets/`、`.js`、`.json`、字体和图片走
短期浏览器缓存，同时让 `/jp-driver/index.html`、`main.dart.js` 和
`flutter_bootstrap.js` 保持 `no-cache`，避免发布后入口和主包被长期缓存。

## Git 与线上同步

Git 和线上部署是两个独立动作。提交并推送代码不会自动更新网站；部署脚本始终使用这台电脑上的当前文件，包括未纳入 Git 的本地题库。

推荐更新流程：

```bash
# 检查修改
/Users/remosama/development/flutter/bin/flutter analyze
/Users/remosama/development/flutter/bin/flutter test

# 提交源代码（按需）
git add .
git commit -m "update"
git push

# 发布当前本地版本
./scripts/deploy_remoooo.sh

```
