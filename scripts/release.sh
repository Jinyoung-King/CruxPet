#!/usr/bin/env bash
set -euo pipefail

# ── 인자 ──────────────────────────────────────────────────────────────
VERSION="${1:-}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PBXPROJ="$REPO_ROOT/CruxPet.xcodeproj/project.pbxproj"

# ── Preflight ─────────────────────────────────────────────────────────
preflight() {
    echo "🔍 Preflight 검사 중..."

    if [[ -z "$VERSION" ]]; then
        echo "❌ 버전을 지정하세요: ./scripts/release.sh 1.0.53" >&2
        exit 1
    fi

    if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "❌ 버전 형식 오류 (X.Y.Z 필요): $VERSION" >&2
        exit 1
    fi

    if [[ -n "$(git -C "$REPO_ROOT" status --porcelain)" ]]; then
        echo "❌ git working tree에 uncommitted 변경사항이 있습니다." >&2
        git -C "$REPO_ROOT" status --short >&2
        exit 1
    fi

    local BRANCH
    BRANCH="$(git -C "$REPO_ROOT" branch --show-current)"
    if [[ "$BRANCH" != "main" ]]; then
        echo "❌ main 브랜치에서만 릴리즈할 수 있습니다. (현재: ${BRANCH:-detached})" >&2
        exit 1
    fi

    if git -C "$REPO_ROOT" rev-parse "v${VERSION}" >/dev/null 2>&1; then
        echo "❌ 태그 v${VERSION}이 이미 존재합니다." >&2
        exit 1
    fi

    echo "✅ Preflight 통과 (버전: $VERSION)"
}

# ── 버전 번프 ──────────────────────────────────────────────────────────
bump_version() {
    echo "📝 버전 번프 중: $VERSION"

    local CURRENT_BUILD
    CURRENT_BUILD=$(grep -m1 "CURRENT_PROJECT_VERSION" "$PBXPROJ" | tr -dc '0-9')
    local NEW_BUILD=$(( CURRENT_BUILD + 1 ))

    python3 - "$PBXPROJ" "$VERSION" "$CURRENT_BUILD" "$NEW_BUILD" <<'PYEOF'
import re, sys

path, version, old_build, new_build = sys.argv[1:5]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

text, marketing_count = re.subn(
    r"MARKETING_VERSION = [0-9][0-9.]*;",
    f"MARKETING_VERSION = {version};",
    text,
)
text, build_count = re.subn(
    rf"CURRENT_PROJECT_VERSION = {re.escape(old_build)};",
    f"CURRENT_PROJECT_VERSION = {new_build};",
    text,
)

if marketing_count == 0 or build_count == 0:
    raise SystemExit("pbxproj version replacement failed")

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PYEOF

    echo "   빌드 번호: ${CURRENT_BUILD} → ${NEW_BUILD}"

    git -C "$REPO_ROOT" add "$PBXPROJ"
    git -C "$REPO_ROOT" commit -m "chore: bump version to ${VERSION} (build ${NEW_BUILD})"
    git -C "$REPO_ROOT" tag "v${VERSION}"
    echo "✅ 버전 번프 및 태그 생성 완료: v${VERSION}"
}

# ── 푸시 (GitHub Actions가 빌드·테스트·DMG·서명·릴리즈·appcast 담당) ─
push_release() {
    echo "🚀 원격으로 푸시 중..."
    git -C "$REPO_ROOT" push origin main
    git -C "$REPO_ROOT" push origin "v${VERSION}"

    echo ""
    echo "🎉 릴리즈 트리거 완료: v${VERSION}"
    echo "   GitHub Actions가 테스트, 빌드, DMG 생성, Sparkle 서명, Release 업로드 및 appcast.xml 업데이트를 수행합니다."
    echo "   진행 상황: https://github.com/Jinyoung-King/CruxPet/actions"
}

preflight
bump_version
push_release
