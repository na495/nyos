ARCH = armv7-a
MCPU = cortex-a8

CC = arm-none-eabi-gcc
AS = arm-none-eabi-as
LD = arm-none-eabi-ld
OC = arm-none-eabi-objcopy

LINKER_SCRIPT = ./nyos.ld
MAP_FILE = build/nyos.map

ASM_SRCS = $(wildcard boot/*.S)
ASM_OBJS = $(patsubst boot/%.S, build/%.os, $(ASM_SRCS))

C_SRCS = $(wildcard boot/*.c)
C_OBJS = $(patsubst boot/%.c, build/%.o, $(C_SRCS))

INC_DIRS = -I include

nyos = build/nyos.axf
nyos_bin = build/nyos.bin

.PHONY: all clean run debug gdb sidebar docs

all: $(nyos)

clean:
	@rm -fr build

run: $(nyos)
	qemu-system-arm -M realview-pb-a8 -kernel $(nyos)

debug: $(nyos)
	qemu-system-arm -M realview-pb-a8 -kernel $(nyos) -S -gdb tcp::1234,ipv4

gdb:
	arm-none-eabi-gdb

$(nyos): $(ASM_OBJS) $(C_OBJS) $(LINKER_SCRIPT)
	$(LD) -n -T $(LINKER_SCRIPT) -o $(nyos) $(ASM_OBJS) $(C_OBJS) -Map=$(MAP_FILE) 
	$(OC) -O binary $(nyos) $(nyos_bin)

build/%.os: $(ASM_SRCS)
	mkdir -p $(shell dirname $@)
	$(CC) -march=$(ARCH) -mcpu=$(MCPU) $(INC_DIRS) -c -g -o $@ $<	

build/%.o: $(C_SRCS)
	mkdir -p $(shell dirname $@)
	$(CC) -march=$(ARCH) -mcpu=$(MCPU) $(INC_DIRS) -c -g -o $@ $<
 
sidebar:
	python3 scripts/sidebar.py

docs: sidebar
	@echo ""
	@echo "  http://localhost:3000  "
	@echo ""
	@cd docs && python3 -m http.server 3000
