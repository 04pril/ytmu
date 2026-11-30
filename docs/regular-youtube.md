# 일반 유튜브 직접 재생

이 포크는 `kes158/YTMusicUltimate`의 `MYmain`과 `dayanch96/YTMusicUltimate`의 `main`을 병합했습니다. 원본의 중첩 `.xm` 소스 빌드 수정도 반영하여 볼륨 바를 포함합니다. 기존 Now Playing 연결 수정과 위젯 저장소 브리지는 유지합니다.

## 사용

계정 → YTMusicUltimate → 플레이어 → **일반 유튜브로 재생**. 기본값은 켜짐이며 설정 변경은 다음 요청부터 적용됩니다. 끄면 원래 YouTube Music 재생 응답을 사용합니다. 음질은 제공되는 AAC 중 가장 높은 비트레이트를 선택합니다.

Laya의 `IosRegularYouTube`와 같은 `VISIONOS 0.1` 프로필을 사용하여 `www.youtube.com/sw.js_data`에서 게스트 세션을 만들고 `/youtubei/v1/player`를 요청합니다. 앱의 Google 로그인 쿠키나 인증 헤더는 이 요청에 전달하지 않습니다. 선택한 동영상 ID, AAC 형식, HTTPS Googlevideo 주소와 바이트 범위를 확인하고 실제 `206` 음원 응답을 받은 뒤 기존 플레이어에 넘깁니다.

동일 곡의 동시 요청은 공유하고, 검증한 주소는 만료 30초 전까지 최대 5분간 캐시합니다. 세션 오류 때 게스트 세션을 한 번만 새로 받습니다. 직접 재생 실패나 지원하지 않는 앱 내부 구조에서는 원래 응답/오류를 유지합니다. 요청마다 곡 ID를 검증하며 다른 곡으로 임의 대체하지 않습니다.

## 네이티브 홈·보관함 (v0.3.1)

기존 YouTube Music의 홈·보관함 탭 본문에 UIKit 음악 목록을 붙입니다. 앱의 상단 계정 메뉴·하단 탭·플레이어를 유지하며, 음악 목록은 네이티브 화면이며, 계정 연결에만 Google 로그인 화면을 사용합니다. 이전 v0.2.1의 웹 대체 경로는 제거했습니다.

홈은 라야의 대체 홈 방식처럼 최근 재생·좋아요한 음악·내 재생목록으로 구성합니다. 보관함은 좋아요한 음악과 재생목록을 구분합니다. 제목·아티스트·앨범 이미지·길이를 네이티브 셀로 표시하고, 음악 검색과 재생목록 상세, 다음 페이지 불러오기를 제공합니다. 최근 재생은 계정별로 저장합니다.

v0.3의 네이티브 Music OAuth + IOS 카탈로그 요청은 라야의 동작과 달랐으며 사용자의 비공개 목록을 불러오지 못했습니다. v0.3.1에서는 이를 일반 YouTube WEB 세션으로 교체했습니다.

홈 또는 보관함의 **YouTube 계정 연결 → Google 로그인 → 이 계정 사용**을 한 번 진행합니다. 로그인 전용 `Source/YouTubeAuth`의 WKWebView는 라야와 같은 Safari 사용자 에이전트를 사용하고, 일반 YouTube에서 로그인 쿠키·ytcfg의 프로필 정보를 수집합니다. Music 지역 제한 페이지를 피하도록 일반 YouTube로 돌아옵니다. 캡처한 세션으로 `FEplaylist_aggregation`을 요청하고 서버의 `loggedOut=false`와 목록 응답을 확인한 후에만 Keychain에 저장합니다. 앱 계정을 전환하면 세션과 최근 재생을 분리하고 이전 응답을 버립니다. 같은 앱 계정에서 웹 계정을 다시 연결해도 이전 요청은 폐기하고 열린 탭을 갱신합니다.

인증 요청은 라야와 같은 `https://www.youtube.com/youtubei/v1/`의 WEB 클라이언트(ID 1), Cookie, SAPISIDHASH, Origin/X-Origin/Referer, X-Goog-AuthUser와 브랜드 프로필 범위를 사용합니다. SAPISID는 정확한 쿠키 이름과 라야의 우선순위로 선택합니다. 공개 검색과 음원 요청에는 로그인 쿠키를 전송하지 않으며 API 리다이렉트도 따르지 않습니다. 로그인 정보는 Keychain과 WebKit의 로그인 저장소에만 보관하며 로그나 오류 메시지에 포함하지 않습니다.

재생목록은 `FEplaylist_aggregation`의 기본 목록과 영어 Saved 필터를 병합하며 각각의 다음 페이지를 유지합니다. 좋아요는 음악 전용 `VLLM`과 일반 `VLLL`을 병합·중복 제거합니다. 일반 좋아요의 미확인 항목은 player의 Music 분류로 걸러냅니다. 목록 상세는 `VL` + 재생목록 ID를 사용합니다. 로그인 만료·HTTP 오류·목록 누락은 원인을 구분하여 표시합니다.

검증은 실제 공개 WEB 검색, 공개 AAC 음원 바이트 수신, 모의 비공개 계정의 서명·연결 실패·계정 전환·좋아요 병합·Saved 필터·페이지 처리와 UIKit 화면 실행까지입니다. 실제 iPhone Google 로그인과 비공개 계정 목록, 스피커 출력은 이 검증에 포함하지 않습니다. 모의 계정으로 목록을 그린 결과를 실제 사용자 보관함 성공으로 취급하지 않습니다.

일반 유튜브 모드를 끄면 붙인 목록을 제거하고 원래 앱 본문을 사용합니다. 다른 탭은 유지합니다. 앱 내부 재생 연결과 실제 Google 계정의 보관함 동기화는 설치 후 확인해야 합니다.

## 호환성과 범위

`YTPlayerService`의 세 요청 메서드, `YTPlaybackRequest.protoRequest`, `YTInnerTubeRequest.unserializedBody`, `YTPlayerResponse._playerData`, 스트림·바이트 범위 프로퍼티를 제공된 포크의 9.44.2 IPA에서 정적으로 확인했습니다. 설치 시 메서드 인자와 반환 형식을 확인하고, 재생 성공 enum은 해당 앱의 protobuf descriptor에서 조회합니다. 기존 응답의 복사본에 스트림을 적용하여 큐·메타데이터·플레이어 설정을 보존합니다.

WireGuard와 HTTP/HTTPS/SOCKS 앱 프록시, 설정 화면, Go 엔진, 관련 빌드 옵션·워크플로·테스트는 삭제했습니다. 기존 설치에 남은 프록시 환경설정은 더 이상 읽지 않습니다. 예전에 프록시가 들어간 IPA에 별도 dylib만 추가하는 방식으로 업데이트하면 기존 프록시 코드가 남으므로, 이 저장소의 전체 빌드 워크플로로 새 IPA를 만드세요.

Laya의 별도 검색 화면·애드온·무손실 소스·삭제된 공식 음원에 대한 재검색은 이 트윅에 포함하지 않습니다. 일반 유튜브에서 사용 불가능한 곡, 로그인이나 연령 확인이 필요한 콘텐츠, 앱 내부 API 변경은 재생되지 않을 수 있습니다.

## 검증

```sh
xcrun clang -Wno-nullability-completeness -fobjc-arc -fblocks -framework Foundation tests/youtube/harness.m -o /tmp/ytmu-youtube-check
/tmp/ytmu-youtube-check
xcrun clang -Wno-nullability-completeness -fobjc-arc -fblocks -framework Foundation -framework Security tests/youtube/native-catalog.m -o /tmp/ytmu-native-catalog-check
/tmp/ytmu-native-catalog-check
python3 -m unittest discover -s tests/packaging -v
xcrun clang -fobjc-arc -fblocks -framework Foundation tests/nowplaying/harness.m -o /tmp/ytmu-nowplaying-check
/tmp/ytmu-nowplaying-check
```

`Regular YouTube playback checks`도 네트워크·네이티브 서비스 모의 테스트와 iOS arm64 컴파일을 실행합니다. 별도의 실제 네트워크 확인에서 공개 동영상 한 곡의 AAC(itag 140) 음원 바이트 수신까지 확인했습니다. 모의 테스트와 이 범위 요청 확인은 iPhone에서의 오디오 출력 성공을 의미하지 않습니다. 설치 후 일반 곡, 빠른 곡 전환, 다음/이전, 반복·셔플, 잠금화면, 백그라운드, AirPlay, 로그인 보관함, 다운로드 재생을 확인하세요.

## 원본 업데이트 추적

`Track upstream changes`는 매일 한국 시간 08:15에 두 원본의 새 커밋을 확인하고 별도 업데이트 초안 PR을 만듭니다. 이미 병합된 커밋에는 아무 작업도 하지 않습니다. 병합 충돌은 Actions 요약에 기록하고 중단합니다. 업데이트 PR을 검토하여 직접 재생 기능과 프록시 제거가 보존되는지 확인한 다음 병합합니다. GitHub 저장소 설정에서 Actions의 PR 생성 권한이 허용되어 있어야 합니다.

## 기존 포크 IPA로 릴리즈 만들기

기존 9.44.2 IPA의 메인 트윅과 리소스를 전부 교체하고 예전 독립 Now Playing shim을 제거하여 중복 hook을 방지할 수 있습니다. 원본의 추가 트윅과 위젯 확장은 유지합니다.

```sh
bash scripts/build-repair.sh output/YTMUPlaybackRepair.dylib --groups-only
python3 scripts/package-direct.py ORIGINAL.ipa output/YTMusicUltimate_DirectYouTube.ipa --tweak .theos/obj/YTMusicUltimate.dylib --bridge output/YTMUPlaybackRepair.dylib
python3 scripts/check-widgets.py ORIGINAL.ipa output/YTMusicUltimate_DirectYouTube.ipa
```

`--tweak`에는 이 저장소에서 전체 빌드한 dylib를 지정해야 합니다. 패키저는 새 직접 재생 클래스가 없거나 기존 프록시 클래스가 남은 파일을 거부합니다. 결과 IPA는 설치 도구에서 앱·확장·dylib 전체를 다시 서명하세요.

## 네이티브 화면 렌더링 검증

`tests/catalog-ui`는 실제 카탈로그 UIKit 컴포넌트를 Mac Catalyst에서 실행하는 모의 계정 테스트입니다. 원본 앱과 같은 이름의 browse 컨테이너 아래에 목록을 붙이고, 곡 선택의 네이티브 command event 전달과 다른 탭 이동 시 목록 제거를 검증합니다. 홈·보관함 PNG는 `/tmp/ytmu-native-home.png`, `/tmp/ytmu-native-library.png`에 저장합니다. 네트워크와 계정은 모의 객체이며 실제 Google 계정 동기화 테스트와 구분합니다.

```sh
xcodegen generate --spec tests/catalog-ui/project.yml
xcodebuild -project tests/catalog-ui/NativeCatalogPreview.xcodeproj -scheme NativeCatalogPreview -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' -derivedDataPath .build-input/native-ui-derived CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build
open -n .build-input/native-ui-derived/Build/Products/Debug-maccatalyst/NativeCatalogPreview.app
```

공개 검색을 실제 네트워크로 점검하려면 다음 선택 검사를 실행합니다. 로그인 정보는 필요하지 않습니다.

```sh
xcrun clang -Wno-nullability-completeness -fobjc-arc -fblocks -framework Foundation -framework Security tests/youtube/live-catalog.m -o /tmp/ytmu-live-catalog
/tmp/ytmu-live-catalog
```
