# 3장. 일단 시작하기

- [ch03의 코드](https://github.com/na495/nyos/tree/ch03)

## Keyword

1. 리셋 벡터 : 전원이 켜지면 CPU가 가장 먼저 실행하는 메모리 주소 (`0x00000000`)
2. 링커 스크립트 (`nyos.ld`) : 오브젝트 파일의 각 섹션을 메모리 어디에 배치할지 정하는 설정 파일
3. Makefile : 빌드 명령을 자동화하는 스크립트
   - `make`, `make run`, `make debug`, `make gdb`
4. 데이터시트 : 하드웨어 레지스터의 주소와 의미가 적힌 공식 문서

빌드 흐름 :
```mermaid
flowchart LR
    A["Entry.S<br/>(어셈블리 소스)"] -->|arm-none-eabi-as| B["Entry.o<br/>(오브젝트)"]
    B -->|"arm-none-eabi-ld<br/>+ nyos.ld"| C["nyos.axf<br/>(ELF 실행 파일)"]
    C -->|arm-none-eabi-objcopy| D["nyos.bin<br/>(순수 바이너리)"]
    C -->|"-kernel"| E["QEMU<br/>realview-pb-a8"]
```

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

## 리셋 벡터 (Entry.S)

ARM 코어는 전원이 켜지면 메모리 주소 `0x00000000`에서 32bits 명령어를 읽어 실행한다.

- 이 위치에 부팅 코드가 있어야 펌웨어가 동작함
- 이후 리셋벡터 내에 익셉션 벡터 테이블(리셋, 인터럽트 같은 예외 상황별 진입점을 모음)을 구성함

boot/Entry.S :

```armasm
.text                           @ 이후 코드를 실행 코드 섹션(.text)에 배치
	.code 32                    @ 32비트 ARM 명령어로 어셈블
	.global vector_start        @ 심볼 공개 → 링커가 참조 가능
	.global vector_end

	vector_start:               @ 코드 시작 레이블 → 링커가 0번지에 배치
		LDR R0, =0x10000000     @ R0에 SYS_ID 레지스터 주소 저장
		LDR R1, [R0]            @ R0이 가리키는 주소의 값을 읽어 R1에 저장
	vector_end:
		.space 1024, 0          @ 1024바이트를 0으로 채움
.end                            @ 소스 파일의 끝
```

terminal :
```shell-session
$ arm-none-eabi-as -march=armv7-a -mcpu=cortex-a8 -o Entry.o ./Entry.S   # 어셈블 : .S → .o
$ arm-none-eabi-objcopy -O binary Entry.o Entry.bin                      # 순수 바이너리 추출: .o → .bin
$ hexdump Entry.bin                                                      # 바이너리를 16진수로 출력해 기계어 확인
0000000 0201 e3a0 1000 e590 0000 0000 0000 0000
0000010 0000 0000 0000 0000 0000 0000 0000 0000
*
0000400 0000 0000 0000 0000                    
0000408
```
![|500](image/03-1.png ':size=60%')

## 실행 파일 만들기 (nyos.ld)

`.o`는 아직 메모리 어디에 놓일지 정해지지 않았다.
그래서 링커 스크립트로 배치를 지정해 ELF 실행 파일을 만든다.

nyos.ld :

```armasm
ENTRY(vector_start)             /* 실행 시작 심볼 지정 */
SECTIONS
{
	. = 0x0;                    /* 배치 시작 주소를 0번지로 설정 (리셋 벡터) */
	.text :                     /* 코드 섹션 */
	{
		*(vector_start)         /* vector_start를 맨 앞에 배치 */
		*(.text .rodata)        /* 나머지 코드, 읽기 전용 데이터 */
	}
	.data :                     /* 초기값 있는 전역 변수 */
	{
		*(.data)
	}
	.bss :                      /* 초기값 없는 전역 변수 */
	{
		*(.bss)
	}
}
```


1. 링크 : `.o` → `.axf` (ELF)

terminal :
```shell-session
$ arm-none-eabi-ld -n -T ./nyos.ld -nostdlib -o nyos.axf boot/Entry.o
```
	- `-n` : 섹션 정렬 패딩 최소화
	- `-T` : 링커 스크립트 지정
	- `-nostdlib` : 표준 라이브러리 제외 (베어메탈)
<br><br>
2. 역어셈블 : `vector_start`가 `0x00000000`에 있는지 확인

terminal :
   ```shell-session
   $ arm-none-eabi-objdump -D nyos.axf                                  
   # -D : 코드뿐만 아니라 파일 안의 '모든 섹션(메타데이터 포함)'을 강제로 어셈블리어로 번역 | -d : 코드만 어셈블리어로 번역
   nyos.axf:     file format elf32-littlearm

   # text 섹션
   Disassembly of section .text:                                        

   # [주소 0번지] | [기계어: 0xe1a00001] | [어셈블리: mov r0, r1]
   00000000 <vector_start>:
      0:	e1a00001 	mov	r0, r1

   00000004 <verctor_end>:
   	...

   # ARM.attributes 섹션 (메타데이터 섹션)
   Disassembly of section .ARM.attributes: 

   00000000 <.ARM.attributes>:
      0:	00002841 	andeq	r2, r0, r1, asr #16
      4:	61656100 	cmnvs	r5, r0, lsl #2
      8:	01006962 	tsteq	r0, r2, ror #18
      c:	0000001e 	andeq	r0, r0, lr, lsl r0
     10:	726f4305 	rsbvc	r4, pc, #335544320	@ 0x14000000
     14:	2d786574 	ldclcs	5, cr6, [r8, #-464]!	@ 0xfffffe30
     18:	06003841 	streq	r3, [r0], -r1, asr #16
     1c:	0841070a 	stmdaeq	r1, {r1, r3, r8, r9, sl}^
     20:	0a020901 	beq	8242c <verctor_end+0x82428>
     24:	44010c03 	strmi	r0, [r1], #-3075	@ 0xfffff3fd
     28:	Address 0x28 is out of bounds.
   ```

## 빌드 자동화 (Makefile)

어셈블 → 링크 → 바이너리 추출 → 실행 과정을 매번 입력하지 않도록 Makefile로 묶는다.

Makefile :

```Makefiles
# 타깃 아키텍처, CPU
ARCH = armv7-a
MCPU = cortex-a8

# 크로스 툴체인
AS = arm-none-eabi-as
LD = arm-none-eabi-ld
OC = arm-none-eabi-objcopy

LINKER_SCRIPT = ./nyos.ld
ASM_SRCS = $(wildcard boot/*.S)                          # boot/ 안의 모든 .S 목록
ASM_OBJS = $(patsubst boot/%.S, build/%.o, $(ASM_SRCS))  # boot/xxx.S → build/xxx.o

nyos = build/nyos.axf
nyos_bin = build/nyos.bin

.PHONY: all clean run debug gdb     # 파일이 아닌 명령 이름 → 항상 실행

all: $(nyos)                        # make 기본 타깃

clean:
	@rm -fr build                   # @ : 명령어 자체는 출력하지 않음

run: $(nyos)                        # QEMU 바로 실행
	qemu-system-arm -M realview-pb-a8 -kernel $(nyos)

debug: $(nyos)                      # CPU 정지 + GDB 대기 상태로 실행
	qemu-system-arm -M realview-pb-a8 -kernel $(nyos) -S -gdb tcp::1234,ipv4

gdb:                                # GDB 실행
	arm-none-eabi-gdb

$(nyos): $(ASM_OBJS) $(LINKER_SCRIPT)   # .o나 링커 스크립트가 바뀌면 다시 링크
	$(LD) -n -T $(LINKER_SCRIPT) -nostdlib -o $(nyos) $(ASM_OBJS)
	$(OC) -O binary $(nyos) $(nyos_bin)

build/%.o: boot/%.S                 # .S 하나 → .o 하나로 어셈블
	mkdir -p $(shell dirname $@)    # 출력 폴더가 없으면 생성
	$(AS) -march=$(ARCH) -mcpu=$(MCPU) -g -o $@ $<
	# $@ : 타깃 파일 (build/Entry.o)
	# $< : 첫 번째 의존 파일 (boot/Entry.S)
	# -g : 디버깅 심볼(원래 소스코드 연결) 포함
```

## QEM에서 실행하기

```shell-session
$ qemu-system-arm -M realview-pb-a8 -kernel nyos.axf -S -gdb tcp::1234,ipv4
$ arm-none-eabi-gdb
$ (gdb) target remote:1234
$ (gdb) x/4x 0
0x0: 0xe1a00001 0x00000000 0x00000000 0x00000000            # 주소 | mov r0, r1 | 빈 공간 | 빈 공간 | 빈 공간
```


## 데이터시트 분석
펌웨어에서 하드웨어를 다루는 것은 레지스터 주소에 값을 읽고 쓰는 과정이므로 레지스터에 대한 이해가 필요하다.

![SYS_ID 레지스터|500](image/03-2.png ':size=60%')
- RealView PB-A8 SYS_ID 레지스터(`0x10000000`) : 보드 종류, 버전 등 식별 정보
- 부팅 코드에서 이 주소의 값을 읽어 범용 레지스터에 저장

| 비트      | 접근권한      | 이름    | 기본값   | 설명                                                 |
| ------- | --------- | ----- | ----- | -------------------------------------------------- |
| [31:28] | Read-only | REV   | -     | 보드 리비전\n(`0x0`: Rev A, `0x1`: Rev B, `0x2`: Rev C) |
| [27:16] | Read-only | HBI   | 0x178 | HBI 보드 번호 (`0178`)                                 |
| [15:12] | Read-only | BUILD | -     | 보드 빌드 변형 (`0xF`: 모든 빌드)                            |
| [11:8]  | Read-only | ARCH  | 0x5   | 버스 아키텍처 (`0x4`: AHB, `0x5`: AXI)                   |
| [7:0]   | Read-only | FPGA  | -     | FPGA 빌드 번호                                         |

terminal :
```shell-session
$ make
$ make debug
$ make gdb
$ (gdb) target remote:1234          # QEMU 디버깅 소켓과 연결
$ (gdb) file build/nyos.axf         # 디버깅 정보(심볼)가 담긴 nyos.axf를 file 명령으로 읽음
$ (gdb) list                        # 현재 실행 위치(0x0)의 원본 어셈블리 코드가 정상 출력되는지 확인
	.text
		.code 32
	
		.global vector_start        # 부팅 시작 지점 라벨을 외부에서 참조 가능하게 공개(global)
		.global vector_end
	
		vector_start:               # 메모리 0x0번지
			LDR R0, =0x10000000     # R0에 SYS_ID 레지스터 주소(0x10000000) 저장
			LDR R1, [R0]            # R0가 가리키는 주소(0x10000000)에서 보드 ID 값을 읽어 R1에 저장
```

terminal :

```shell-session
$ (gdb) info register                                     # 첫 번째 명령어(LDR R0, =0x10000000) 실행 전 레지스터 상태 확인
r0             0x0                 0          
r1             0x0                 0
r2 ~ r12       0x0                 0                      # 레지스터 초기 상태 0
sp             0x0                 0x0 <vector_start>     # 스택 포인터(R13): 아직 스택 설정 전이라 0x0
lr             0x0                 0                      # 링크 레지스터(R14): 복귀 주소 저장용
pc             0x0                 0x0 <vector_start>     # 프로그램 카운터(R15): 현재 0x0번지 명령어 실행 대기
cpsr           0x400001d3          1073742291
fpscr          0x0                 0
fpsid          0x410330c0          1090728128
fpexc          0x0                 0
MAIR0          0x0                 0
MAIR1          0x0                 0
DBGDTRTX       0x0                 0

$ (gdb) s                                                 # LDR R0, =0x10000000' 1줄을 실행 후 멈춤
vector_start () at boot/Entry.S:9                         # 현재 위치가 Entry.S 파일의 9번째 줄로 이동함
9			LDR R1, [R0]                                  # 다음에 실행할 대기 중인 명령어

$ (gdb) i r                                               # info register와 동일
r0             0x10000000          268435456              # R0에 SYS_ID 레지스터 주소(0x10000000)가 저장
r1             0x0                 0                      # 'LDR R1, [R0]' 실행 전이라 0
...
pc             0x4                 0x4 <vector_start+4>   # 다음 명령어 주소(0x4)
```

다음 명령어 실행 후에는 R0에 `0x10000000`이 저장되며, 다음 명령어를 또 실행하면 ARM 코어는 메모리 주소 `0x10000000` 에서 값을 읽어서 R1에 저장한다.

```shell-session
$ (gdb) i r
r0             0x10000000          268435456           # SYS_ID 레지스터 주소 유지
r1             0x1780500           24642816            # 0x10000000에서 읽어온 RealView PB-A8 보드 ID : 0x01780500
r2 ~ r12       0x0                 0
sp             0x0                 0x0 <vector_start>
lr             0x0                 0
pc             0x408               0x408               # 코드 끝(0x4) 이후 빈 메모리(0x00000000)를 계속 실행하며 408까지 진행
```


## Source
[RealView PB-A8 User Guide](notes/files/DUI0417D_realview_pb_a8_ug.pdf ':ignore :target=_blank')