# 现代处理器设计实验七 - 扩展指令集与延迟槽 - 实验报告

> 您正在阅读的是 25 Fall RUC 现代处理器设计实验七 - 扩展指令集与延迟槽的实验报告，全文共 2850 字，预计花费 10 分钟阅读，下面是目录：
>
> - 设计与实现
> - 实验



## 设计与实现

本次实验的目标是在实验六五级流水线 CPU 的基础上，进一步扩展指令集以支持完整的 50 条 MIPS 指令，并实现分支延迟槽以及非对齐内存访问的支持。



### 1. 扩展指令集

为了支持完整的 50 条 MIPS 指令，我们对 `ControllerUnit`、`ALU` 以及流水线寄存器进行了大幅扩展。

#### 1.1 控制单元信号扩展

为了让控制信号能在 5 级流水线中稳定、清晰地传播，我们在 `PipelineDefs.vh` 中将所有控制信号打包成 `ControlSignals` 结构体，并在 `ControllerUnit.v` 里统一生成这些信号。这样做的好处是：

- **控制信号与指令“绑定”进入流水线**：ID 级解码一次后，将 `ctrl` 随同指令一起寄存到 `ID/EX`、`EX/MEM`、`MEM/WB`，避免后续级再去重复解码或使用“悬空的组合信号”。
- **便于扩展**：新增指令时只需补齐 `ControllerUnit` 的译码和少量顶层使用点，不需要到处拉散线。

下面按照“扩展点”列出本次相对实验六新增/强化的控制信号，并说明它们在流水线中的用途（信号命名与位宽均以 `PipelineDefs.vh` / `ControllerUnit.v` 为准）：

- **MDU（乘除法/HI/LO）控制**
    - `MDUEnable`：该指令是否需要访问乘除法单元（包括 `mfhi/mflo/mthi/mtlo/mult/multu/div/divu`）。
    - `MDUOp[2:0]`：指定具体操作（读 HI、读 LO、写 HI、写 LO、启动有符号乘/无符号乘/有符号除/无符号除）。其中“启动类”操作会触发多周期计算，需要配合顶层停顿逻辑（见 1.3）。

- **访存粒度与扩展控制**
    - `MemSize[1:0]`：区分 `MEM_WORD/MEM_HALF/MEM_BYTE`，用于 `lw/lh/lhu/lb/lbu/sw/sh/sb`。
    - `MemUnsigned`：仅对 load 生效，决定读出后是零扩展（`lbu/lhu`）还是符号扩展（`lb/lh`）。

- **分支/跳转细分控制**
    - `Branch` + `BranchType[2:0]`：将分支条件从单一 `beq` 扩展为 `beq/bne/blez/bgtz` 以及 REGIMM 类 `bltz/bgez`。其中 REGIMM 通过 `rt` 字段进一步区分（`rt=0` 为 `bltz`，`rt=1` 为 `bgez`）。
    - `Jump`：`j/jal` 的 J-type 绝对跳转。
    - `JumpReg`：`jr/jalr` 的寄存器间接跳转；与普通 Branch 不同的是，`jr/jalr` 的目标地址来自 `rs`，我们在 EX 级统一做跳转决议。
    - `Link`：表示该指令需要写回返回地址（`jal/jalr`）。
    - `LinkToRd`：只对 `jalr` 有意义；`jal` 固定写 `$31`，而 `jalr` 根据该信号选择写入 `rd`（否则也可兼容写 `$31`）。

- **异常与特殊指令控制**
    - `TrapOverflow`：标记需要进行有符号溢出异常的指令（`add/sub/addi`）。我们在 EX 级结合 ALU 的 overflow 结果生成 `overflow_exception`，并一路寄存到 WB 阶段用于屏蔽写回（见 1.4 与 4）。
    - `Syscall`：标记 `syscall`；本实验按仿真环境实现了常用 syscall 行为（打印整数与退出）。
    - `SignExt`：立即数扩展控制，区分符号扩展（如 `addi/slti`）与零扩展（如 `andi/ori/xori/lui`）。

此外，经典控制信号如 `RegDst/RegWrite/MemToReg/ALUSrc/MemRead/MemWrite` 仍保留，用于与新增指令协同完成写回目标选择、写回数据源选择、访存读写等。



#### 1.2 ALU 指令扩展

我们在 `ALUControlDefs.vh` 中统一了 5-bit 的 ALU 操作编码，并在 `ArithmeticLogicUnit.v` 中补齐了对应实现。与实验六相比，本次 ALU 的扩展重点是：

- **覆盖 50 条指令中所有需要“算/逻辑/移位/比较/构造立即数”的部分**，让控制单元只需给出 `ALUControl` 即可。
- **显式支持“变量移位”与 `lui`**，避免在顶层拼接特殊路径。
- **提供 `ALU_PASSB`** 作为通用“旁路/直通”运算：
    - `jr/jalr` 的跳转目标可直接用 `rs`（此时 ALU 不需要做算术）
    - 部分分支只需要比较 `rs` 的符号（如 `bgez/bltz/bgtz/blez`），也不强制依赖 ALU 做减法
    - MDU/特殊指令不需要普通 ALU 结果时也可安全占位

具体支持的 ALU 操作（与 `ALUControlDefs.vh` 一致）包括：

- **加减/位运算/比较**：`ADD`, `SUB`, `AND`, `OR`, `XOR`, `NOR`, `SLT`（有符号）, `SLTU`（无符号）
- **移位**：
    - 固定移位（使用 `shamt`）：`SLL`, `SRL`, `SRA`
    - 变量移位（使用 `A[4:0]`）：`SLLV`, `SRLV`, `SRAV`
- **立即数构造/直通**：`LUI`（`B<<16`）, `PASSB`（输出 `B`）

同时，我们在 ALU 内部实现了加减的**有符号溢出检测**，并将其作为 `Over` 输出交给 EX 级结合 `TrapOverflow` 决定是否触发异常。



#### 1.3 流水线寄存器字段扩展（与控制信号绑定）

为了让新增指令在各级都能拿到所需信息，我们在 `PipelineDefs.vh` 中显式定义了 4 级流水线寄存器结构体，并为调试与实现便利加入了若干字段：

- **IF/ID（`IF_ID_Reg_t`）**：`pc`、`instr`、`pc_plus_4`
    - `pc_plus_4` 用于 J-type 目标拼接、分支基址、以及后续 `jal/jalr` 返回地址计算。

- **ID/EX（`ID_EX_Reg_t`）**：在 IF/ID 基础上增加 `read_data1/read_data2`、`sign_ext_imm`、`rs/rt/rd/shamt` 以及 `ctrl`
    - 其中 `ctrl` 是核心：把 ID 级译码结果“锁存”进流水线，保证 EX/MEM/WB 使用的是与该条指令匹配的控制信号。
    - `shamt` 让固定移位类指令无需在 EX 级重新从 `instr` 拆字段。

- **EX/MEM（`EX_MEM_Reg_t`）**：增加 `alu_result`、`write_data`、`write_reg`、`overflow_exception` 以及 `ctrl`
    - `write_reg` 在 EX 级就完成目的寄存器选择：`RegDst`（rd/rt）、`Link`（$31 或 rd）等都在这里收敛。
    - `write_data` 保留 store 的写入数据（来自 `rt`，并考虑转发后值）。
    - `overflow_exception` 将异常状态随指令一路带到 WB，用于屏蔽写回。

- **MEM/WB（`MEM_WB_Reg_t`）**：增加 `mem_read_data`、`alu_result`、`write_reg`、`overflow_exception` 以及 `ctrl`
    - WB 级用 `MemToReg` 在 `mem_read_data` 与 `alu_result` 之间选择真正写回数据。
    - 同时 WB 级用 `overflow_exception` 统一禁止写回，从而保证异常不污染寄存器状态。



#### 1.4 其他与指令扩展相关的实现细节

- **链接返回地址取 `PC+8`**：由于实现了分支延迟槽，`jal/jalr` 的返回地址应当是“延迟槽指令之后”的地址，因此在 EX 级我们将写回值选择为 `ID_EX.pc_plus_4 + 4`。
- **跳转/分支决议的分工**：J-type 的 `j/jal` 在 ID 级即可得到目标地址并驱动 PC；而 `jr/jalr` 与各类条件分支需要读取寄存器值，因此在 EX 级决议（并配合 IF/ID flush + 保留 ID/EX 实现延迟槽）。
- **立即数扩展与访存粒度统一落地**：`SignExt` 决定 ID 级的立即数扩展方式；`MemSize/MemUnsigned` 则在 MEM 级的数据存储器中决定 byte/half/word 的读写与扩展方式。
- **溢出异常不改变体系结构状态**：EX 级在 `TrapOverflow` 置位时才采信 ALU overflow，并将异常位随流水线传到 WB 级；最终以“屏蔽写回”的方式避免寄存器被错误更新。



### 2. 分支延迟槽

为了提高流水线效率，我们实现了分支延迟槽机制。在标准的 MIPS 流水线中，分支指令后的下一条指令（位于延迟槽中）总是会被执行，无论分支是否发生跳转。

在实验六中，当分支发生时，我们会冲刷 IF/ID 和 ID/EX 流水线寄存器。而在本次实验中，我们修改了 `TopLevel.v` 中的流水线控制逻辑，当检测到分支跳转（`ex_branch_taken`）时，不再冲刷 ID/EX 寄存器，从而允许紧跟在分支指令后的指令（此时处于 ID 阶段）继续进入 EX 阶段并执行。

```verilog
// TopLevel.v
// IF/ID Pipeline Register
always @(posedge clock or posedge reset) begin
    if (reset) begin
        IF_ID <= 0;
    end else if (ex_branch_taken) begin
        // 仅冲刷 IF/ID，即分支目标处的指令（如果预测失败）
        // 但保留 ID 阶段的指令（延迟槽指令）继续执行
        IF_ID <= 0;
    end else if (!pipeline_stall) begin
        IF_ID.pc <= if_pc;
        // ...
    end
end

// ID/EX Pipeline Register
always @(posedge clock or posedge reset) begin
    // 不在 ex_branch_taken 时冲刷 ID/EX，保留延迟槽指令
    if (reset) begin
        ID_EX <= 0;
    end else if (stall) begin
        ID_EX <= 0;
    end else begin
        // ...
    end
end
```



### 3. 非对齐内存访问与字节/半字访问

为了支持更灵活的内存操作，我们实现了对字节（Byte）和半字（Half Word）的加载与存储支持（`lb`, `lbu`, `lh`, `lhu`, `sb`, `sh`）。这允许程序访问非字对齐的地址。

在 `DataMemory.v` 中，我们根据地址的低两位（`byteOffset`）和访问大小（`accessSize`）来选择读取或写入数据的具体位置，并处理符号扩展（对于 `lb`, `lh`）或零扩展（对于 `lbu`, `lhu`）。

```verilog
// DataMemory.v 读取逻辑示例
case (accessSize)
    `MEM_BYTE: begin
        case (byteOffset)
            2'b00: readValue = unsignedLoad ? {24'b0, word[7:0]}   : {{24{word[7]}},  word[7:0]};
            // ... 其他字节偏移
        endcase
    end
    // ... 半字处理
endcase
```



### 4. 其他实现细节

- **分支条件判断**：在 EX 阶段，我们利用 ALU 的结果（零标志位、符号位等）结合 `BranchType` 信号来判断分支是否成立。例如，对于 `bgez`，我们检查操作数是否大于等于 0。
- **JAL/JALR 链接地址**：对于跳转链接指令，我们将返回地址 `PC + 8`（即延迟槽指令后的地址）计算出来，并根据 `LinkToRd` 信号选择写入 `$31` 还是目标寄存器 `rd`。
- **异常处理**：我们在 EX 阶段检测算术溢出，并将 `overflow_exception` 信号通过流水线寄存器传递到 WB 阶段。如果发生溢出，WB 阶段将禁止寄存器写入，从而保证状态的一致性。



## 实验

我们使用 Verilog 编写了扩展后的流水线 CPU 代码，并使用 100 个 mips 汇编程序以及对应的 mars 输出，我们通过一个脚本对比标准输出和 mars 输出是否相同，我们将脚本与代码一并上传。



### 仿真结果

运行 `python tool/compare_random_asms.py`  出现结果如下

![](/Users/shenyc/Pictures/Screenshot 2025-12-29 at 20.58.21.png)



### Case Study

我们截取第 code11 进行展示，下面是我们的输出，[这里](https://github.com/ceerRep/mips-asm-test/blob/master/random-asms/mars_11.out) 是 mars 输出：

```
@00003000: $31 <= 00003000
@00003004: $ 0 <= 26440000
@00003008: $ 0 <= 0000901a
@0000300c: $ 1 <= 4ad10000
@00003010: $ 1 <= 4ad1a073
@00003014: $ 2 <= a31c0000
@00003018: $ 2 <= a31ccf8b
@0000301c: $ 3 <= 6cab0000
@00003020: $ 3 <= 6cabf4c9
@00003024: $ 4 <= b81c0000
@00003028: $ 4 <= b81cd191
@0000302c: $ 5 <= 3e1d0000
@00003030: $ 5 <= 3e1df736
@00003034: $ 6 <= e1430000
@00003038: $ 6 <= e14341a8
@0000303c: $ 7 <= 6e360000
@00003040: $ 7 <= 6e363ec9
@00003044: $ 8 <= b52c0000
@00003048: $ 8 <= b52ccc33
@0000304c: $ 9 <= 41a60000
@00003050: $ 9 <= 41a6dfca
@00003054: $10 <= 7dad0000
@00003058: $10 <= 7dadc399
@0000305c: $11 <= 5ccf0000
@00003060: $11 <= 5ccf8e7d
@00003064: $12 <= 52530000
@00003068: $12 <= 5253e16b
@0000306c: $13 <= 88490000
@00003070: $13 <= 8849bba2
@00003074: $14 <= 6bed0000
@00003078: $14 <= 6bedf5e4
@0000307c: $15 <= 5ecd0000
@00003080: $15 <= 5ecd3c32
@00003084: $16 <= 8c1a0000
@00003088: $16 <= 8c1a146b
@0000308c: $17 <= 599c0000
@00003090: $17 <= 599c2fbe
@00003094: $18 <= 7f7f0000
@00003098: $18 <= 7f7fd98c
@0000309c: $19 <= fd280000
@000030a0: $19 <= fd28b668
@000030a4: *00000000 <= 5ccf8e7d
@000030a8: *00000004 <= 41a6dfca
@000030ac: *00000008 <= a31ccf8b
@000030b4: $ 3 <= 00000001
@000030b8: *00000000 <= 5ccf367d
@000030c0: $10 <= 00000001
@000030c4: $ 0 <= 00000001
@000030c8: $ 9 <= 6916ac4c
@000030cc: $13 <= 3e1df736
@000030d4: $11 <= 00000385
Runtime exception at 0x000030d8: arithmetic overflow
/Users/shenyc/code/processor_design/lab7/src/TopLevel.v:375: $finish called at 154 (1s)
```

