<!-- README.md 에서 자동 생성 (make sidebar). 직접 수정 X -->

# nyos

『임베디드 OS 개발 프로젝트』(이만우 저)를 기반으로 만드는 ARM용 RTOS 학습 프로젝트

📖 학습 노트 : https://na495.github.io/nyos/

## 환경

- 타깃: QEMU `realview-pb-a8` (Cortex-A8, ARMv7-A)
- 툴체인: `arm-none-eabi-gcc`, `arm-none-eabi-gdb`
- 에뮬레이터: `qemu-system-arm`

## 구조

```text
.
├── boot/
│   └── Entry.S       # 부팅 코드
├── docs/             # 학습 노트 사이트 (GitHub Pages)
├── scripts/          # 목차 생성 스크립트
├── nyos.ld           # 링커 스크립트
└── Makefile
```
