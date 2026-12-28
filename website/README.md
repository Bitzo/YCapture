# YCapture 官网

Cloudflare Workers Static Assets 只发布 `public/`。仅根路径按浏览器首选语言或用户手动选择跳转。中英文固定地址分别是
`https://ycapture.alieliefun.com/zh/` 和 `https://ycapture.alieliefun.com/en/`。
安装包仍托管在 GitHub Releases。

## 本地开发

使用 Node.js 22.12+、npm 和 Python 3。以下命令在仓库根目录开始。

```sh
cd website
npm ci
npm run build
npm run check
npm run dev
```

打开 Wrangler 输出的本地地址。检查语言切换时可使用无痕窗口清除先前选择。
`npm run check` 使用 Wrangler dry-run，不发布。

编辑 `site.py` 、`site_content.py` 和 `guides.py` 后运行 `npm run build`。脚本生成两种语言的
HTML、robots.txt 和 sitemap.xml，并从仓库的 `docs/assets/` 同步 README 共用图片。
CSS、JavaScript、404 页面和 WebP 素材直接维护在 `public/`。提交时包含生成文件。
改域名时同步调整 `site.py` 的默认地址和 `wrangler.jsonc` 的 routes，再重新生成。

## Cloudflare Workers Builds

1. 在 Cloudflare 账号中确认 `alieliefun.com` 区域已激活，检查 `ycapture` 子域名是否已有业务或冲突的 DNS 记录。
2. 创建 Worker 并连接 GitHub 仓库。名称使用 `ycapture-website`，生产分支 `main`，根目录 `website`。
3. 构建命令填 `npm run build`，部署命令填 `npm run deploy`。使用平台自动安装依赖，保留仓库中的锁文件。若设置构建监视路径，包含仓库根目录下的 `website/**` 和 `docs/assets/**`。
4. 首次生产部署会通过 Custom Domain 绑定域名并由 Cloudflare 管理 DNS 和证书。配置关闭 workers.dev 和版本预览地址。上线后检查首页、/en/、/robots.txt、/sitemap.xml 及不存在路径的 404 状态。

## 手动发布

若不使用 Git 集成，在本地完成上述构建和检查后，在 website 目录运行
`npx wrangler login`，使用 `npx wrangler whoami` 核对账号，再运行
`npm run deploy`。此命令会发布并绑定配置中的正式域名。
