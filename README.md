# Device Migration

Windows, WSL/Linux, macOS 개발 환경을 새 기기로 이전할 때 사용하는 에이전트 스킬입니다. 설치 프로그램과 개발 도구를 조사하고, 이전 가이드를 작성하며, 이전 전후의 환경을 비교하는 스크립트와 참고 문서를 제공합니다.

## 구성

- [device-migration.skill](device-migration.skill): 업로드한 원본 스킬 패키지
- [SKILL.md](SKILL.md): 스킬 설명과 이전 절차
- [scripts/](scripts/): 운영체제별 조사 스크립트와 이전 결과 비교 도구
- [references/](references/): 운영체제별 복원, 자격 증명, 원격 접속 참고 문서

## 사용

스킬 설치를 지원하는 도구에서 원본 `device-migration.skill` 파일을 사용하거나, 소스 폴더를 해당 도구의 스킬 설치 방식에 따라 등록합니다. 자세한 실행 명령과 절차는 [SKILL.md](SKILL.md)를 확인하세요.

이전 전후 조사 결과는 다음 명령으로 비교할 수 있습니다.

```sh
python scripts/compare_kits.py <old-kit-dir> <new-kit-dir>
```

조사 결과인 `migration-kit/`에는 기기 이름, 네트워크 정보, 저장소 주소, 파일 경로가 포함될 수 있습니다. 개인 저장소나 이동식 저장 장치에 보관하세요. 이 공개 저장소에는 스킬 원본과 소스만 포함합니다.

## 검증 범위

게시 전 원본 패키지의 압축 무결성, 소스 일치 여부, UTF-8 인코딩, Python 및 PowerShell/Bash 문법, 비교 도구의 샘플 데이터 실행을 확인합니다. 실제 기기 조사·복원과 운영체제별 전체 실행은 별도로 확인해야 합니다.
