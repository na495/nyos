# 4장. 부팅하기

- [ch04의 코드](https://github.com/na495/nyos/tree/ch04)
- [ch04에서 추가된 내용](https://github.com/na495/nyos/compare/ch03..ch04)

## Keyword

1. 부팅 : 전원이 들어온 뒤 리셋 익셉션 핸들러를 모두 처리하고 C 언어 코드(`main()`)로 넘어가기 직전까지의 과정
2. 메모리 맵 : 실행 파일이 사용할 RAM을 `text` 영역과 `data`/`BSS` 영역(모드별 스택, 태스크 스택, 전역 변수, 힙)으로 나누는 설계 과정
   - `include/MemoryMap.h`
3. 익셉션 벡터 테이블 : 익셉션이 발생했을 때 CPU가 점프하는 핸들러 주소 목록 (`0x00000000`부터 배치)
4. 동작 모드 : CPU의 실행 상태 (USR, SYS, SVC, IRQ, FIQ, ABT, UND)
   - `CPSR` 하위 5비트(M[4:0])로 전환
   - `include/ARMv7AR.h`
5. 뱅크드 레지스터 : 동작 모드마다 따로 가지는 레지스터 (`SP` 등)
   - 리셋 핸들러에서 모드를 차례로 바꾸며 각 모드의 `SP`에 스택 꼭대기 주소를 넣음


부팅 흐름 :
```mermaid
flowchart LR
    A["전원 ON"] --> B["리셋 벡터로 이동<br/>(0x00000000)"]
    B --> C["리셋 익셉션 핸들러 실행"]
    C --> D["동작 모드별 스택 설정<br/>(SVC → IRQ → FIQ → ABT → UND → SYS)"]
    D --> E["main() 진입"]
```


파일 구조 :
```text
nyos/
├── boot
│   ├── Entry.bin
│   ├── Entry.o
│   ├── Entry.S
│   └── Main.c
├── include
│   ├── ARMv7AR.h
│   └── MemoryMap.h
├── Makefile
├── nyos.axf
└── nyos.ld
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

boot/Entry.S :
```armasm
.text
        .code 32

        .global vector_start
        .global vector_end

        vector_start:                                         # 익셉션 벡터 테이블
                LDR PC, reset_handler_addr
                LDR PC, undef_handler_addr
                LDR PC, svc_handler_addr
                LDR PC, pftch_abt_handler_addr
                LDR PC, data_abt_handler_addr
                B       .
                LDR PC, irq_handler_addr
                LDR PC, fiq_handler_addr

                reset_handler_addr:     .word reset_handler   # 변수 선언
                undef_handler_addr:     .word dummy_handler   # undef_handler_addr : 라벨 | .word : 4바이트(32비트) 확보하는 지시자 | dummy_handler : 초기값
                svc_handler_addr:       .word dummy_handler
                pftch_abt_handler_addr: .word dummy_handler
                data_abt_handler_addr:  .word dummy_handler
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

실행하면 현재 리셋 익셉션 핸들러에는 SYS_ID를 읽는 코드가 들어있으므로 `R1`에 보드 ID가 저장되어있다.

terminal :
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
리셋 익셉션 핸들러는 메모리 맵을 설정하는 작업을 수행한다.
앞에서 설계한 메모리 맵을 바탕으로 동작 모드 별 스택 주소를 각 동작 모드의 뱅크드 레지스터 SP에 설정하는 작업이 필요하다.
동작 모드별 스택이 모두 설정되고 니면 C언어 main() 함수로 진입한다. 이후 C언어로 임베디드 시스템을 제어할 수 있다.

ARM은 앞서 이야기한 듯이 7개의 동작 모드가 있다.
이 중 USR 모드와 SYS 모드는 레지스터를 공유하므로 SP 레지스터는 총 6개가 뱅크드 레지스터로 사용된다.

리셋 익셉션 핸들러에서는 동작모드를 순차변경하면서 SP 레지스터에 정해진 값을 넣는 작업을 수행한다.
이 과정으로 각 동작 모드의 스택이 초기화된다.

### 스택 만들기

C언어 헤더 파일(MemoryMap.h)을 먼저 만든다.
C언어 헤더 파일이지만 GCC로 컴파일하면 Entry.S 어셈블리어 파일에도 사용할 수 있다.
	순수 어셈블러(as)는 C언어 문법인 `#include`나 `#define`을 전혀 이해하지 못함.
	하지만, gcc를 통해 빌드하면 GCC가 먼저 C 전처리기(Preprocessor)를 실행하면,
	매크로(`INST_ADDR_START`)를 어셈블리 코드로 바꾸어 어셈블러에게 넘겨준다.

include/MemoryMap.h :
```c
// 각 메모리 영역의 시작 주소 (Start Address)
#define INST_ADDR_START        0            // 명령어(.text) 영역 시작 주소
#define USRSYS_STACK_START     0x00100000   // USR / SYS 모드 스택 시작 주소 (1MB ~)
#define SVC_STACK_START        0x00300000   // SVC 모드 스택 시작 주소 (3MB ~)
#define IRQ_STACK_START        0x00400000   // IRQ 모드 스택 시작 주소 (4MB ~)
#define FIQ_STACK_START        0x00500000   // FIQ 모드 스택 시작 주소 (5MB ~)
#define ABT_STACK_START        0x00600000   // ABT 모드 스택 시작 주소 (6MB ~)
#define UND_STACK_START        0x00700000   // UND 모드 스택 시작 주소 (7MB ~)
#define TASK_STACK_START       0x00800000   // 태스크별 개별 스택 영역 시작 주소 (8MB ~)
#define GLOBAL_ADDR_START      0x04800000   // 전역 변수(.data, .bss) 영역 시작 주소(72MB ~)
#define DALLOC_ADDR_START      0x04900000   // 동적 메모리 할당(Heap) 영역 시작 주소 (73MB ~)

// 각 메모리 영역의 크기 (Size)
#define INST_MEM_SIZE          (USRSYS_STACK_START - INST_ADDR_START)      // 명령어 영역 크기 (1MB)
#define USRSYS_STACK_SIZE      (SVC_STACK_START - USRSYS_STACK_START)      // USR/SYS 스택 크기 (2MB)
#define SVC_STACK_SIZE         (IRQ_STACK_START - SVC_STACK_START)         // SVC 스택 크기 (1MB)
#define IRQ_STACK_SIZE         (FIQ_STACK_START - IRQ_STACK_START)         // IRQ 스택 크기 (1MB)
#define FIQ_STACK_SIZE         (ABT_STACK_START - FIQ_STACK_START)         // FIQ 스택 크기 (1MB)
#define ABT_STACK_SIZE         (UND_STACK_START - ABT_STACK_START)         // ABT 스택 크기 (1MB)
#define UND_STACK_SIZE         (TASK_STACK_START - UND_STACK_START)        // UND 스택 크기 (1MB)
#define TASK_STACK_SIZE        (GLOBAL_ADDR_START - TASK_STACK_START)      // 전체 태스크 스택 영역 크기 (64MB)
#define DALLOC_MEM_SIZE        (55 * 1024 * 1024)                          // 동적 할당(Heap) 영역 크기 (55MB)

// 각 스택의 최상단 초기 SP 값 (Stack Top)
// ARM 스택은 높은 주소에서 낮은 주소로 자라므로(Full Descending)
// 영역의 끝에서 4바이트 뺀 주소를 초기 SP로 설정
#define USRSYS_STACK_TOP       (USRSYS_STACK_START + USRSYS_STACK_SIZE - 4) // USR/SYS 모드 초기 SP 주소 (0x002FFFFC)
#define SVC_STACK_TOP          (SVC_STACK_START + SVC_STACK_SIZE - 4)       // SVC 모드 초기 SP 주소 (0x003FFFFC)
```

include/ARMv7AR.h :
```c
// ARMv7-A CPSR 정의
#define ARM_MODE_BIT_USR 0x10   // User 모드 (0b10000) : 유일한 비특권 모드
#define ARM_MODE_BIT_FIQ 0x11   // FIQ 모드 (0b10001)
#define ARM_MODE_BIT_IRQ 0x12   // IRQ 모드 (0b10010)
#define ARM_MODE_BIT_SVC 0x13   // Supervisor 모드 (0b10011)
#define ARM_MODE_BIT_ABT 0x17   // Abort 모드 (0b10111)
#define ARM_MODE_BIT_UND 0x1B   // Undefined 모드 (0b11011)
#define ARM_MODE_BIT_SYS 0x1F   // System 모드 (0b11111)
#define ARM_MODE_BIT_MON 0x16   // Monitor 모드 (0b10110)
```


|       | MemoryMap.h                                   | ARMv7AR.h                         |
| ----- | --------------------------------------------- | --------------------------------- |
| 의미    | RAM 메모리 번지 주소 및 크기<br>모드별로 배정된 메모리 크기와 주소를 설정 | CPU 동작 모드 번호<br>동작 모드의 종류와 코드를 설정 |
| 위치    | CPU 내부의 SP 레지스터 등                             | CPU 내부의 `CPSR` 레지스터 하위 5비트        |
| 작성 주체 | OS 개발자가 설계하고 변경 가능                            | ARM 아키텍처 설계자가 하드웨어로 고정            |
| 담당    | 해당 모드일 때 데이터를 어느 메모리 번지에 쌓을 것인가?              | 지금 CPU를 어떤 모드로 전환할 것인가?           |

이제 헤더 파일을 어셈블리어 코드에 포함시켜야한다.

boot/Entry.S : 
```armasm
#include "ARMv7AR.h"
#include "MemoryMap.h"

.text
        .code 32

        .global vector_start
        .global vector_end

        vector_start:
                LDR PC, reset_handler_addr
                LDR PC, undef_handler_addr
                LDR PC, svc_handler_addr
                LDR PC, pftch_abt_handler_addr
                LDR PC, data_abt_handler_addr
                B       .
                LDR PC, irq_handler_addr
                LDR PC, fiq_handler_addr

                reset_handler_addr:     .word reset_handler
                undef_handler_addr:     .word dummy_handler
                svc_handler_addr:       .word dummy_handler
                pftch_abt_handler_addr: .word dummy_handler
                data_abt_handler_addr:  .word dummy_handler
                irq_handler_addr:       .word dummy_handler
                fiq_handler_addr:       .word dummy_handler
        verctor_end:

        reset_handler:
                MRS r0, cpsr
                BIC r1, r0, #0x1F
                ORR r1, r1, #ARM_MODE_BIT_SVC
                MSR cpsr, r1
                LDR sp, =SVC_STACK_TOP
                
                MRS r0, cpsr
                BIC r1, r0, #0x1F
                ORR r1, r1, #ARM_MODE_BIT_IRQ
                MSR cpsr, r1
                LDR sp, =IRQ_STACK_TOP

                MRS r0, cpsr
                BIC r1, r0, #0x1F
                ORR r1, r1, #ARM_MODE_BIT_FIQ
                MSR cpsr, r1
                LDR sp, =FIQ_STACK_TOP

                MRS r0, cpsr
                BIC r1, r0, #0x1F
                ORR r1, r1, #ARM_MODE_BIT_ABT
                MSR cpsr, r1
                LDR sp, =ABT_STACK_TOP

                MRS r0, cpsr
                BIC r1, r0, #0x1F
                ORR r1, r1, #ARM_MODE_BIT_UND
                MSR cpsr, r1
                LDR sp, =UND_STACK_TOP

                MRS r0, cpsr
                BIC r1, r0, #0x1F
                ORR r1, r1, #ARM_MODE_BIT_SYS
                MSR cpsr, r1
                LDR sp, =USRSYS_STACK_TOP


        dummy_handler:
                B       .
.end
```

결국 같은 코드를 값만 바꿔서 수행하는 코드이다.
```armasm
        reset_handler:
                MRS r0, cpsr
                BIC r1, r0, #0x1F
                ORR r1, r1, #동작 모드
                MSR cpsr, r1
                # 스택 꼭대기 메모리 주소 = 스택의 시작 주소 + 스택의 크기 - 4(일종의 padding)
                LDR sp, =스택 꼭대기 메모리 주소
```

동작 모드 하나의 스택을 설정하는 과정 :
```mermaid
flowchart TD
    A["현재 CPSR 값 읽기"] --> B["모드 비트<br/>(하위 5비트) 지우기"]
    B --> C["새 동작 모드 번호 넣기"]
    C --> D["CPSR에 반영<br/>(모드 전환, SP도 해당 모드 것으로 교체)"]
    D --> E["SP에 스택 꼭대기 주소 저장"]
    E -->|"다음 모드"| A
    E -->|"모든 모드 완료"| F["main() 진입"]
```

어셈블리어 해석을 하자면,

| 코드                   | 구조                                     | 의미                                         | 사용                                                                                                          |
| -------------------- | -------------------------------------- | ------------------------------------------ | ----------------------------------------------------------------------------------------------------------- |
| `MRS r0, cpsr`       | MRS <목적지(일반 레지스터)>, <출발지(상태 레지스터)>     | 상태(특수) 레지스터의 값을 일반 레지스터로 복사                |                                                                                                             |
| `BIC r1, r0, #0x1F`  | BIC <목적지 레지스터>, <원본 레지스터>, <지울 비트 마스크> | 특정 위치의 비트만 골라서 0으로 지우기 (A & ~B 연산)         | `#0x1F`는 `0001 1111` 하위 5비트를 의미<br>CPSR의 하위 5비트(M[4:0])를 0으로 초기화                                            |
| `ORR r1, r1, #동작 모드` | ORR <목적지 레지스터>, <원본 레지스터>, <합칠 값>      | 논리합(OR) 연산으로 특정 비트 자리에 1 채워 넣기 (A \| B 연산) | BIC로 초기화한 하위 5비트에 새로운 값 저장                                                                                  |
| `MSR cpsr, r1`       | MSR <목적지(상태 레지스터)>, <출발지(일반 레지스터)>     | 일반 레지스터의 값을 상태(특수) 레지스터로 복사                | CPSR에 값이 반영되는 순간 CPU의 동작 모드가 실제로 전환<br>SP 레지스터도 해당 모드의 전용 레지스터로 자동 교체                                       |
| `LDR sp, =스택 주소`     | LDR <목적지 레지스터>, =<32비트 상수 또는 주소>       | 메모리 주소나 32비트 큰 상수 값을 레지스터에 적재              | MOV 명령어는 한 번에 32비트 주소를 담을 수 없음 ->  의사 명령어(LDR rd, =값)를 사용<br>전환된 모드의 전용 `SP` 레지스터에 해당 모드의 스택 꼭대기 메모리 주소를 연결 |
- 상태(특수) 레지스터 :
	- `CPSR` (Current Program Status Register) : 현재 CPU 상태 레지스터
	- `SPSR` (Saved Program Status Register) : 익셉션이 발생하기 직전의 `CPSR`이 백업된 레지스터
	- 다른 모드의 뱅크드 레지스터(Banked Registers)
- 의사 명령어(Pseudo-instruction) :
	- CPU가 직접 실행할 수 있는 진짜 기계어 명령어는 아님
	- 어셈블러(Assembler)가 제공해 주는 편의용 명령어
	- 어셈블러가 코드를 기계어로 번역할 때, 이 의사 명령어를 진짜 명령어 1개(또는 여러 개)로 바꿈

### 빌드

- `CC = arm-none-eabi-gcc` 변수 추가
    - `.S` 어셈블리 파일 내부의 `#include`, `#define` 같은 C 전처리기 매크로를 해석하고, 향후 추가될 `.c` 소스 코드를 컴파일하기 위해 크로스 컴파일러 변수를 도입한다.
- `INC_DIRS = -I include` 변수 추가
    - 헤더 파일(`.h`)이 위치한 `include` 디렉터리를 컴파일러가 찾을 수 있도록 `-I` 플래그를 포함한 경로 변수를 추가한다.
- `build/%.o: boot/%.S` 규칙의 컴파일러 및 옵션 변경
    - 기존 순수 어셈블러(`$(AS)`) 대신 `$(CC)`를 호출하도록 변경한다.
    - 헤더 경로 변수(`$(INC_DIRS)`)를 추가한다.
    - 링크 없이 오브젝트 파일만 생성하는 `-c` 옵션을 명령줄에 추가한다.

Makefile :
```Makefile
ARCH = armv7-a
MCPU = cortex-a8

# C 전처리기(#include, #define) 및 추후 C 코드 컴파일을 위해 gcc 도입
CC = arm-none-eabi-gcc                                                  
AS = arm-none-eabi-as
LD = arm-none-eabi-ld
OC = arm-none-eabi-objcopy

LINKER_SCRIPT = ./nyos.ld

ASM_SRCS = $(wildcard boot/*.S)
ASM_OBJS = $(patsubst boot/%.S, build/%.o, $(ASM_SRCS))

# #include로 불러올 헤더 파일(.h) 경로 지정
INC_DIRS = -I include

nyos = build/nyos.axf
nyos_bin = build/nyos.bin

.PHONY: all clean run debug gdb

all: $(nyos)

clean:
	@rm -fr build

run: $(nyos)
	qemu-system-arm -M realview-pb-a8 -kernel $(nyos)

debug: $(nyos)
	qemu-system-arm -M realview-pb-a8 -kernel $(nyos) -S -gdb tcp::1234,ipv4

gdb:
	arm-none-eabi-gdb

# 기존에 있던 '-nostdlib' 옵션 제거
$(nyos): $(ASM_OBJS) $(LINKER_SCRIPT)
	$(LD) -n -T $(LINKER_SCRIPT) -o $(nyos) $(ASM_OBJS)
	$(OC) -O binary $(nyos) $(nyos_bin)

# $(AS) 대신 $(CC)로 빌드하며, 헤더 경로(INC_DIRS)와 컴파일 전용(-c) 옵션 추가
build/%.o: boot/%.S
	mkdir -p $(shell dirname $@)
	$(CC) -march=$(ARCH) -mcpu=$(MCPU) $(INC_DIRS) -c -g -o $@ $<
```


### 스택 확인하기

terminal :

```shell-session
$ (gdb) s
30			MRS r0, cpsr
$ (gdb) s
31			BIC r1, r0, #0x1F
$ (gdb) s
32			ORR r1, r1, #ARM_MODE_BIT_SVC
$ (gdb) s
33			MSR cpsr, r1
$ (gdb) s
34			LDR sp, =SVC_STACK_TOP
$ (gdb) s
verctor_end () at boot/Entry.S:36
36			MRS r0, cpsr
$ (gdb) i r
r0             0x400001d3          1073742291
r1             0x400001d3          1073742291
r2 ~ r12       0x0                 0
sp             0x3ffffc            0x3ffffc
pc             0x50                0x50 <verctor_end+20>
cpsr           0x400001d3          1073742291
...


```

terminal :

```shell-session
$ (gdb) i r                                     #IRQ
r0             0x400001d3          1073742291
r1             0x400001d2          1073742290
r2 ~ r12       0x0                 0
sp             0x4ffffc            0x4ffffc
pc             0x64                0x64 <verctor_end+40>
cpsr           0x400001d2          1073742290
..

$ (gdb) i r                                     #FIO
r0             0x400001d2          1073742290
r1             0x400001d1          1073742289
r2 ~ r12       0x0                 0
sp             0x5ffffc            0x5ffffc
pc             0x78                0x78 <verctor_end+60>
cpsr           0x400001d1          1073742289
..

$ (gdb) i r                                     #ABT
r0             0x400001d1          1073742289
r1             0x400001d7          1073742295
r2 ~ r12       0x0                 0
sp             0x6ffffc            0x6ffffc
pc             0x8c                0x8c <verctor_end+80>
cpsr           0x400001d7          1073742295
..

$ (gdb) i r                                     #UND
r0             0x400001d7          1073742295
r1             0x400001db          1073742299
r2 ~ r12       0x0                 0
sp             0x7ffffc            0x7ffffc
pc             0xa0                0xa0 <verctor_end+100>
cpsr           0x400001db          1073742299
..

$ (gdb) i r                                     #SYS
r0             0x400001db          1073742299
r1             0x400001df          1073742303
r2 ~ r12       0x0                 0
sp             0x2ffffc            0x2ffffc
pc             0xb4                0xb4 <dummy_handler>
cpsr           0x400001df          1073742303
..

```

## 메인으로 진입
C언어와 달리 반드시 시작함수의 이름이 `main()` 일 필요는 없다.

Entry.S에 모든 설정을 완료하고, `main()`으로 `JUMP`하는 코드를 추가한다.

boot/Entry.S :
```arm
...
                BIC r1, r0, #0x1F
                ORR r1, r1, #ARM_MODE_BIT_SYS
                MSR cpsr, r1
                LDR sp, =USRSYS_STACK_TOP

                BL main          # 복귀 주소를 LR에 백업한 뒤 main 함수로 점프 (함수 호출)

        dummy_handler:
                B       .
.end

```

이때, 주소가 아닌 함수 이름(`main()`)만으로 이동 가능한 이유 :
- 심볼(Symbol) 기반 처리 : 컴파일러/어셈블러는 함수 이름을 고유한 식별자(심볼)로 취급하여 오브젝트 파일(.o)에 기록한다.
- 파일의 위치 :  `BL`로 `JUMP`하기 위해선 대상 레이블이 같은 파일에 있어야한다. 다른 파일에 있다면 링커가 링킹할 수 있도록 레이블을 `.global`로 선언해야한다.

함수 이름 처리 과정 :
- 어셈블 단계 : `Entry.S`를 어셈블할 때는 `main()`의 실제 주소를 모르므로 '외부에서 정의된 심볼(Undefined Symbol)'로 표시하고 점프 주소 자리는 일단 비워둔다.
- 링킹(Linking) : `arm-none-eabi-ld`(링커)가 모든 오브젝트 파일(`Entry.o`, `main.o` 등)을 하나로 합치면서 main 함수가 배치된 실제 메모리 주소를 찾아낸다.
- 기계어 코드 패치(Relocation) : 링커가 아까 비워두었던 `BL main` 명령어의 점프 오프셋(상대 주소) 자리에 실제 main 함수의 주소를 계산해 최종적으로 채워 넣는다.

```mermaid
flowchart LR
    A["Entry.S"] -->|어셈블| B["Entry.os<br/>(main 주소 비어 있음)"]
    C["Main.c"] -->|컴파일| D["Main.o<br/>(main 함수 정의)"]
    B --> E["링킹<br/>(main 실제 주소 찾기)"]
    D --> E
    E --> F["재배치<br/>(비워 둔 자리에 주소 채우기)"]
    F --> G["nyos.axf"]
```


boot/main.c :
```c
#include "stdint.h"

void main(void){
        uint32_t* dummyAddr = (uint32_t*)(1024*1024*100);
        *dummyAddr = sizeof(long);
}
```


`Makefile` 파일을 수정하여헤더 파일 뿐만 아니라 C언어 소스 파일을 컴파일할 수 있도록 해야한다.
```Makefile
ARCH = armv7-a
MCPU = cortex-a8

CC = arm-none-eabi-gcc
AS = arm-none-eabi-as
LD = arm-none-eabi-ld
OC = arm-none-eabi-objcopy

LINKER_SCRIPT = ./nyos.ld
# 메모리 배치 결과를 기록할 맵 파일 경로 지정
MAP_FILE = build/nyos.map

ASM_SRCS = $(wildcard boot/*.S)
# 어셈블리 오브젝트 확장자를 .o -> .os로 변경
ASM_OBJS = $(patsubst boot/%.S, build/%.os, $(ASM_SRCS))

# C 소스 파일(.c) 수집 및 C 오브젝트(.o) 경로 변수 생성
C_SRCS = $(wildcard boot/*.c)
C_OBJS = $(patsubst boot/%.c, build/%.o, $(C_SRCS))

INC_DIRS = -I include

nyos = build/nyos.axf
nyos_bin = build/nyos.bin

.PHONY: all clean run debug gdb

all: $(nyos)

clean:
	@rm -fr build

run: $(nyos)
	qemu-system-arm -M realview-pb-a8 -kernel $(nyos)

debug: $(nyos)
	qemu-system-arm -M realview-pb-a8 -kernel $(nyos) -S -gdb tcp::1234,ipv4

gdb:
	arm-none-eabi-gdb

# 최종 실행 파일 생성 시 의존성 목록에 $(C_OBJS) 통합
$(nyos): $(ASM_OBJS) $(C_OBJS) $(LINKER_SCRIPT)
	# 링커 입력에 $(C_OBJS) 추가, 맵 파일 생성 플래그 추가
	$(LD) -n -T $(LINKER_SCRIPT) -o $(nyos) $(ASM_OBJS) $(C_OBJS) -Map=$(MAP_FILE)
	$(OC) -O binary $(nyos) $(nyos_bin)

# 어셈블리 빌드 타겟 확장자를 .o -> .os로 변경
build/%.os: $(ASM_SRCS)
	mkdir -p $(shell dirname $@)
	$(CC) -march=$(ARCH) -mcpu=$(MCPU) $(INC_DIRS) -c -g -o $@ $<

# C 소스 파일을 개별 .o 파일로 컴파일(-c)하는 규칙 추가
build/%.o: $(C_SRCS)
	mkdir -p $(shell dirname $@)
	$(CC) -march=$(ARCH) -mcpu=$(MCPU) $(INC_DIRS) -c -g -o $@ $<
```

<br><br>
```Makefile
ASM_OBJS = $(patsubst boot/%.S, build/%.os, $(ASM_SRCS)) build/%.os: $(ASM_SRCS)
```
1. 어셈블리 오브젝트 확장자 변경 (`build/%.o` $\rightarrow$ `build/%.os`)
	`ASM_OBJS`의 치환 규칙과 어셈블리 빌드 타겟 확장자를 `.o`에서 `.os`로 변경한다.
    - 이유 : 오브젝트 파일(Object File) 이름 충돌 방지
	    - C 파일(`main.c`)과 어셈블리 파일(`main.S`)의 이름이 같을 경우, 둘 다 `.o`로 컴파일되면 같은 경로(`build/main.o`)에서 파일이 덮어씌우는 것을 방지하기 위함이다.

```Makefile
C_SRCS = $(wildcard boot/*.c)
C_OBJS = $(patsubst boot/%.c, build/%.o, $(C_SRCS))

build/%.o: $(C_SRCS)
	mkdir -p $(shell dirname $@)
	$(CC) -march=$(ARCH) -mcpu=$(MCPU) $(INC_DIRS) -c -g -o $@ $<
```
2. C 소스 파일 수집 및 개별 컴파일 규칙 추가 (`C_SRCS`, `C_OBJS`, `build/%.o`)
	`boot/*.c` 경로의 C 파일들을 찾아 `build/%.o`로 각각 컴파일(`-c`)하는 규칙을 추가한다. 
    - 분리 컴파일(Separate Compilation) : 
	    - 어셈블리(`.S`)와 C(`.c`) 소스를 각각 독립된 오브젝트 파일(`.os`, `.o`)로 먼저 번역해 둔다.
    - 외부 심볼(Undefined Symbol) :
	    - `BL main`처럼 다른 파일에 있는 함수를 호출할 때, 컴파일(`-c`) 단계에서는 에러를 내지 않고 호출 주소를 빈칸(심볼)으로 남겨둔 채 오브젝트 파일을 생성한다.

```Makefile
$(nyos): $(ASM_OBJS) $(C_OBJS) $(LINKER_SCRIPT)
	$(LD) -n -T $(LINKER_SCRIPT) -o $(nyos) $(ASM_OBJS) $(C_OBJS) -Map=$(MAP_FILE)
```
3.  링킹 단계에 C 오브젝트 통합 (`$(nyos): $(ASM_OBJS) $(C_OBJS) ...`)
	최종 실행 파일(`nyos.axf`)을 만드는 링커(`$(LD)`) 입력에 `$(C_OBJS)`를 추가한다.
    - 링킹(Linking)과 심볼 해석(Symbol Resolution) :
	    - 링커가 어셈블리 오브젝트(`Entry.os`)와 C 오브젝트(`main.o`)를 하나로 합친다.
	    - `main` 함수의 실제 메모리 주소를 `main.o`에서 찾아 연결해준다.
    - 재배치(Relocation) : 
	    - 링커 스크립트(`nyos.ld`)의 배치 규칙에 따라 각 코드와 데이터의 최종 메모리 번지를 확정한다.
	    - 비워두었던 점프 주소 자리에 실제 주소를 채운다.

```Makefile
MAP_FILE = build/nyos.map
$(LD) -n -T $(LINKER_SCRIPT) -o $(nyos) $(ASM_OBJS) $(C_OBJS) -Map=$(MAP_FILE)
```
4. 링커 맵 파일 생성 옵션 추가 (`MAP_FILE`, `-Map=$(MAP_FILE)`)
	`MAP_FILE = build/nyos.map` 변수를 정의하고 링커 명령줄에 `-Map=$(MAP_FILE)` 플래그를 추가한다.
    - 맵 파일(Map File) :
	    - 링커가 모든 함수(심볼)와 메모리 섹션(`.text`, `.data`, `.bss`)을 최종 메모리 몇 번지에 얼마만큼의 크기로 배치했는지 기록한 것.


terminal :
```shell-session
$ make clean && make all
mkdir -p build
arm-none-eabi-gcc -march=armv7-a -mcpu=cortex-a8 -I include -c -g -o build/Entry.os boot/Entry.S	
mkdir -p build
arm-none-eabi-gcc -march=armv7-a -mcpu=cortex-a8 -I include -c -g -o build/Main.o boot/Main.c
arm-none-eabi-ld -n -T ./nyos.ld -o build/nyos.axf  build/Entry.os  build/Main.o -Map=build/nyos.map 
arm-none-eabi-objcopy -O binary build/nyos.axf build/nyos.bin

..
$ (gdb) c
Continuing.
^C                               # 일시정지
0x000000b8 in ?? ()              # 현재 CPU의 프로그램 카운터(PC)가 멈춰 있는 메모리 주소

# 메모리 검사 : 0x6400000 번지부터 8개의 데이터를 4바이트 단위(w: word) 16진수(x: hex)로 출력
$ (gdb) x/8wx 0x6400000
0x6400000:	0x00000004	0x00000000	0x00000000	0x00000000
0x6400010:	0x00000000	0x00000000	0x00000000	0x00000000

# Main.c에서 메모리에 4를 쓴 결과
# 0x6400000번지에 0x00000004 값이 정상적으로 기록되어 있음
```

