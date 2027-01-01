# Handle

옵시디언 노트에 적어 둔 할 일, 일정, 메모를 다루는 작은 안드로이드 앱입니다. 할 일 하나 체크하려고 옵시디언을 여는 게 번거로워서 만들었습니다.

[English](README.md) · [만든 이야기](STORY.ko.md)

<img src="docs/demo.gif" width="300" alt="Handle 데모: 할 일 체크, 추가, 달력, 아침 보고">

데모에 나오는 노트는 모두 가짜입니다.

| 할 일 | 달력 | 아침 보고 | 옵시디언에서 본 같은 노트 |
|---|---|---|---|
| <img src="docs/images/todos.png" width="200" alt="할 일"> | <img src="docs/images/calendar.png" width="200" alt="달력"> | <img src="docs/images/report.png" width="200" alt="아침 보고"> | <img src="docs/images/obsidian.png" width="200" alt="옵시디언에서 본 같은 노트"> |

## 하는 일

모든 내용은 내 노트 안에 평범한 글 한 줄로 남습니다. 별도 데이터베이스도, 계정도, 인터넷 권한도 없습니다.

```
- [ ] Call broker 📅 2026-12-29
- ALM meeting [event:: 2026-12-29] [time:: 14:00-15:00]
- Riesling goes well with spicy Thai food [[wine]]
```

- **할 일:** 어느 노트에 있든 지난 일, 오늘, 예정, 날짜 없는 일로 모아 보여 줍니다. 추가하고, 체크하고, 날짜를 정하고, 일정에 연결할 수 있습니다.
- **달력:** 월, 주, 일 보기가 있고 여러 날 이어지는 일정도 표시합니다.
- **메모:** 짧게 적고 노트나 일정에 연결할 수 있습니다.
- **아침 보고:** 오늘과 앞으로 나흘을 한 화면에 보여 줍니다.
- **알림:** 직접 고른 항목만 알려 줍니다.

## 현재 상태

개인 프로젝트로 시작한 앱입니다. 노트를 따로 백업해 두기를 권합니다.

- **드물게 실수가 생길 수 있습니다.** 다른 앱이 Handle과 똑같은 순간에 같은 노트를 저장하면 수정한 내용이 사라지거나 섞일 수 있습니다. 안드로이드에는 옵시디언이 따르는 잠금 기능이 없습니다. 다른 경우는 [docs/SPEC.md](docs/SPEC.md)의 "Known limits"에 있습니다(영어).
- **모든 수정을 다시 감사하지는 않았습니다.** 후반 감사 뒤에 고친 것 중 일부는 테스트만 하고 재감사는 하지 않았습니다.
- **안드로이드 전용입니다.** 에뮬레이터와 삼성 테스트폰에서 확인했습니다. 아침 보고와 알림은 안드로이드 7~14에서 써 보지 않았습니다.
- **"모든 파일 접근" 권한을 요청합니다.** 빨리 읽기 위해서입니다. 이 권한 자체는 공유 저장소의 모든 파일에 적용됩니다. 선택한 폴더의 노트만 읽도록 제한하는 것은 Handle의 코드이고, 이 권한으로 파일을 쓰지는 않습니다. 해당 코드는 `DirectReader.kt`에 있습니다.

## 사용 방법

[Releases](../../releases)에서 APK를 내려받아 휴대폰에서 여세요. 안드로이드 7 이상, 64비트 ARM 프로세서가 필요하며 요즘 휴대폰은 대부분 해당됩니다. 설치할 때 브라우저나 파일 앱의 설치 권한을 허용하라는 안내가 나옵니다.

그다음 Handle에서 옵시디언 볼트 폴더를 고르면 됩니다.

### 직접 빌드하기

설치 스크립트는 64비트 리눅스용입니다. Flutter, Java, 안드로이드 도구를 홈 폴더에 설치합니다.

```
./setup.sh             # 안드로이드 라이선스에서 멈추고 동의 방법을 알려 줍니다
. ./env.sh             # 새 터미널마다 실행
tool/make_key.sh       # 프로젝트 밖에 내 서명 키를 만듭니다
fvm flutter test
fvm flutter build apk --release --target-platform android-arm64
adb install build/app/outputs/flutter-apk/app-release.apk
```

가짜 노트 폴더 만들기: `fvm dart run tool/make_vault.dart <새 폴더> 300`

전체 설계는 [docs/SPEC.md](docs/SPEC.md)에 있습니다(영어).

## 짧은 이야기

옵시디언을 열지 않고 할 일을 보고 싶었습니다. 화이트보드에서 Claude와 계획을 세우고, Claude Code로 만들었습니다. 24시간에 걸쳐 실제로 작업한 시간은 약 10시간입니다. 무엇을 만들지, 어느 정도면 충분한지는 제가 정했습니다. 코드는 Claude가 썼고, 별도의 Claude 에이전트들이 검사했습니다. 엉뚱한 할 일이 체크되는 버그처럼 제가 놓친 것들도 찾아냈습니다.

[전체 이야기 읽기](STORY.ko.md)

## 프롬프트

[handle-kickoff-prompt.md](handle-kickoff-prompt.md)는 개발을 시작한 요청서이고, [handle-audit-prompt.md](handle-audit-prompt.md)는 감사용 체크리스트입니다. [CLAUDE.md](CLAUDE.md)에는 Claude가 지킨 규칙이 있습니다. 모두 영어이며, 공개하기 전에 개인 정보 몇 가지를 뺐습니다. 체크리스트에는 모든 파일 접근을 요청하지 않는다고 되어 있지만, 빨리 읽기 위해 나중에 제가 바꿨습니다.

## 라이선스

[MIT](LICENSE)
