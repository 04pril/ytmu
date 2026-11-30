# 일반 유튜브 직접 재생

이 포크는 `kes158/YTMusicUltimate`의 `MYmain`과 `dayanch96/YTMusicUltimate`의 `main`을 병합했습니다. 원본의 중첩 `.xm` 소스 빌드 수정도 반영하여 볼륨 바를 포함합니다. 기존 Now Playing 연결 수정과 위젯 저장소 브리지는 유지합니다.

## 사용

계정 → YTMusicUltimate → 플레이어 → **일반 유튜브로 재생**. 기본값은 켜짐이며 설정 변경은 다음 요청부터 적용됩니다. 끄면 원래 YouTube Music 재생 응답을 사용합니다. 음질은 제공되는 AAC 중 가장 높은 비트레이트를 선택합니다.

Laya의 `IosRegularYouTube`와 같은 `VISIONOS 0.1` 프로필을 사용하여 `www.youtube.com/sw.js_data`에서 게스트 세션을 만들고 `/youtubei/v1/player`를 요청합니다. 앱의 Google 로그인 쿠키나 인증 헤더는 이 요청에 전달하지 않습니다. 선택한 동영상 ID, AAC 형식, HTTPS Googlevideo 주소와 바이트 범위를 확인하고 실제 `206` 음원 응답을 받은 뒤 기존 플레이어에 넘깁니다.

동일 곡의 동시 요청은 공유하고, 검증한 주소는 만료 30초 전까지 최대 5분간 캐시합니다. 세션 오류 때 게스트 세션을 한 번만 새로 받습니다. 직접 재생 실패나 지원하지 않는 앱 내부 구조에서는 원래 응답/오류를 유지합니다. 요청마다 곡 ID를 검증하며 다른 곡으로 임의 대체하지 않습니다.

## 홈·보관함 지역 제한 수정 (v0.2.1)

v0.2에서는 재생 요청만 일반 YouTube로 연결했으므로 홈·보관함의 YouTube Music 목록 요청에는 국가 제한이 남아 있었습니다. v0.2.1은 일반 유튜브 모드에서 홈·보관함 탭을 `m.youtube.com`의 홈과 `/feed/library`로 연결합니다. 앱 안의 WebKit 화면에서 목록·재생목록·검색·계정 전환을 사용합니다. 국가 제한 메시지에도 일반 YouTube 열기 버튼을 제공하며, 설정에 두 화면의 바로가기를 추가했습니다.

이는 YouTube Music의 지역 제한된 추천·보관함 서버를 복구하는 기능이 아니라 일반 YouTube 화면을 여는 대체 경로입니다. 웹 보관함은 WebKit의 영구 쿠키 저장소를 사용하여 한 번 로그인한 세션을 유지합니다. 네이티브 Google 계정 로그인과 별개이므로 웹에서 같은 계정으로 로그인해야 할 수 있습니다. 비밀번호·쿠키를 앱 코드에서 읽거나 게스트 음원 요청에 전달하지 않습니다.

일반 YouTube의 동영상 링크는 9.44.2에서 확인한 계정 범위의 command responder event로 기존 플레이어에 전달합니다. SPA 방식의 페이지 내 링크 클릭도 처리합니다. 앱 버전에서 이 연결을 지원하지 않거나 responder가 없으면 선택한 동영상을 일반 YouTube 웹 화면에서 엽니다. 이 경로는 재생목록 전체 큐를 네이티브 큐로 가져오지는 않습니다.

일반 유튜브 모드를 끄면 원래 홈·보관함 탭 동작을 사용합니다. 다운로드·탐색 등 다른 탭은 변경하지 않습니다. 홈·보관함 웹 화면의 로그인과 실제 iPhone에서의 네이티브 플레이어 연결은 설치 후 확인이 필요합니다.

## 호환성과 범위

`YTPlayerService`의 세 요청 메서드, `YTPlaybackRequest.protoRequest`, `YTInnerTubeRequest.unserializedBody`, `YTPlayerResponse._playerData`, 스트림·바이트 범위 프로퍼티를 제공된 포크의 9.44.2 IPA에서 정적으로 확인했습니다. 설치 시 메서드 인자와 반환 형식을 확인하고, 재생 성공 enum은 해당 앱의 protobuf descriptor에서 조회합니다. 기존 응답의 복사본에 스트림을 적용하여 큐·메타데이터·플레이어 설정을 보존합니다.

WireGuard와 HTTP/HTTPS/SOCKS 앱 프록시, 설정 화면, Go 엔진, 관련 빌드 옵션·워크플로·테스트는 삭제했습니다. 기존 설치에 남은 프록시 환경설정은 더 이상 읽지 않습니다. 예전에 프록시가 들어간 IPA에 별도 dylib만 추가하는 방식으로 업데이트하면 기존 프록시 코드가 남으므로, 이 저장소의 전체 빌드 워크플로로 새 IPA를 만드세요.

Laya의 별도 검색 화면·애드온·무손실 소스·삭제된 공식 음원에 대한 재검색은 이 트윅에 포함하지 않습니다. 일반 유튜브에서 사용 불가능한 곡, 로그인이나 연령 확인이 필요한 콘텐츠, 앱 내부 API 변경은 재생되지 않을 수 있습니다.

## 검증

```sh
xcrun clang -Wno-nullability-completeness -fobjc-arc -fblocks -framework Foundation tests/youtube/harness.m -o /tmp/ytmu-youtube-check
/tmp/ytmu-youtube-check
node tests/youtube/catalog-clicks.js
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
