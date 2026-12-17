# Android 发布签名

GitHub 发布必须复用维护者持有的长期签名密钥。缺少配置、证书不符或 APK 验证失败时停止发布，不生成替代密钥。Windows 和 macOS 不需要这些配置。

## 首次配置

如果已有可维护的长期签名密钥，请复用它。此前的 GitHub APK 使用每次构建后删除的临时密钥，不能用新的密钥覆盖安装。在登录了仓库管理员账号的电脑上运行以下命令；私钥、密码不要发到聊天、提交到仓库或放进构建产物。

```bash
(
    set -euo pipefail
    command -v gh >/dev/null || { echo '请先安装 GitHub CLI（gh）。' >&2; exit 1; }
    gh auth status --hostname github.com
    java -version
    umask 077
    repo=tviber/demon-castle
    dir="$HOME/.local/share/demon-castle-signing"
    mkdir -p "$dir"
    chmod 700 "$dir"
    cd "$dir"
    if [[ ! -e android-release.p12 ]]; then
        keytool -genkeypair -storetype PKCS12 -keystore android-release.p12 \
            -alias release -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=Blood Summon HD'
    fi
    fingerprint=$(keytool -exportcert -keystore android-release.p12 -alias release -rfc |
        openssl x509 -outform der | openssl dgst -sha256)
    gh variable set ANDROID_SIGNER_SHA256 --repo "$repo" --body "${fingerprint##* }"
    base64 < android-release.p12 | tr -d '\r\n' | gh secret set ANDROID_KEYSTORE_B64 --repo "$repo"
    gh secret set ANDROID_KEYSTORE_PASSWORD --repo "$repo"
    printf "\nGitHub 签名配置已提交。\n"
)
```

将 `android-release.p12` 和密码安全备份，切勿删除或随意轮换。密码同时用于保护密钥库和私钥；别名为 `release`。指纹是公开信息，但不应自动随密钥一起更改。

## 仅修复 v0.0.6 的 Android 资产

配置后，在 `main` 上运行 `gh workflow run android-v006-signing.yml --ref main --repo tviber/demon-castle`。工作流验证原 tag 和原 APK 的固定哈希，用正式密钥重新签名，并逐个校验 APK 内文件与原包一致。它在原 Release 附加 `-android-arm64-stable.apk` 和校验文件，并在发布说明标明下载哪个，不移动 tag、不替换旧文件或桌面包。上传失败时重试原 publish 作业。

旧签名用户只需迁移一次：旧版导出存档并另存 → 卸载旧版 → 安装固定签名版 → 在标题页导入存档。不要先卸载。

## 本地验证

只在本机模拟打包可用 `ANDROID_TEMP_SIGNING=1 scripts/package-release.sh android`。这种 APK 不能作为更新分发；GitHub Actions 不接受这个开关。
