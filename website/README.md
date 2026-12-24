# glMusic 介绍网站

React 19 + Tailwind CSS v4 + Vite，玻璃组件来自
[bilalgursen/liquid-glass](https://github.com/bilalgursen/liquid-glass)（MIT，
组件源码原样复制在 `src/components/liquid-glass/`，许可证见该目录 `LICENSE`），
按钮、导航、主题切换、FAQ 与移动端底栏均为 WebGL 折射玻璃。

## 开发与发布

```sh
cd website
npm install
npm run dev     # 本地预览
npm run build   # 产物输出到 ../docs
```

构建产物提交到仓库 `docs/`，GitHub Pages 从 main 分支 `/docs` 目录托管，
地址 https://golove.github.io/glMusic/ 。下载按钮在运行时读取 GitHub
最新 Release，发布新版后网站无需改动。
