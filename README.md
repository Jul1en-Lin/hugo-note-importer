# hugo-note-importer

`hugo-note-importer` 是一个面向 Hugo 博客工作流的 PowerShell 小工具，用来把本地笔记目录一键导入成 Hugo page bundle，省去手动创建 `content/post/<文章目录>/index.md` 的步骤。

它主要解决这类重复操作：

- 手动新建 `content/post/<post-name>/`
- 手动创建 `index.md`
- 手动复制 `assets/`
- 手动补 front matter
- 手动校验 Hugo 是否能正常构建
- 手动只提交这篇文章而不是整个仓库

## 功能

- 自动创建 `content/post/<post-name>/index.md`
- 自动复制同目录下的 `assets/`
- 自动复制 markdown 中引用的本地资源文件
- 自动生成最小 Hugo TOML front matter
- 自动写入 `date`、`title`、`draft = false`
- 可选执行 Hugo 构建校验
- 可选只提交并推送这次导入的文章目录

## 适用场景

适合这种笔记组织方式：

```text
D:\notes\MyNote\
  MyNote.md
  assets\
    image-1.png
    image-2.png
```

也支持：

- 一个目录里只有一个主 `.md` 文件，`assets/` 可有可无
- 单独传入一个 `.md` 文件，再通过 `-AssetsPath` 指定资源目录

## 环境要求

- Windows PowerShell 5.1 或 PowerShell 7+
- 已存在的 Hugo 仓库
- `git` 已加入 `PATH`
- `hugo.exe` 满足以下任一条件：
  - 位于 Hugo 仓库根目录
  - 已作为 `hugo` 加入 `PATH`

## 快速开始

把一个笔记目录导入到 Hugo 仓库：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev
```

脚本会完成这些动作：

1. 识别 `MyNote` 作为文章目录名
2. 创建 `content/post/MyNote/`
3. 生成 `index.md`
4. 复制 `assets/`
5. 从原文中提取标题和首张图片
6. 执行 Hugo 构建校验
7. 可选执行 `git add`、`git commit`、`git push`

## 常用用法

只导入，不执行 git：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev `
  -SkipGit
```

导入并本地提交，但不推送：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev `
  -SkipPush
```

源文件是单个 markdown，资源目录单独指定：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\some-note.md `
  -AssetsPath D:\notes\some-note-assets `
  -PostName some-note `
  -RepoRoot D:\Hugo\dev
```

覆盖已存在的目标文章目录：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev `
  -Force
```

## 参数说明

- `-Source`
  - 源笔记目录或源 markdown 文件
- `-RepoRoot`
  - 目标 Hugo 仓库根目录
- `-ContentRoot`
  - 目标内容目录，相对 `RepoRoot`，默认是 `content/post`
- `-HugoExe`
  - 可选，显式指定 `hugo.exe` 路径
- `-PostName`
  - 目标文章目录名，默认取源目录名或 markdown 文件名
- `-AssetsPath`
  - 当源输入是单个 markdown 文件时，可手动指定资源目录
- `-CommitMessage`
  - 自定义提交信息
- `-RemoteName`
  - git 远程名，默认 `origin`
- `-Branch`
  - 指定推送分支，默认取当前分支
- `-Force`
  - 如果目标文章目录已存在，则覆盖
- `-SkipBuildCheck`
  - 跳过 Hugo 构建校验
- `-SkipGit`
  - 跳过 `git add`、`git commit`、`git push`
- `-SkipPush`
  - 只本地提交，不推送

## 标题与封面图规则

`title` 的提取优先级：

1. 原 markdown front matter 中的 `title`
2. 正文中的第一个一级标题 `# 标题`
3. `PostName`

`image` 的提取规则：

- 取正文中找到的第一张本地图片引用
- 例如 `![alt](assets/example.png)`

## 安全保护

- 默认不覆盖已有文章目录，除非显式传入 `-Force`
- 删除目录时会校验目标路径必须位于 `ContentRoot` 下
- 如果目标 Hugo 仓库已经存在已暂存内容，脚本会直接停止
- git 暂存只针对本次导入的文章目录，不会默认 `git add .`

## 注意事项

- 当前版本主要识别标准 markdown 图片语法
- 脚本会移除原始 front matter，并重新生成一份最小 TOML front matter
- 如果你的 Hugo 仓库只允许某个固定分支触发发布，请确保本地分支策略一致
- 如果你的笔记目录里存在多个 `.md` 文件，建议明确整理成一个主文件，或直接把主 markdown 文件作为 `-Source`

## English Summary

`hugo-note-importer` is a PowerShell utility that imports a local markdown note into a Hugo page bundle.

Main capabilities:

- create `content/post/<post-name>/index.md`
- copy `assets/` automatically
- copy locally referenced files from the source note folder
- generate minimal TOML front matter
- optionally run Hugo validation
- optionally commit and push only the imported post folder

Basic usage:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev
```

If you want a reusable standalone importer for Hugo repositories on Windows, this repo is intended for that workflow.

## License

MIT
