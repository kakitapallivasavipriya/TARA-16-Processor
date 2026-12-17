TARA16 PROCESSOR - README
=========================
Circuit file : TARA16_Most_recent.circ  (Logisim)
Full details : documentary.pdf

1. WHAT IT IS
-------------
A 16-bit processor with 26 instructions, 8 registers (R0-R7), a 64K x 16 RAM and a
microcoded control unit. Every instruction is one 16-bit word:

    bits 15..11  opcode (5 bits)
    bits 10..8   RD  (first register field)
    bits  7..5   RA  (second register field)
    bits  4..2   RB  (third register field, ADD/SUB/... only)
    bits  7..0   imm8 / rel8      bits 4..0 off5      bits 10..0 rel11

Formats: F0 NOP HLT RET | F1 ADD SUB AND OR XOR SLT | F2 MOV NOT | F3 LIL LIH ADDI SHL SHR |
         F4 LDW STW LDB STB | F5 BZ BN | F6 JMP CALL | F7 PUSH POP
R6 = link register (CALL/RET), R7 = stack pointer. MUL is not implemented (halts).

2. HOW THE CIRCUIT WORKS
------------------------
Every instruction is run as a sequence of T-states (one clock pulse each):

    fetch    T0  MAR <- PC
             T1  MDR <- RAM[MAR]   and   PC <- PC + 2
             T2  IR  <- MDR
    execute  T3 .. T6  (1 to 4 states, depends on the opcode)

In every T-state:
  1. ROM address = Z | N<<1 | TSTATE<<2 | OPCODE<<6   (11 bits)
  2. The control ROM (2048 x 29 bits) outputs a 29-bit CONTROL WORD.
  3. BUS_SOURCE (3 bits) enables exactly one driver of the shared 16-bit bus:
       0 none  1 PC  2 MDR  3 IR  4 IMM  5 register file (port A)  6 ALU  7 ACC
  4. At the clock edge every register whose load bit is 1 copies its input.
  5. The T-state counter adds 1; STEP_RESET sends it back to T0, HALT freezes it.

Control word bits (LSB first):
  2:0 BUS_SOURCE   5:3 PC_CTRL     6 MAR_LOAD     7 MDR_LOAD    8 IR_LOAD     9 ACC_LOAD
  10 RF_WRITE      11 MEM_READ     12 MEM_WRITE   17:13 ALU_SELECT           18 STATUS_WE
  19 STEP_RESET    20 HALT         21 A_SEL       22 B_SEL      24:23 IMM_SEL
  25 MDR_SELECT    26 BYTE_SELECT  28:27 RF_IDX_SEL

Codes:
  PC_CTRL : 0 idle, 1 PC<-PC+2, 2 PC<-bus (RET), 3 PC<-branch target (adder 2)
  IMM_SEL : 0 zero-extended imm8, 1 sign-extended imm8 (=rel8), 2 sign-extended rel11, 3 sign-extended off5
  RF_IDX_SEL : 0 use instruction field, 1 force R6, 2 force R7, 3 force R0
  A_SEL   : 0 read port A uses RA field, 1 uses RD field      B_SEL : 0 ALU B = QB, 1 = IMM mux
  MDR_SELECT : 0 MDR <- bus, 1 MDR <- RAM data
  ALU_SELECT : 1 ADD 2 SUB 3 AND 4 OR 5 XOR 6 NOT 7 SHL 8 SHR 9 SLT
               11 PASS_A  12 MERGEH  13 ADD2  14 SUB2   (11-14 are NEW: wire them into alu16_2)

Datapath parts: PC (with adder PC+2 and branch adder), MAR, MDR, IR, register file, ALU, ACC,
status register (Z N C V), IMM mux, RAM.  Branch target = (address + 2) + 2 * offset.
The RAM word index equals the byte address (MAR feeds the RAM address directly).

3. STATES TAKEN BY EACH OPCODE (fetch 3 + execute)
--------------------------------------------------
    4 states : NOP HLT MOV LIL JMP CALL RET           (MUL / reserved / SYS also 4: they halt)
    5 states : LIH ADD SUB ADDI AND OR XOR NOT SHL SHR SLT BZ BN
    6 states : POP
    7 states : LDW STW LDB STB PUSH

4. EXAMPLE: ADD TWO NUMBERS FROM DIFFERENT ADDRESSES
----------------------------------------------------
    0000 1840  LIL R0,0x40        R0 = 0040
    0002 2900  LDW R1,[R0+0]      R1 = RAM[0040] = 12FF
    0004 2A02  LDW R2,[R0+2]      R2 = RAM[0042] = 0101
    0006 4B28  ADD R3,R1,R2       R3 = 1400
    0008 3304  STW R3,[R0+4]      RAM[0044] = 1400
    000A 2C04  LDW R4,[R0+4]      R4 = 1400
    000C 0800  HLT                PC = 000E
Control words used (ROM address = T*4 + opcode*64):
    fetch  T0 00000041   T1 02000888   T2 00000102
    LIL    T3 00080404
    LDW    T3 01C02200  T4 00000047  T5 02000880  T6 00080402
    ADD    T3 00042200  T4 00080407
    STW    T3 01C02200  T4 00000047  T5 00200085  T6 00081000
    HLT    T3 00100000
40 clock pulses reach the end of the HLT fetch.

5. FILES AND TOOLS
------------------
  gen_rom.sh                     builds the control ROM image
        bash gen_rom.sh G40_th6_control_rom.hex --table
  gen_ram.sh                     builds a RAM image (direct layout by default)
        bash gen_ram.sh program.csv  out.hex           instruction CSV
        bash gen_ram.sh program.asm  out.hex           assembly text
        bash gen_ram.sh dump.csv     out.hex           byte dump (address,hex,decimal; high byte first)
        options: --layout direct|half   --endian big|little   --size N
  CSV columns: label,mnemonic,op1,op2,op3,comment      (.org and .word go in the mnemonic column)
  G40_th6_manual_add.csv / G40_th6_program2.csv / G40_th6_full_test.csv   example programs
  G40_th6_control_rom.hex, G40_th6_*_ram_direct.hex                        ready-made images
  Load an image: right-click the ROM or RAM in Logisim -> Load Image.

6. RUNNING
----------
  1. Load G40_th6_control_rom.hex into control_rom_2 and a RAM image into the RAM in tara_datapath_2.
  2. Pulse RST.  3. Clock the circuit (or step it by hand from the control panel).
  Manual mode: act as the ROM. For each state set only the listed signals, pulse CLK once, read the
  registers, set all switches back to 0.  Never enable two bus sources at once.

7. DEBUGGING IN SHORT
---------------------
  1. After RST everything must be 0000.
  2. Check the fetch first: after T0 MAR = PC; after T1 MDR = word and PC = PC+2; after T2 IR = word.
  3. Then one instruction at a time; compare every register with the expected value; stop at the first difference.
  4. Symptom -> cause:
       T1/T2 show nothing, T3 repeats T0     ROM image has the wrong address bit order (use gen_rom.sh)
       QA = 0000 in an address step          IR holds the previous instruction (fetch not finished)
       MDR = 0000 on the 2nd fetch           RAM image in the wrong layout (use the direct images)
       ACC wrong for LDW/STW                 IMM mux input 3 must be the sign-extended off5
       RAM cell unchanged after MEM_WRITE    RAM data-in must come from the MDR output; check clock and MEM_READ = 0
       bus shows floating/conflict           zero or two bus sources while a register loads
       PC does not move on JMP/CALL/RET/BZ/BN  pc_decoder2: outputs 2 and 3 must also drive PC_LOAD
       BZ BN LIH PUSH POP wrong              ALU codes 11-14 not wired
  5. Fix one thing, restart from RST, regenerate and reload the images after any encoding change.

8. STATUS (as of TARA16_Most_recent.circ)
-----------------------------------------
  Ready      : NOP HLT MOV LIL LDW STW ADD SUB ADDI AND OR XOR NOT SHL SHR SLT
               (RAM data-in must be connected to the MDR output)
  Needs fixes: JMP CALL RET BZ BN  -> pc_decoder2 must assert PC_LOAD for PC_CTRL 1, 2 and 3
               BZ BN LIH POP PUSH  -> wire ALU codes 11 (PASS_A), 12 (MERGEH), 13 (ADD2), 14 (SUB2)
               LDB STB             -> byte extract/merge path via BYTE_SEL is not verified
  Test programs: manual_add (40 steps), program2 (165 steps), full_test (102 instructions),
  prime.csv (needs every fix above).
