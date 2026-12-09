# 系统配置备份

一键备份/恢复系统配置文件，支持增量备份（时间戳版本管理）。

## 目录结构

```
~/Work/backup-config/
├── backup.sh              # 主备份脚本
├── .gitignore             # git 忽略规则（保护隐私/大文件）
├── versions/              # 版本备份目录（按时间戳，本地保留/云盘同步）
│   ├── 20261209_154023/   # 配置备份版本
│   │   ├── .bashrc, .config/nvim/, .ssh/config...
│   │   └── MANIFEST.txt
│   ├── 20261209_152940/   # 软件包备份版本
│   │   └── packages/
│   │       ├── pacman-explicit.txt
│   │       ├── aur.txt
│   │       └── SUMMARY.txt
│   ├── latest-snapshot/   # 【git 追踪】最新版本快照（用于提交 git）
│   │   ├── .bashrc, .config/nvim/, .ssh/config...
│   │   ├── packages/
│   │   │   ├── pacman-explicit.txt
│   │   │   └── aur.txt
│   │   └── GIT_SYNC_INFO.txt
│   └── ...
└── latest -> versions/20261209_154023  # 最新配置版本软链接
```

## 使用方法

```bash
# 进入备份目录
cd ~/Work/backup-config

# ===== 配置文件备份 =====
# 创建新备份（增量，带时间戳）
./backup.sh backup

# 查看所有备份版本
./backup.sh list

# 对比当前配置与最新备份的差异
./backup.sh diff

# 恢复最新备份
./backup.sh restore

# 恢复指定版本
./backup.sh restore-version 20261209_152121

# ===== 软件包备份 =====
# 备份软件包列表（pacman/AUR/Flatpak/pip/npm/cargo）
./backup.sh packages-backup

# 查看软件包备份版本
./backup.sh packages-list

# 恢复最新软件包
./backup.sh packages-restore

# 恢复指定版本软件包
./backup.sh packages-restore-version 20261209_152121

# ===== Git 同步（一键上传）=====
# 生成 git 快照（合并最新配置 + 最新软件包，自动排除敏感文件）
./backup.sh git-sync

# 一键：生成快照 + 提交 + 推送到远程仓库
./backup.sh git-push

# 自定义提交信息
./backup.sh git-push "feat: update nvim config"

# ===== 通用 =====
# 清理旧版本（保留最近 5 个）
./backup.sh clean -k 5

# 试运行（不实际执行）
./backup.sh backup --dry-run

# 显示帮助
./backup.sh --help
```

## 备份内容

脚本默认备份以下配置（可在 `backup.sh` 的 `CONFIG_PATHS` 数组中自定义）：

### Shell 配置
- `.bashrc`, `.bash_profile`, `.profile`, `.bash_logout`

### Git 配置
- `.gitconfig`, `.gitignore_global`

### SSH 配置
- `.ssh/config`, `.ssh/known_hosts`

### 编辑器配置
- `.config/nvim`, `.config/zed`

### 终端配置
- `.config/kitty`, `.config/fish`, `.config/fastfetch`

### 窗口管理器 / Wayland
- `.config/niri`, `.config/swayidle`, `.config/waybar`, `.config/wofi`, `.config/mako`

### 输入法
- `.config/fcitx5`, `.config/fcitx`

### GTK/主题
- `.config/gtk-3.0`, `.config/gtk-4.0`, `.config/xsettingsd`, `.gtkrc-2.0`

### 开发工具
- `.config/gh`, `.config/lazygit`, `.config/mpv`
- `.cargo/config.toml`, `.rustup/settings.toml`

### 字体
- `.config/fontconfig`, `.local/share/fonts`

## 自动化建议

可加入 crontab 定时备份：

```bash
# 每天凌晨 3 点自动备份配置
0 3 * * * /home/shen/Work/backup-config/backup.sh backup

# 每周备份软件包列表（周日）
0 4 * * 0 /home/shen/Work/backup-config/backup.sh packages-backup

# 每周清理旧版本，保留最近 10 个
0 5 * * 0 /home/shen/Work/backup-config/backup.sh clean -k 10

# 每周一键同步推送到 git（周一凌晨 6 点）
0 6 * * 1 /home/shen/Work/backup-config/backup.sh git-push "chore: weekly sync $(date +\%Y-\%m-\%d)"
```

## Git 同步工作流（推荐）

将 **最新版本快照** 提交到 git 仓库，实现配置的版本控制和跨机器同步。

### 简化版（推荐，一键完成）
```bash
# 1. 日常备份（本地保留完整历史）
./backup.sh backup
./backup.sh packages-backup

# 2. 一键：生成快照 + 提交 + 推送
./backup.sh git-push

# 或自定义提交信息
./backup.sh git-push "feat: update nvim config"
```

### 手动版（需要自定义提交流程）
```bash
# 1. 日常备份
./backup.sh backup
./backup.sh packages-backup

# 2. 生成 git 友好的快照
./backup.sh git-sync

# 3. 手动提交
cd ~/Work/backup-config
git add versions/latest-snapshot/ .gitignore backup.sh README.md
git commit -m "chore: sync config snapshot $(date +%Y-%m-%d)"
git push
```

### 跨机器同步：新机器恢复
```bash
# 1. Clone 仓库（自动获取 latest-snapshot）
git clone <your-repo> ~/Work/backup-config
cd ~/Work/backup-config

# 2. 直接用脚本恢复（从 latest-snapshot）
# 注意：需要先初始化脚本
chmod +x backup.sh
./backup.sh restore
./backup.sh packages-restore
```

> **注意**：
> - `versions/202*` (历史版本) **不进 git**，建议用云盘/NAS/rclone 同步
> - `versions/latest-snapshot/` **进 git**，作为"最新已知良好配置"
> - 敏感文件（`.ssh/known_hosts`, `.ssh/id_*`, `.gitconfig`, `.config/gh/hosts.yml` 等）已自动排除

## 重装系统后恢复

1. 重装系统并安装基础工具（git、yay/paru、flatpak 等）
2. 将 `~/Work/backup-config` 目录复制回来（或从云盘/NAS同步）
3. 恢复配置文件：
   ```bash
   cd ~/Work/backup-config
   ./backup.sh restore
   ```
4. 恢复软件包（需要网络，可能耗时较长）：
   ```bash
   ./backup.sh packages-restore
   ```
5. 重启相关应用或重新登录

> **提示**：建议先恢复配置，再恢复软件包。软件包恢复会自动跳过已安装的包。

## 排除规则

默认排除以下模式（可在 `EXCLUDE_PATTERNS` 中修改）：
- `*cache*`, `*Cache*`
- `*.log`, `*.tmp`
- `*node_modules*`, `*target*`
- `*.lock`
- `Trash*`, `trash*`
- `*.sqlite-wal`, `*.sqlite-shm`
