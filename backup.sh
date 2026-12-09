#!/bin/bash
# 系统配置一键备份/恢复脚本
# 支持增量备份（时间戳）、全量备份、一键恢复

set -euo pipefail

# 配置
BACKUP_ROOT="$HOME/Work/backup-config"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
LATEST_LINK="$BACKUP_ROOT/latest"
VERSIONS_DIR="$BACKUP_ROOT/versions"

# 要备份的配置路径（相对于 $HOME）
CONFIG_PATHS=(
    # Shell 配置
    ".bashrc"
    ".bash_profile"
    ".profile"
    ".bash_logout"
    
    # Git 配置
    ".gitconfig"
    ".gitignore_global"
    
    # SSH 配置
    ".ssh/config"
    ".ssh/known_hosts"
    
    # 编辑器配置
    ".config/nvim"
    ".config/zed"
    
    # 终端配置
    ".config/kitty"
    ".config/fish"
    ".config/fastfetch"
    
    # 窗口管理器 / Wayland 配置
    ".config/niri"
    ".config/swayidle"
    ".config/waybar"
    ".config/wofi"
    ".config/mako"
    
    # 输入法配置
    ".config/fcitx5"
    ".config/fcitx"
    
    # GTK/主题配置
    ".config/gtk-3.0"
    ".config/gtk-4.0"
    ".config/xsettingsd"
    ".gtkrc-2.0"
    
    # 其他常用工具配置
    ".config/gh"
    ".config/lazygit"
    ".config/mpv"
    ".config/yazi"
    ".config/btop"
    ".config/htop"
    
    # 开发工具配置
    ".config/cargo"
    ".config/rustup"
    ".cargo/config.toml"
    ".rustup/settings.toml"
    
    # 字体配置
    ".config/fontconfig"
    ".local/share/fonts"
    
    # 系统级配置（需要 sudo）
    # "/etc/hosts"
    # "/etc/fstab"
)

# ===== 软件包备份配置 =====
# 包管理器命令
PACMAN_CMD="pacman"
AUR_HELPER_CMD="yay"  # 或 paru
FLATPAK_CMD="flatpak"

# 要备份的包列表类型
PACKAGE_TYPES=(
    "pacman-explicit"   # 官方仓库显式安装的包
    "pacman-all"        # 官方仓库所有包（含依赖）
    "aur"               # AUR 包
    "flatpak"           # Flatpak 包
    # "pip"              # Python pip 包（可选）
    # "npm"              # npm 全局包（可选）
    # "cargo"            # cargo 安装的二进制（可选）
)

# 排除的模式（不备份的文件/目录）
EXCLUDE_PATTERNS=(
    "*cache*"
    "*Cache*"
    "*.log"
    "*.tmp"
    "*node_modules*"
    "*target*"
    "*.lock"
    "Trash*"
    "trash*"
    "*.sqlite-wal"
    "*.sqlite-shm"
    # 额外排除：不需要的缓存/大文件
    "*.sixel"
    "*/.git"
    "*lazy-lock.json"
    "*/lazy/"
)

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

# 显示帮助
show_help() {
    cat << EOF
系统配置备份/恢复脚本

用法: $0 <命令> [选项]

命令:
    backup      创建新的增量备份（默认，含配置文件）
    restore     从最新备份恢复配置
    restore-version <版本名>  从指定版本恢复
    list        列出所有备份版本
    diff        对比当前配置与最新备份的差异
    clean       清理旧备份（保留最近 N 个）
    init        初始化备份目录结构

软件包管理命令:
    packages-backup        备份软件包列表（pacman/AUR/Flatpak/pip/npm/cargo）
    packages-restore       从最新备份恢复软件包
    packages-restore-version <版本名>  从指定版本恢复软件包
    packages-list          列出所有软件包备份版本

Git 同步命令:
    git-sync               同步最新版本到 git 快照目录（versions/latest-snapshot/）
    git-push [msg]         自动 git-sync + commit + push 到远程仓库

选项:
    -h, --help     显示帮助
    -v, --verbose  详细输出
    -n, --dry-run  试运行（不实际执行）
    -k, --keep N   clean 命令保留最近 N 个版本（默认 10）

示例:
    $0 backup                           # 创建新备份（配置文件）
    $0 packages-backup                  # 备份软件包列表
    $0 restore                          # 恢复最新配置
    $0 packages-restore                 # 恢复最新软件包
    $0 restore-version 20241209_143000  # 恢复指定版本配置
    $0 packages-restore-version 20241209_143000  # 恢复指定版本软件包
    $0 list                             # 列出所有版本
    $0 packages-list                    # 列出软件包备份版本
    $0 diff                             # 查看配置差异
    $0 clean -k 5                       # 只保留最近 5 个版本
    $0 git-sync                         # 同步最新版本到 git 快照目录（用于提交 git）
    $0 git-push                         # 一键同步+提交+推送到远程仓库
    $0 git-push "feat: update nvim config"  # 自定义提交信息
EOF
}

# 初始化目录结构
init_dirs() {
    mkdir -p "$VERSIONS_DIR"
    log_success "备份目录已初始化: $BACKUP_ROOT"
}

# 构建 rsync 排除参数
build_exclude_args() {
    local args=()
    for pattern in "${EXCLUDE_PATTERNS[@]}"; do
        args+=("--exclude=$pattern")
    done
    echo "${args[@]}"
}

# 执行备份
do_backup() {
    local version_dir="$VERSIONS_DIR/$TIMESTAMP"
    local exclude_args=($(build_exclude_args))
    local copied=0
    local skipped=0
    
    log_info "开始备份到: $version_dir"
    mkdir -p "$version_dir"
    
    for path in "${CONFIG_PATHS[@]}"; do
        local src="$HOME/$path"
        local dst="$version_dir/$path"
        
        if [[ ! -e "$src" ]]; then
            log_warn "跳过不存在: $path"
            skipped=$((skipped + 1))
            continue
        fi
        
        mkdir -p "$(dirname "$dst")"
        
        if [[ -d "$src" ]]; then
            # 目录：使用 rsync 同步内容
            if rsync -a "${exclude_args[@]}" "$src/" "$dst/" 2>/dev/null; then
                log_info "已备份: $path"
                ((copied++))
            else
                log_warn "备份失败: $path"
            fi
        else
            # 文件：直接复制
            if cp -p "$src" "$dst" 2>/dev/null; then
                log_info "已备份: $path"
                copied=$((copied + 1))
            else
                log_warn "备份失败: $path"
            fi
        fi
    done
    
    # 更新 latest 软链接
    ln -sfn "$version_dir" "$LATEST_LINK"
    
    # 生成备份清单
    local hostname_val=$(cat /etc/hostname 2>/dev/null || hostname 2>/dev/null || echo "unknown")
    cat > "$version_dir/MANIFEST.txt" << MANIFEST_EOF
备份时间: $(date)
备份版本: $TIMESTAMP
源主机: $hostname_val
源用户: $(whoami)
备份项目数: $copied
跳过项目数: $skipped
MANIFEST_EOF
    
    log_success "备份完成! 版本: $TIMESTAMP"
    log_info "已备份: $copied 个项目, 跳过: $skipped 个项目"
    log_info "最新备份链接: $LATEST_LINK -> $version_dir"
}

# ===== 软件包备份功能 =====

# 备份软件包列表
do_packages_backup() {
    local version_dir="$VERSIONS_DIR/$TIMESTAMP"
    local pkg_dir="$version_dir/packages"
    
    log_info "开始备份软件包列表到: $pkg_dir"
    mkdir -p "$pkg_dir"
    
    # 1. 官方仓库显式安装的包（推荐用于恢复）
    if command -v "$PACMAN_CMD" >/dev/null 2>&1; then
        log_info "备份 pacman 显式安装包..."
        "$PACMAN_CMD" -Qqe > "$pkg_dir/pacman-explicit.txt" 2>/dev/null || true
        local count=$(wc -l < "$pkg_dir/pacman-explicit.txt")
        log_info "  显式安装包: $count 个"
        
        log_info "备份 pacman 所有包（含依赖）..."
        "$PACMAN_CMD" -Qq > "$pkg_dir/pacman-all.txt" 2>/dev/null || true
        count=$(wc -l < "$pkg_dir/pacman-all.txt")
        log_info "  所有包: $count 个"
    fi
    
    # 2. AUR 包
    if command -v "$AUR_HELPER_CMD" >/dev/null 2>&1; then
        log_info "备份 AUR 包..."
        "$PACMAN_CMD" -Qqm > "$pkg_dir/aur.txt" 2>/dev/null || true
        local count=$(wc -l < "$pkg_dir/aur.txt")
        log_info "  AUR 包: $count 个"
    elif command -v paru >/dev/null 2>&1; then
        log_info "备份 AUR 包..."
        pacman -Qqm > "$pkg_dir/aur.txt" 2>/dev/null || true
        local count=$(wc -l < "$pkg_dir/aur.txt")
        log_info "  AUR 包: $count 个"
    fi
    
    # 3. Flatpak 包
    if command -v "$FLATPAK_CMD" >/dev/null 2>&1; then
        log_info "备份 Flatpak 包..."
        "$FLATPAK_CMD" list --app --columns=application > "$pkg_dir/flatpak.txt" 2>/dev/null || true
        local count=$(wc -l < "$pkg_dir/flatpak.txt")
        log_info "  Flatpak 包: $count 个"
    fi
    
    # 4. 可选：pip 包
    if command -v pip >/dev/null 2>&1 || command -v pip3 >/dev/null 2>&1; then
        log_info "备份 pip 包..."
        pip list --format=freeze > "$pkg_dir/pip.txt" 2>/dev/null || pip3 list --format=freeze > "$pkg_dir/pip.txt" 2>/dev/null || true
        local count=$(wc -l < "$pkg_dir/pip.txt")
        log_info "  pip 包: $count 个"
    fi
    
    # 5. 可选：npm 全局包
    if command -v npm >/dev/null 2>&1; then
        log_info "备份 npm 全局包..."
        npm list -g --depth=0 --parseable 2>/dev/null | tail -n +2 | sed 's/.*node_modules\///' > "$pkg_dir/npm.txt" || true
        local count=$(wc -l < "$pkg_dir/npm.txt")
        log_info "  npm 全局包: $count 个"
    fi
    
    # 6. 可选：cargo 安装的二进制
    if command -v cargo >/dev/null 2>&1; then
        log_info "备份 cargo 安装的二进制..."
        cargo install --list 2>/dev/null | grep '^[a-zA-Z0-9]' | awk '{print $1}' > "$pkg_dir/cargo.txt" || true
        local count=$(wc -l < "$pkg_dir/cargo.txt")
        log_info "  cargo 二进制: $count 个"
    fi
    
    # 生成包清单摘要
    cat > "$pkg_dir/SUMMARY.txt" << SUMMARY_EOF
软件包备份摘要
备份时间: $(date)
备份版本: $TIMESTAMP

$(if [[ -f "$pkg_dir/pacman-explicit.txt" ]]; then echo "pacman 显式安装: $(wc -l < "$pkg_dir/pacman-explicit.txt") 个"; fi)
$(if [[ -f "$pkg_dir/pacman-all.txt" ]]; then echo "pacman 所有包: $(wc -l < "$pkg_dir/pacman-all.txt") 个"; fi)
$(if [[ -f "$pkg_dir/aur.txt" ]]; then echo "AUR 包: $(wc -l < "$pkg_dir/aur.txt") 个"; fi)
$(if [[ -f "$pkg_dir/flatpak.txt" ]]; then echo "Flatpak 包: $(wc -l < "$pkg_dir/flatpak.txt") 个"; fi)
$(if [[ -f "$pkg_dir/pip.txt" ]]; then echo "pip 包: $(wc -l < "$pkg_dir/pip.txt") 个"; fi)
$(if [[ -f "$pkg_dir/npm.txt" ]]; then echo "npm 全局包: $(wc -l < "$pkg_dir/npm.txt") 个"; fi)
$(if [[ -f "$pkg_dir/cargo.txt" ]]; then echo "cargo 二进制: $(wc -l < "$pkg_dir/cargo.txt") 个"; fi)
SUMMARY_EOF
    
    log_success "软件包列表备份完成!"
    cat "$pkg_dir/SUMMARY.txt"
}

# 恢复软件包
do_packages_restore() {
    local version_dir="$1"
    local pkg_dir="$version_dir/packages"
    
    if [[ ! -d "$pkg_dir" ]]; then
        log_error "备份版本中无软件包列表: $pkg_dir"
        return 1
    fi
    
    log_info "从 $pkg_dir 恢复软件包..."
    log_warn "这将安装大量软件包，可能需要较长时间且需要网络连接！"
    
    read -p "确认继续? (y/N) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "已取消恢复"
        return 0
    fi
    
    # 1. 恢复 pacman 显式安装包（推荐方式）
    if [[ -f "$pkg_dir/pacman-explicit.txt" ]] && [[ -s "$pkg_dir/pacman-explicit.txt" ]]; then
        log_info "安装 pacman 显式安装包..."
        # 过滤掉已安装的包
        local to_install=()
        while IFS= read -r pkg; do
            if ! "$PACMAN_CMD" -Q "$pkg" >/dev/null 2>&1; then
                to_install+=("$pkg")
            fi
        done < "$pkg_dir/pacman-explicit.txt"
        
        if [[ ${#to_install[@]} -gt 0 ]]; then
            log_info "需安装 ${#to_install[@]} 个包: ${to_install[*]}"
            sudo "$PACMAN_CMD" -S --needed "${to_install[@]}"
        else
            log_info "所有包已安装"
        fi
    fi
    
    # 2. 恢复 AUR 包
    if [[ -f "$pkg_dir/aur.txt" ]] && [[ -s "$pkg_dir/aur.txt" ]]; then
        log_info "安装 AUR 包..."
        local to_install=()
        while IFS= read -r pkg; do
            if ! "$PACMAN_CMD" -Q "$pkg" >/dev/null 2>&1; then
                to_install+=("$pkg")
            fi
        done < "$pkg_dir/aur.txt"
        
        if [[ ${#to_install[@]} -gt 0 ]]; then
            log_info "需安装 ${#to_install[@]} 个 AUR 包: ${to_install[*]}"
            if command -v "$AUR_HELPER_CMD" >/dev/null 2>&1; then
                "$AUR_HELPER_CMD" -S --needed "${to_install[@]}"
            elif command -v paru >/dev/null 2>&1; then
                paru -S --needed "${to_install[@]}"
            else
                log_warn "未找到 AUR 助手，请手动安装: ${to_install[*]}"
            fi
        else
            log_info "所有 AUR 包已安装"
        fi
    fi
    
    # 3. 恢复 Flatpak 包
    if [[ -f "$pkg_dir/flatpak.txt" ]] && [[ -s "$pkg_dir/flatpak.txt" ]] && command -v "$FLATPAK_CMD" >/dev/null 2>&1; then
        log_info "安装 Flatpak 包..."
        while IFS= read -r pkg; do
            if ! "$FLATPAK_CMD" list --app --columns=application | grep -q "^$pkg$"; then
                log_info "  安装: $pkg"
                "$FLATPAK_CMD" install -y flathub "$pkg" || log_warn "安装失败: $pkg"
            fi
        done < "$pkg_dir/flatpak.txt"
    fi
    
    # 4. 恢复 pip 包
    if [[ -f "$pkg_dir/pip.txt" ]] && [[ -s "$pkg_dir/pip.txt" ]] && (command -v pip >/dev/null 2>&1 || command -v pip3 >/dev/null 2>&1); then
        log_info "安装 pip 包..."
        pip install -r "$pkg_dir/pip.txt" 2>/dev/null || pip3 install -r "$pkg_dir/pip.txt" 2>/dev/null || log_warn "pip 安装部分失败"
    fi
    
    # 5. 恢复 npm 全局包
    if [[ -f "$pkg_dir/npm.txt" ]] && [[ -s "$pkg_dir/npm.txt" ]] && command -v npm >/dev/null 2>&1; then
        log_info "安装 npm 全局包..."
        while IFS= read -r pkg; do
            npm install -g "$pkg" 2>/dev/null || log_warn "安装失败: $pkg"
        done < "$pkg_dir/npm.txt"
    fi
    
    # 6. 恢复 cargo 二进制
    if [[ -f "$pkg_dir/cargo.txt" ]] && [[ -s "$pkg_dir/cargo.txt" ]] && command -v cargo >/dev/null 2>&1; then
        log_info "安装 cargo 二进制..."
        while IFS= read -r pkg; do
            cargo install "$pkg" 2>/dev/null || log_warn "安装失败: $pkg"
        done < "$pkg_dir/cargo.txt"
    fi
    
    log_success "软件包恢复完成!"
}

# 列出软件包备份
do_packages_list() {
    log_info "软件包备份版本:"
    echo
    if [[ -d "$VERSIONS_DIR" ]]; then
        ls -1t "$VERSIONS_DIR" | while read -r version; do
            local pkg_dir="$VERSIONS_DIR/$version/packages"
            if [[ -d "$pkg_dir" ]]; then
                local summary="$pkg_dir/SUMMARY.txt"
                if [[ -f "$summary" ]]; then
                    echo "  $version"
                    cat "$summary" | sed 's/^/    /'
                else
                    echo "  $version (无摘要)"
                fi
                echo
            fi
        done
    else
        log_warn "暂无备份版本"
    fi
}

# 同步最新版本到 git 友好目录（用于提交到 git 仓库）
# 合并最新配置备份 + 最新软件包备份
do_git_sync() {
    local config_version=""
    local packages_version=""
    
    # 获取最新配置版本（通过 latest 链接）
    if [[ -L "$LATEST_LINK" ]]; then
        config_version=$(readlink -f "$LATEST_LINK")
    fi
    
    # 获取最新软件包版本
    packages_version=$(find_latest_packages_version)
    
    if [[ -z "$config_version" && -z "$packages_version" ]]; then
        log_error "无可用备份"
        return 1
    fi
    
    local snapshot_dir="$BACKUP_ROOT/versions/latest-snapshot"
    local timestamp=$(date +"%Y%m%d_%H%M%S")
    
    log_info "同步到 git 快照目录: $snapshot_dir"
    [[ -n "$config_version" ]] && log_info "  配置源: $(basename "$config_version")"
    [[ -n "$packages_version" ]] && log_info "  软件包源: $(basename "$packages_version")"
    
    # 清理旧快照
    rm -rf "$snapshot_dir"
    mkdir -p "$snapshot_dir"
    
    # 复制配置文件（排除敏感文件 + 缓存/大文件）
    local rsync_excludes=(
        # 敏感文件
        "--exclude=.ssh/known_hosts"
        "--exclude=.ssh/id_*"
        "--exclude=.ssh/authorized_keys"
        "--exclude=.gitconfig"
        "--exclude=.config/gh/hosts.yml"
        # 缓存/临时/大文件（同 EXCLUDE_PATTERNS）
        "--exclude=*.log"
        "--exclude=*.tmp"
        "--exclude=*cache*"
        "--exclude=*Cache*"
        "--exclude=*node_modules*"
        "--exclude=*target*"
        "--exclude=*.lock"
        "--exclude=Trash*"
        "--exclude=trash*"
        "--exclude=*.sqlite-wal"
        "--exclude=*.sqlite-shm"
        "--exclude=*.sixel"
        "--exclude=*/.git"
        "--exclude=*lazy-lock.json"
        "--exclude=*/lazy/"
    )
    
    # 1. 复制配置文件
    if [[ -n "$config_version" && -d "$config_version" ]]; then
        rsync -a "${rsync_excludes[@]}" \
            --exclude="packages/" \
            "$config_version/" "$snapshot_dir/" 2>/dev/null || true
        log_info "已同步配置文件"
    fi
    
    # 2. 复制软件包列表
    if [[ -n "$packages_version" && -d "$packages_version/packages" ]]; then
        mkdir -p "$snapshot_dir/packages"
        cp "$packages_version/packages/pacman-explicit.txt" "$snapshot_dir/packages/" 2>/dev/null || true
        cp "$packages_version/packages/aur.txt" "$snapshot_dir/packages/" 2>/dev/null || true
        cp "$packages_version/packages/flatpak.txt" "$snapshot_dir/packages/" 2>/dev/null || true
        cp "$packages_version/packages/SUMMARY.txt" "$snapshot_dir/packages/" 2>/dev/null || true
        log_info "已同步软件包列表"
    fi
    
    # 3. 生成同步信息
    cat > "$snapshot_dir/GIT_SYNC_INFO.txt" << SYNC_EOF
同步时间: $(date)
配置版本: $(basename "${config_version:-无}")
软件包版本: $(basename "${packages_version:-无}")
同步脚本版本: $timestamp
说明: 此目录用于 git 版本控制，包含最新配置+软件包快照
敏感文件已排除: .ssh/known_hosts, .ssh/id_*, .gitconfig 等
SYNC_EOF
    
    log_success "Git 快照同步完成: $snapshot_dir"
    log_info "可执行: cd $BACKUP_ROOT && git add versions/latest-snapshot/ && git commit -m \"chore: sync config snapshot $(date +%Y-%m-%d)\""
}

# 自动提交并推送到远程 git 仓库
do_git_push() {
    local commit_msg="${1:-chore: sync config snapshot $(date +%Y-%m-%d)}"
    
    # 先执行 git-sync 生成最新快照
    log_info "步骤 1/4: 生成 git 快照..."
    do_git_sync || return 1
    
    cd "$BACKUP_ROOT" || return 1
    
    # 检查是否是 git 仓库
    if [[ ! -d ".git" ]]; then
        log_warn "不是 git 仓库，尝试初始化..."
        read -p "初始化 git 仓库? (y/N) " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            git init
            log_info "请设置远程仓库: git remote add origin <your-repo-url>"
        else
            log_error "需要 git 仓库才能推送"
            return 1
        fi
    fi
    
    # 检查远程仓库
    if ! git remote -v | grep -q origin; then
        log_warn "未配置远程仓库 (origin)"
        read -p "输入远程仓库 URL (如 git@github.com:user/repo.git): " remote_url
        if [[ -n "$remote_url" ]]; then
            git remote add origin "$remote_url"
        else
            log_error "需要远程仓库才能推送"
            return 1
        fi
    fi
    
    # 检查是否有变更
    if git diff --quiet HEAD -- versions/latest-snapshot/ .gitignore backup.sh README.md 2>/dev/null; then
        log_info "无变更，无需推送"
        return 0
    fi
    
    # 步骤 2: 添加文件
    log_info "步骤 2/4: 添加文件..."
    git add versions/latest-snapshot/ .gitignore backup.sh README.md 2>/dev/null || true
    
    # 步骤 3: 提交
    log_info "步骤 3/4: 提交变更..."
    if git commit -m "$commit_msg"; then
        log_success "提交成功"
    else
        log_warn "提交失败或无变更"
        return 0
    fi
    
    # 步骤 4: 推送
    log_info "步骤 4/4: 推送到远程仓库..."
    local branch=$(git branch --show-current 2>/dev/null || echo "main")
    if git push -u origin "$branch"; then
        log_success "推送成功! 分支: $branch"
    else
        log_error "推送失败，可能需要先 pull 或解决冲突"
        return 1
    fi
}

# 执行恢复
do_restore() {
    local version_dir="$1"
    
    if [[ ! -d "$version_dir" ]]; then
        log_error "备份版本不存在: $version_dir"
        return 1
    fi
    
    log_info "从 $version_dir 恢复配置..."
    log_warn "这将覆盖现有配置，建议先备份当前配置！"
    
    read -p "确认继续? (y/N) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_info "已取消恢复"
        return 0
    fi
    
    local restored=0
    for path in "${CONFIG_PATHS[@]}"; do
        local src="$version_dir/$path"
        local dst="$HOME/$path"
        
        if [[ ! -e "$src" ]]; then
            continue
        fi
        
        mkdir -p "$(dirname "$dst")"
        
        if [[ -d "$src" ]]; then
            # 目录：使用 rsync 同步内容
            if rsync -a "$src/" "$dst/"; then
                log_info "已恢复: $path"
                restored=$((restored + 1))
            else
                log_warn "恢复失败: $path"
            fi
        else
            # 文件：直接复制
            if cp -p "$src" "$dst"; then
                log_info "已恢复: $path"
                restored=$((restored + 1))
            else
                log_warn "恢复失败: $path"
            fi
        fi
    done
    
    log_success "恢复完成! 共恢复 $restored 个项目"
}

# 列出版本
do_list() {
    log_info "可用备份版本:"
    echo
    if [[ -d "$VERSIONS_DIR" ]]; then
        ls -1t "$VERSIONS_DIR" | while read -r version; do
            local manifest="$VERSIONS_DIR/$version/MANIFEST.txt"
            if [[ -f "$manifest" ]]; then
                local date_line=$(grep "^备份时间:" "$manifest" | cut -d: -f2-)
                local count_line=$(grep "^备份项目数:" "$manifest" | cut -d: -f2-)
                echo "  $version  ($date_line, $count_line 项)"
            else
                echo "  $version"
            fi
        done
    else
        log_warn "暂无备份版本"
    fi
    
    if [[ -L "$LATEST_LINK" ]]; then
        local latest=$(readlink -f "$LATEST_LINK")
        local latest_name=$(basename "$latest")
        echo
        log_info "最新版本 (latest): $latest_name"
    fi
}

# 对比差异
do_diff() {
    if [[ ! -L "$LATEST_LINK" ]]; then
        log_error "没有最新备份可供对比"
        return 1
    fi
    
    local latest=$(readlink -f "$LATEST_LINK")
    log_info "对比当前配置与最新备份 ($latest):"
    echo
    
    for path in "${CONFIG_PATHS[@]}"; do
        local src="$HOME/$path"
        local dst="$latest/$path"
        
        if [[ -e "$src" && -e "$dst" ]]; then
            if ! diff -rq "$src" "$dst" >/dev/null 2>&1; then
                echo "  差异: $path"
                diff -ru "$dst" "$src" | head -50
                echo "  ..."
            fi
        elif [[ -e "$src" && ! -e "$dst" ]]; then
            echo "  新增: $path (备份中没有)"
        elif [[ ! -e "$src" && -e "$dst" ]]; then
            echo "  删除: $path (当前配置中没有)"
        fi
    done
}

# 清理旧版本
do_clean() {
    local keep="${1:-10}"
    
    if [[ ! -d "$VERSIONS_DIR" ]]; then
        log_warn "无备份版本可清理"
        return 0
    fi
    
    local versions=($(ls -1t "$VERSIONS_DIR"))
    local total=${#versions[@]}
    
    if [[ $total -le $keep ]]; then
        log_info "版本数 ($total) <= 保留数 ($keep)，无需清理"
        return 0
    fi
    
    log_info "将删除 $((total - keep)) 个旧版本，保留最近 $keep 个"
    
    for ((i=keep; i<total; i++)); do
        local version="${versions[i]}"
        local version_dir="$VERSIONS_DIR/$version"
        log_info "删除: $version"
        rm -rf "$version_dir"
    done
    
    log_success "清理完成"
}

# 查找最新的包含软件包备份的版本
find_latest_packages_version() {
    if [[ ! -d "$VERSIONS_DIR" ]]; then
        return 1
    fi
    
    local versions=($(ls -1t "$VERSIONS_DIR"))
    for version in "${versions[@]}"; do
        # 跳过 git 快照目录
        [[ "$version" == "latest-snapshot" ]] && continue
        if [[ -d "$VERSIONS_DIR/$version/packages" ]]; then
            echo "$VERSIONS_DIR/$version"
            return 0
        fi
    done
    return 1
}

# 主函数
main() {
    local command="${1:-backup}"
    local verbose=false
    local dry_run=false
    local keep=10
    local version=""
    
    # 先检查全局帮助标志
    if [[ "$command" == "-h" || "$command" == "--help" ]]; then
        show_help
        exit 0
    fi
    
    # 解析参数
    shift || true
    while [[ $# -gt 0 ]]; do
        case $1 in
            -h|--help)
                show_help
                exit 0
                ;;
            -v|--verbose)
                verbose=true
                shift
                ;;
            -n|--dry-run)
                dry_run=true
                shift
                ;;
            -k|--keep)
                keep="$2"
                shift 2
                ;;
            *)
                version="$1"
                shift
                ;;
        esac
    done
    
    # 初始化目录
    init_dirs
    
    case "$command" in
        backup)
            if [[ "$dry_run" == true ]]; then
                log_info "[DRY RUN] 将备份以下路径:"
                for path in "${CONFIG_PATHS[@]}"; do
                    if [[ -e "$HOME/$path" ]]; then
                        echo "  $path"
                    fi
                done
            else
                do_backup
            fi
            ;;
        restore)
            if [[ -L "$LATEST_LINK" ]]; then
                do_restore "$(readlink -f "$LATEST_LINK")"
            else
                log_error "无可用备份"
                exit 1
            fi
            ;;
        restore-version)
            if [[ -z "$version" ]]; then log_error "请指定版本名"; exit 1; fi
            do_restore "$VERSIONS_DIR/$version"
            ;;
        list)
            do_list
            ;;
        diff)
            do_diff
            ;;
        clean)
            do_clean "$keep"
            ;;
        # 软件包管理命令
        packages-backup)
            do_packages_backup
            ;;
        packages-restore)
            local pkg_version=$(find_latest_packages_version)
            if [[ -n "$pkg_version" ]]; then
                do_packages_restore "$pkg_version"
            else
                log_error "无可用软件包备份"
                exit 1
            fi
            ;;
        packages-restore-version)
            if [[ -z "$version" ]]; then log_error "请指定版本名"; exit 1; fi
            do_packages_restore "$VERSIONS_DIR/$version"
            ;;
        packages-list)
            do_packages_list
            ;;
        # Git 同步命令
        git-sync)
            do_git_sync
            ;;
        git-push)
            # 将剩余参数作为 commit message
            shift 2>/dev/null || true
            local commit_msg="$*"
            [[ -z "$commit_msg" ]] && commit_msg="chore: sync config snapshot $(date +%Y-%m-%d)"
            do_git_push "$commit_msg"
            ;;
        init)
            log_success "初始化完成"
            ;;
        *)
            log_error "未知命令: $command"
            show_help
            exit 1
            ;;
    esac
}

main "$@"