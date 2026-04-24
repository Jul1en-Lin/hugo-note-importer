# hugo-note-importer

`hugo-note-importer` is a small PowerShell utility for turning a markdown note folder into a Hugo page bundle:

- creates `content/post/<post-name>/index.md`
- copies `assets/` automatically when present
- copies locally referenced files from the source note folder
- writes minimal TOML front matter with `date`, `title`, and `draft = false`
- optionally runs a Hugo build check
- optionally commits and pushes only the imported post folder

It was extracted from a working Hugo blog workflow so new notes can be published without manually creating `content/post/<name>/index.md`.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7+
- Hugo repo already initialized
- `git` available in `PATH`
- `hugo.exe` either:
  - inside the Hugo repo root, or
  - available as `hugo` in `PATH`

## Source note layout

Recommended layout:

```text
D:\notes\MyNote\
  MyNote.md
  assets\
    image-1.png
    image-2.png
```

The source can also be:

- a folder containing one main `.md` note and optional `assets/`
- a single `.md` file plus an explicit `-AssetsPath`

## Basic usage

Import a note folder into a Hugo repo:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev
```

Only import files and skip commit or push:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev `
  -SkipGit
```

Commit locally but do not push:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev `
  -SkipPush
```

Import a standalone markdown file and a custom assets directory:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\some-note.md `
  -AssetsPath D:\notes\some-note-assets `
  -PostName some-note `
  -RepoRoot D:\Hugo\dev
```

## Parameters

- `-Source`: source note folder or markdown file
- `-RepoRoot`: target Hugo repository root
- `-ContentRoot`: relative target content path inside the repo, default `content/post`
- `-HugoExe`: optional explicit Hugo executable path
- `-PostName`: target bundle folder name; defaults to source folder or markdown filename
- `-AssetsPath`: explicit assets folder when the source is a single markdown file
- `-CommitMessage`: optional custom commit message
- `-RemoteName`: git remote name, default `origin`
- `-Branch`: push branch override; defaults to current branch
- `-Force`: overwrite an existing target bundle directory
- `-SkipBuildCheck`: skip Hugo validation
- `-SkipGit`: skip `git add`, `git commit`, and `git push`
- `-SkipPush`: commit locally but do not push

## How title and image are derived

- `title` is taken from:
  1. existing front matter title
  2. first level-1 markdown heading
  3. `PostName`
- `image` is taken from the first local image reference found in the markdown body

## Safety behavior

- refuses to overwrite an existing bundle unless `-Force` is used
- refuses to delete paths outside the configured `ContentRoot`
- refuses to continue if the target repo already has staged changes
- only stages the imported post folder, not the whole repo

## Notes

- The script currently parses standard markdown image syntax like `![alt](assets/example.png)`.
- It strips the source front matter and regenerates a minimal TOML front matter block for Hugo.
- If your repo deploys only from a specific branch such as `main`, keep your local branch policy consistent with that workflow.

## License

MIT
