################################################################################
# Automatically-generated file. Do not edit!
################################################################################

-include ../makefile.init

RM := rm -rf
CC := gcc
PREFIX := riscv-none-elf-
ARCH := rv32ima_zicsr

# All of the sources participating in the build are defined here
-include sources.mk
-include src/bsp/hbird-e200/stubs/subdir.mk
-include src/bsp/hbird-e200/env/subdir.mk
-include src/bsp/hbird-e200/drivers/plic/subdir.mk
-include src/bsp/hbird-e200/drivers/hclkgen/subdir.mk
-include src/subdir.mk
-include subdir.mk
-include objects.mk

PYTHON ?= python3
HEX_SCRIPT := ../../../tools/makehex64/makehex64.py
.DELETE_ON_ERROR:

ifneq ($(MAKECMDGOALS),clean)
ifneq ($(strip $(ASM_DEPS)),)
-include $(ASM_DEPS)
endif
ifneq ($(strip $(S_UPPER_DEPS)),)
-include $(S_UPPER_DEPS)
endif
ifneq ($(strip $(C_DEPS)),)
-include $(C_DEPS)
endif
endif

-include ../makefile.defs

# Add inputs and outputs from these tool invocations to the build variables 
SECONDARY_FLASH += \
lenet.bin \

SECONDARY_SIZE += \
lenet.siz \


# All Target
all: lenet.elf secondary-outputs

# 仅将两段测试输入放进固件。参考输出由仿真端独立读取。
SAMPLE_DIR := ../../../data/test_vectors/int8/sample_0000
INPUT_SCRIPT := ../../../tools/lenet_inputs.py
src/main.o: lenet_inputs.h

lenet_inputs.h: $(INPUT_SCRIPT) $(SAMPLE_DIR)/input.mem $(SAMPLE_DIR)/pool1.mem $(SAMPLE_DIR)/relu4.mem $(SAMPLE_DIR)/relu2.mem
	$(PYTHON) $(INPUT_SCRIPT) $(SAMPLE_DIR) $@

# Tool invocations
lenet.elf: ../src/bsp/hbird-e200/env/link_itcm.lds $(OBJS) $(USER_OBJS)
	@echo 'Building target: $@'
	@echo 'Invoking: GNU RISC-V Cross C Linker'
	$(PREFIX)$(CC) -march=$(ARCH) -mabi=ilp32 -mcmodel=medlow -msmall-data-limit=8 -mdiv -O2 -fmessage-length=0 -fsigned-char -ffunction-sections -fdata-sections -fno-common  -g3 -T "../src/bsp/hbird-e200/env/link_itcm.lds" -nostartfiles -Xlinker --gc-sections -Wl,-Map,"lenet.map" --specs=nano.specs -o "lenet.elf" $(OBJS) $(USER_OBJS) $(LIBS)
	@echo 'Finished building target: $@'
	@echo ' '

lenet.bin: lenet.elf
	@echo 'Invoking: GNU RISC-V Cross Create Flash Image'
	$(PREFIX)objcopy -O binary "lenet.elf"  "lenet.bin"
	@echo 'Finished building: $@'
	@echo ' '

ram.hex: lenet.bin $(HEX_SCRIPT)
	$(PYTHON) $(HEX_SCRIPT) lenet.bin --output $@
	@echo 'RAM.HEX generated.'

lenet.siz: lenet.elf
	@echo 'Invoking: GNU RISC-V Cross Print Size'
	$(PREFIX)size --format=berkeley "lenet.elf"
	@echo 'Finished building: $@'
	@echo ' '

# Other Targets
clean:
	-$(RM) lenet_inputs.h $(OBJS) $(SECONDARY_FLASH) $(SECONDARY_SIZE) $(ASM_DEPS) $(S_UPPER_DEPS) $(C_DEPS) lenet.elf
	-@echo ' '

secondary-outputs: ram.hex $(SECONDARY_FLASH) $(SECONDARY_SIZE)

.PHONY: all clean dependents

-include ../makefile.targets
