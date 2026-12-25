# CruxPet

Git 커밋과 포모도로 타이머로 펫을 키우는 **macOS 메뉴바 생산성 펫 앱**입니다.

## 주요 기능

- **메뉴바 펫 4종**: 슬라임(기본), 고양이(Lv.15), 강아지(Lv.25), 유령(Lv.35)
- **Git 커밋 연동**: 글로벌 `post-commit` hook을 통해 커밋 시 자동 EXP 획득 및 알림
- **포모도로 타이머**: 15/25/50분 집중 시간 설정, 짧은 휴식(5분) 및 긴 휴식(15분, 4세션 주기)
- **성장 & 보상 시스템**
  - 일일 목표 및 완료 보너스 EXP
  - 연속 활동 스트릭 및 EXP 배율 (최대 ×1.5)
  - 주간 활동 통계 차트(`Swift Charts`), 7일 스트릭 캘린더
  - 일일 퀘스트 및 올클리어 보너스
  - 무한 마일스톤 업적 및 특수 업적
  - 조건 달성 시 해금되는 동료 슬라임 5종
- **커스터마이징**: 펫 종류·이름, 슬라임 커스텀 색상, 포모도로 시간, 일일 목표
- **공유 카드**: 오늘의 활동 카드 미리보기 및 macOS 공유/클립보드 복사
- **자동 업데이트**: [Sparkle](https://sparkle-project.org/) 기반 `appcast.xml` 자동 업데이트

## 요구 사항

- macOS 14.6 이상
- Git CLI (커밋 연동 시)

## 설치 방법

1. [GitHub Releases](https://github.com/Jinyoung-King/CruxPet/releases)에서 최신 `CruxPet-<version>.dmg`를 다운로드합니다.
2. DMG를 열고 `CruxPet.app`을 `Applications` 폴더로 드래그합니다.
3. 앱을 실행하면 메뉴바에 발자국 아이콘이 나타납니다.

> **안내 (Ad-hoc 서명)**: 현재 배포 빌드는 Apple Developer ID 서명/공증이 적용되어 있지 않습니다. 처음 실행 시 Gatekeeper 경고가 표시되면 Finder에서 우클릭 → **열기**로 실행하거나 터미널에서 아래 명령어를 실행하세요.
>
> ```bash
> xattr -cr /Applications/CruxPet.app
> ```

## Git 커밋 연동 동작 방식

앱 최초 실행 시 `~/.cruxpet/events.json`에 커밋 타임스탬프를 기록하는 `post-commit` hook을 설정합니다.

- 기존 `git config --global core.hooksPath`가 **설정되어 있지 않으면** `~/.config/git/hooks`를 생성해 설정합니다.
- 이미 `core.hooksPath`가 **설정되어 있으면** 기존 경로를 변경하지 않고 해당 경로의 `post-commit` 파일에만 CruxPet 라인을 추가합니다.
- 앱이 실행 중이 아닐 때 쌓인 커밋도 다음 실행 시 자동으로 반영됩니다.

## 개발 및 빌드

```bash
# 테스트 실행
xcodebuild test -scheme CruxPet -destination "platform=macOS"

# Release 아카이브 (로컬)
xcodebuild archive \
  -scheme CruxPet \
  -configuration Release \
  -archivePath /tmp/CruxPet.xcarchive \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=YES \
  CODE_SIGNING_ALLOWED=YES \
  OTHER_CODE_SIGN_FLAGS="--timestamp=none"
```

### 디렉터리 구조

```text
CruxPet/              macOS 앱 소스 (SwiftUI, @Observable, Swift Charts, Sparkle)
CruxPetTests/         단위 테스트 (XCTest / Swift Testing)
scripts/release.sh    버전 번프·태그·푸시 스크립트
.github/workflows/    CI 테스트 및 태그 기반 릴리즈 워크플로
appcast.xml           Sparkle 자동 업데이트 피드
docs/superpowers/     기능 설계 스펙 및 구현 플랜
```

## 릴리즈 절차

릴리즈는 **GitHub Actions(`.github/workflows/release.yml`)**가 단일 경로로 처리합니다.

1. `main` 브랜치의 working tree가 깨끗한 상태에서 아래 명령어를 실행합니다.
   ```bash
   ./scripts/release.sh <X.Y.Z>
   ```
2. 스크립트가 `CruxPet.xcodeproj/project.pbxproj`의 `MARKETING_VERSION`과 `CURRENT_PROJECT_VERSION`을 올리고 커밋, 태그(`v<X.Y.Z>`), 푸시를 수행합니다.
3. 태그 푸시를 감지한 GitHub Actions가 **테스트 → Release 빌드 → DMG 생성(`/Applications` 링크 포함) → Sparkle 서명 → GitHub Release 업로드 → `appcast.xml` 업데이트 및 커밋**을 자동으로 실행합니다.

### 필요한 GitHub Secret

- `SPARKLE_PRIVATE_KEY`: Sparkle EdDSA 개인 키 (`SUPublicEDKey`와 짝을 이룸)
