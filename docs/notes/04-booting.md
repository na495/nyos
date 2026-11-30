# 4장. 부팅하기

- [ch04의 코드](https://github.com/na495/nyos/tree/ch04)
- [ch04에서 추가된 내용](https://github.com/na495/nyos/compare/ch03..ch04)

## Keyword


파일 구조 :
```text
nyos/
├── Makefile          # 빌드 자동화
├── nyos.ld           # 링커 스크립트
├── boot/
│   └── Entry.S       # 리셋 벡터 위치에 놓는 부팅 코드
└── build/            # make 결과물
    ├── Entry.o
    ├── nyos.axf
    └── nyos.bin
```

## 부팅
부팅 과정 정의의 종류: 
1. 일반적인 의미 : 시스템에 전원이 들어가서 모든 초기화 작업을 수행 후 펌웨어가 대기(idle)하는 상태
2. 시스템에 전원이 들어가서 ARM 코어가 리셋 익셉션 핸들러를 모두 처리한 다음 C 언어 코드로 넘어가기 전의 상태 -> 이 상태라고 가정함

## 메모리 설계
임베디드 시스템 내 실행파일은 메모리를 다음과 같이 나누어 사용한다.

```text
전체 메모리 (RAM)
│
├── 1. 코드 영역 (text)  ── [읽기/실행 전용] : 코드가 있는 공간
│     ├── 익셉션 벡터 테이블 (리셋, IRQ 등 점프 주소)
│     ├── 작성한 C / 어셈블리 함수 기계어 코드
│     └── 읽기 전용 상수 데이터 (.rodata : const 변수, 문자열 리터럴)
│
└── 2. 데이터 영역 (넓은 의미의 data / BSS) ── [읽기/쓰기 가능]
      │
      ├── [A] 링커가 배치하는 정적 영역 (컴파일 시 크기 결정)
      │     ├── .data 섹션 : 초기값이 있는 전역/static 변수 (심벌, 크기와 초기값이 저장되어있음)
      │     └── .bss  섹션 : 초기값이 없거나 0인 전역/static 변수 (심벌과 크기만 저장되어있음)
      │
      └── [B] 개발자가 주소를 쪼개서 배치하는 실행(Runtime) 영역
            ├── 동작 모드별 스택 : USR/SYS, SVC, IRQ, FIQ, ABT, UND 모드 전용 스택 (7MB)
            ├── 태스크(Task) 스택 : RTOS의 각 태스크(스레드)마다 할당되는 개별 스택 (지역 변수, 복귀 주소)
            └── 동적 할당 영역 (Heap) : malloc() 등으로 실행 중 할당받는 공간
```
<br>

- 순서나 위치 (Where)
  - 일반 임베디드 시스템에서는 `text` 영역을 빠른 메모리(SRAM, TCM 등)에 배치한다.
  - `data` 중에서도 일부 속도에 민감한 데이터들은 링커를 통해 빠른 메모리에 배치한다.
- 크기 (How)
  1. `text` 영역 : 익셉션 벡터를 포함하여 RTOS를 사용하는 펌웨어는 수십 KB 정도를 사용한다.
  2. `data` 영역과 `BSS` 영역 : 데이터의 형태와 데이터의 속성을 고려한다.
     - 데이터의 형태 : 동작 모드별 스택, 태스크 스택, 전역 변수, 동적 메모리 할당 등
     - 데이터의 속성 : 성능 중시 데이터, 큰 공간이 필요한 데이터, 공유 데이터
     - 데이터 하나는 형태와 속성 두 가지 성질을 모두 가진다.

QEMU는 메모리가 넉넉하므로 `text` 영역에 1MB 할당 (0x0000000 - 0x000FFFFF)
QEMU에서는 물리적 메모리 구분이 의미가 없으므로 `data` 영역과 `BSS` 영역에 쭉 배치한다.
<br><br>

- `data` 영역 내 동작 모드(Processor Modes)별 스택(Stack) :
  - USR, SYS (2MB) : `0x00100000 ~ 0x002FFFFF`
    - USR (User) : 일반 응용 프로그램(태스크)이 실행되는 Unprivileged 모드
    - SYS (System) : OS 커널 태스크 등이 실행되는 Privileged 모드
    - 두 모드는 스택 포인터(SP)를 공유한다.
  - SVC (1MB) : `0x00300000 ~ 0x003FFFFF`
    - SVC (Supervisor) : 부팅 직후 CPU의 초기 모드이며 OS 커널이 동작하는 Privileged 모드
  - IRQ (1MB) : `0x00400000 ~ 0x004FFFFF`
    - IRQ (Interrupt Request) : 외부 하드웨어 인터럽트가 발생했을 때 인터럽트 서비스 루틴(ISR)을 처리하는 영역
  - FIQ (1MB) : `0x00500000 ~ 0x005FFFFF`
    - FIQ (Fast Interrupt Request) : DMA 등 빠른 응답이 필요한 최우선 순위 인터럽트 처리용 영역. `IRQ`보다 우선순위가 높으며 전용 레지스터(R8~R12)를 가진다.
  - ABT (1MB) : `0x00600000 ~ 0x006FFFFF`
    - ABT (Abort) : 잘못된 메모리 주소 접근이나 페이지 폴트(Prefetch Abort / Data Abort)가 발생했을 때 진입하여 메모리 예외를 처리하는 영역
  - UND (1MB) : `0x00700000 ~ 0x007FFFFF`
    - UND (Undefined) : CPU가 해석할 수 없는 정의되지 않은 명령어를 처리하는 영역
<br><br>
`data` 영역 내 테스크(Task) 스택(Stack) :
	- 태스크마다 1MB씩 할당한다고 가정하고, 64MB를 할당하면 nyos가 처리할 수 있는 최대 태스크 갯수는 64개이다.

<br>

```text
+-----------------------------------+
|          동적 할당 영역              |  0x04900000 ~ 0x07FFFFFF (55MB)
+-----------------------------------+
|          전역 변수 영역              |  0x04800000 ~ 0x048FFFFF (1MB)
+-----------------------------------+
|          태스크 스택 영역             |  0x00800000 ~ 0x047FFFFF (64MB)
+-----------------------------------+
|          UND 모드 스택              |  0x00700000 ~ 0x007FFFFF (1MB)
+-----------------------------------+
|          ABT 모드 스택              |  0x00600000 ~ 0x006FFFFF (1MB)
+-----------------------------------+
|          FIQ 모드 스택              |  0x00500000 ~ 0x005FFFFF (1MB)
+-----------------------------------+
|          IRQ 모드 스택              |  0x00400000 ~ 0x004FFFFF (1MB)
+-----------------------------------+
|          SVC 모드 스택              |  0x00300000 ~ 0x003FFFFF (1MB)
+-----------------------------------+
|       USR / SYS 모드 스택           |  0x00100000 ~ 0x002FFFFF (2MB)
+-----------------------------------+
|             Text 영역              |  0x00000000 ~ 0x000FFFFF (1MB)
+-----------------------------------+
```



## 익셉션 벡터 테이블
익셉션 벡터 테이블 선언

```armasm
.text
        .code 32

        .global vector_start
        .global vector_end

        vector_start:                                         # 익셉션 벡터 테이블
                LDR PC, reset_handler_addr
                LDR PC, svc_handler_addr
                LDR PC, svc_handler_addr
                LDR PC, pfftch_abt_handler_addr
                LDR PC, data_abt_handler_addr
                B       .
                LDR PC, irq_handler_addr
                LDR PC, fiq_handler_addr

                reset_handler_addr:     .word reset_handler   # 변수 선언
                undef_handler_addr:     .word dummy_handler   # undef_handler_addr : 라벨 | .word : 4바이트(32비트) 확보하는 지시자 | dummy_handler : 초기값
                svc_handler_addr:       .word dummy_handler
                pftch_abt_handler_addr: .word dummy_handler
                irq_handler_addr:       .word dummy_handler
                fiq_handler_addr:       .word dummy_handler
        verctor_end:
        
        reset_handler:                                       # 리셋 익셉션 핸들러
                LDR     R0, =0x10000000
                LDR     R1, [R0]

        dummy_handler:                                       # 더미 핸들러, 무한 루프를 도는 코드
                B       .
.end
```

실행한다.
```shell-session
$ make debug
$ make gdb
$ (gdb) target remote:1234
$ (gdb) continue
$ (gdb) i r
r0             0x10000000          268435456
r1             0x1780500           24642816    # RealView PB-A8 보드 ID, reset_handler 실행 결과.
r2 ~ r12       0x0                 0
sp             0x0                 0x0
lr             0x0                 0
pc             0x44                0x44
cpsr           0x400001d3          1073742291
fpscr          0x0                 0
fpsid          0x410330c0          1090728128
fpexc          0x0                 0
MAIR0          0x0                 0
MAIR1          0x0                 0
DBGDTRTX       0x0                 0
```


## 익셉션 핸들러

