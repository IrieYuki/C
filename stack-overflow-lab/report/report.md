# 栈缓冲区溢出实验报告

> 课程：＿＿＿＿＿＿
> 姓名 / 学号：＿＿＿＿＿＿
> 实验环境：Kali GNU/Linux Rolling 2026.2（aarch64）
> 日期：2026-11

## 摘要

本文在 aarch64 架构的 Kali Linux 虚拟机上复现了基于 `strcpy()` 的栈缓冲区溢出，通过不同长度的输入、GDB 单步调试与反汇编，观察了缓冲区、相邻变量、帧记录和返回地址的实际布局；并对比了 Stack Canary、ASLR、NX、AddressSanitizer 以及 PAC/BTI 的作用与局限。实验表明：第一次越界发生在写入 9 字节时，而程序直到写入 25 字节才失控；同一份代码、同一个输入，仅改变编译选项就会改变变量位置、崩溃信号甚至"是否致命"；各类防护机制分别覆盖不同的攻击面，单一机制都不足以解决问题。

## 一、术语与问题界定

"栈溢出"在中文语境里至少指两种不同的现象，混用会让讨论失焦。

第一种是**栈空间耗尽**（stack exhaustion，英文常称 stack overflow）：程序因无限递归或过深的调用链，把栈映射区域用完，触碰保护页后收到 SIGSEGV。这类问题的本质是资源耗尽，后果通常是拒绝服务，过程中并不存在"越界写入"。

第二种是**栈缓冲区溢出**（stack buffer overflow）：程序向栈上的缓冲区写入的数据超过其容量，越界部分覆盖相邻内存。它破坏的是数据，严重时破坏控制信息，属于内存破坏类漏洞。本文研究的正是这一类。

两者的共同点是都发生在栈上；区别在于前者没有越界写，后者也未必导致栈耗尽。课程作业中所说的"堆栈溢出漏洞"通常指后者，本文沿用这一约定，并在标题与正文中统一使用"栈缓冲区溢出"，避免歧义。

本文的实验范围限定在本机 Kali 虚拟机内的教学程序：复现越界写入、观察内存布局、使用 GDB 调试、对比防护机制。不编写 shellcode，不执行真实环境中的控制流劫持，不测试任何第三方系统。

## 二、实验环境与架构差异

### 2.1 环境

| 项目 | 取值 |
|---|---|
| 发行版 | Kali GNU/Linux Rolling 2026.2 |
| 内核 | 6.19.14+kali-arm64 |
| 架构 | aarch64，ELF 64-bit LSB pie executable |
| CPU | 6 个逻辑核，`CPU part` 为 `0x000` |
| 编译器 | gcc (Debian 16.2.0-4) 16.2.0 |
| C 库 | glibc 2.43 |
| 调试器 | GNU gdb (Debian 18.1-3) 18.1 |
| 其他工具 | objdump、readelf；未安装 checksec / strace / ltrace |
| 内核 ASLR | `randomize_va_space = 2` |
| 用户权限 | 普通用户 `kali`（uid 1000），`sudo` 需要密码 |

### 2.2 与参考作业的架构差异

参考作业基于 32 位 x86，使用 EIP、EBP、ESP 描述控制流与栈帧。本机是 aarch64，这套寄存器体系完全不适用，也不能用 `-m32` 退回 32 位。对应关系如下：

| 概念 | x86-64 | AArch64（本机） |
|---|---|---|
| 程序计数器 | RIP | PC（GDB 中为 `$pc`） |
| 栈指针 | RSP | SP |
| 帧指针 | RBP | X29（FP） |
| 返回地址 | `call` 指令压入栈顶 | 放在 X30（LR），由被调函数序言保存到栈上 |
| 整型参数 | RDI、RSI、RDX、RCX、R8、R9 | X0–X7 |
| 栈增长方向 | 向低地址 | 向低地址 |
| Canary 来源 | `%fs:0x28` | 经 GOT 读取全局变量 `__stack_chk_guard` |
| 32 位模式 | 可 `-m32`（需 multilib） | 无对应物 |

因此，参考作业中"缓冲区上方紧挨着返回地址"的结论不能直接搬用。本实验实测的布局是：缓冲区向高地址方向依次是填充、相邻变量、调用者的帧记录；被调函数自己的帧记录反而可能位于缓冲区下方，向上溢出根本碰不到它（详见第四章）。

### 2.3 两个影响实验方法的细节

**GDB 默认关闭 ASLR。** 直接运行时地址每次都变，而 GDB 内的地址固定，这是 `disable-randomization` 的默认行为，不是实验错误。需要观察 ASLR 效果时必须脱离 GDB。

**`/proc/cpuinfo` 的特性位不可靠。** 本机 Features 中没有 `paca/pacg`，按元数据会得出"不支持 PAC"的结论；但第六章的实验证明 PAC 实际生效。因此凡涉及"硬件是否支持某特性"的判断，本文一律以行为实验为准，不以元数据为准。

## 三、复现与长度对照

### 3.1 目标程序

```c
#include <stdio.h>
#include <string.h>

void check(char *input)
{
    int is_admin = 0;          /* 声明在 buf 之前 */
    char buf[8];

    printf("&buf      = %p\n", (void *)buf);
    printf("&is_admin = %p\n", (void *)&is_admin);
    printf("distance  = %ld bytes\n",
           (long)((char *)&is_admin - (char *)buf));

    strcpy(buf, input);
    printf("after strcpy is_admin = %d\n", is_admin);
}

int main(int argc, char *argv[])
{
    if (argc < 2)
    {
        printf("usage: %s <string>\n", argv[0]);
        return 1;
    }
    check(argv[1]);
    return 0;
}
```

`check` 在栈上分配 8 字节的 `buf` 和一个 int，再用 `strcpy` 把命令行参数复制进去。三条 `printf` 是为了同时取得地址信息，它们会让帧比最简版本略大；本文报告的所有偏移均以这个构建为准，最简版本见 `experiment/01_basic_overflow/vuln.c`。

### 3.2 编译参数

```
gcc -g -O0 -fno-stack-protector -o layout_swap layout_swap.c
```

`-g` 保留调试信息供 GDB 使用；`-O0` 关闭优化，避免变量被放进寄存器或重排；`-fno-stack-protector` 主动关闭栈保护，以便观察无防护时的原始行为。

### 3.3 长度对照

**表 1　普通构建（`-O0 -fno-stack-protector`）**

| 输入长度 | 写入字节 | 越界覆盖区域 | `is_admin` | 退出码 | 信号 |
|---|---|---|---|---|---|
| 8 | 9 | 填充区首字节（写 `\0`） | 0 | 0 | — |
| 9 | 10 | 填充区 | 0 | 0 | — |
| 12 | 13 | 填充区 + `is_admin` 首字节（写 `\0`） | 0 | 0 | — |
| 13 | 14 | `is_admin` 低字节（`'A'`） | 65 | 0 | — |
| 14 | 15 | `is_admin` 低 2 字节 | 16705 | 0 | — |
| 15 | 16 | `is_admin` 低 3 字节 | 4276545 | 0 | — |
| 16 | 17 | `is_admin` 写满 + main 的 saved x29 首字节 | 1094795585 | 0 | — |
| 23 | 24 | main 的 saved x29 写满 | 1094795585 | 0 | — |
| 24 | 25 | main 的 saved x30 首字节（清零） | 未捕获 | 139 | SIGSEGV |
| 25 | 26 | saved x30 低 2 字节 | 1094795585 | 135 | SIGBUS |
| 26–32 | — | saved x30 更多字节 | — | 135 | SIGBUS |

布局依据：`is_admin` 在 `buf+12`；`buf+16` 起是 main 保存的 `x29`，`buf+24` 起是 main 保存的 `x30`（返回地址）。表中 24 行未捕获打印值，是因为 stdout 重定向到文件时使用块缓冲，进程被信号终止时缓冲区未刷新；直接在终端运行时可以看到 `after strcpy is_admin = …` 这行输出。

### 3.4 AddressSanitizer 对照

**表 2　ASan 构建（`-fsanitize=address`）**

| 输入长度 | 报告中的 WRITE 大小 | 结果 | 退出码 |
|---|---|---|---|
| 8 | 9 | `stack-buffer-overflow` | 1 |
| 9 | 10 | `stack-buffer-overflow` | 1 |

7 字节输入不越界；16、24 字节的运行记录保存在 `/tmp/asan_16.txt`、`/tmp/asan_24.txt`，正文未逐条摘录。ASan 在**写入发生的那一刻**就报告，而不是等到函数返回；这是它与 Canary 最本质的区别。

### 3.5 两个边界

第一次越界发生在写入第 9 个字节（输入 8 个字符）；第一次失控发生在写入第 25 个字节（输入 24 个字符）。两者相差 16 字节，正好由"填充 4 字节 + `is_admin` 4 字节 + saved x29 8 字节"构成。这个差距说明：**越界发生的位置和程序失控的位置可以相距很远**，防护机制的价值之一就是把发现时机从"失控时"提前到"越界时"。

## 四、内存布局

### 4.1 栈的后进先出与帧指针链

`callchain` 程序做了 `main → level1 → level2 → level3` 四层调用，在 `level3` 断点处逐层 `up`，实测结果如下（GDB 关闭 ASLR，地址仅示意）：

**表 3　四层调用的帧指针链**

| 帧 | `x29` | 局部变量地址 | 相对 `x29` |
|---|---|---|---|
| main | `0x…e9e0` | `0x…e9fc` | +28 |
| level1 | `0x…e9b0` | `0x…e9dc` | +44 |
| level2 | `0x…e980` | `0x…e9ac` | +44 |
| level3 | `0x…e950` | `0x…e97c` | +44 |

相邻帧的 `x29` 相差 `0x30`，即每帧 48 字节；`level3` 帧里的 `[x29]` 正好等于 `level2` 的 `x29`，依此类推。GDB 的 `bt` 和 `up` 就是沿这条链向上走的，一旦帧记录被越界写坏，调用栈就会"断"。

### 4.2 单帧解剖

`level3` 的帧由四部分组成（偏移相对 `x29`）：

| 偏移 | 内容 | 说明 |
|---|---|---|
| +0 ~ +7 | saved x29 | 上一层帧指针 |
| +8 ~ +15 | saved x30 | 本层返回地址 |
| +16 ~ +27 | 空洞 | 未使用 |
| +28 ~ +31 | `depth` 参数 | 从 `w0` 溢出到栈上 |
| +32 ~ +43 | 空洞 | 未使用 |
| +44 ~ +47 | `local3` | 位于帧顶 |

`-O0` 下局部变量从帧顶向下分配，最后一个变量贴着帧的最高 4 字节。两段空洞的成因尚未验证：可能是按固定槽分配留下的，也可能是对齐造成的；本文不把它写成结论。

需要强调：**帧记录位于帧底还是帧顶并非固定规律**。本实验的 `-O0` 无保护构建用 `stp x29, x30, [sp, #-48]!`，帧记录在帧底；加入 Canary 后变成 `stp x29, x30, [sp, #48]`，帧记录移到了帧顶。两者的 `x29` 都可用，但偏移方向相反。

### 4.3 三张布局图

图 1 是教科书常见的 x86-64 布局：缓冲区紧贴 saved RBP 下方，返回地址又在其上方，所以 16～24 字节的输入就能改写返回地址。图 2 是本机 aarch64 的帧解剖与帧指针链，全部数字来自表 3。图 3 是 `layout_swap` 的字节级地图，标出了 13、16、24 字节分别落在哪一格、各自的结果。

![图 1　教科书典型栈帧布局（x86-64，理论示意）](../diagrams/fig1_typical_x86_64.svg)

![图 2　AArch64 栈帧解剖与帧指针链（本机实测）](../diagrams/fig2_frame_anatomy_aarch64.svg)

![图 3　越界写入落在哪里：layout_swap 实测帧](../diagrams/fig3_overflow_map_aarch64.svg)

需要说明的是，图 3 描述的是"本帧向上越界会进入调用者帧"的情况：`buf` 在 `x29+0x20`，而 `check` 自己的帧记录在 `x29+0`、`x29+8`，位于缓冲区**下方**，向上写入根本碰不到；被改写的是 main 的帧记录。这与图 1 的 x86-64 情形方向相反。

### 4.4 编译选项如何改变布局

**表 4　三种编译选项下的布局与行为**

| 编译选项 | `buf` 位置 | `is_admin` 相对 `buf` | 返回地址相对 `buf` | 13 字节输入 | 24 字节输入 |
|---|---|---|---|---|---|
| `-O0 -fno-stack-protector` | `x29+0x20` | +12 | +24 | `is_admin=65`，退出 0 | SIGSEGV 139 |
| `-O2 -fno-stack-protector` | `sp+0x28` | −4 | +16 | `is_admin=0`，退出 0 | SIGBUS 135 |
| `-O2 -fomit-frame-pointer` | `sp+0x28` | −4 | +8 * | `is_admin=0`，随后 SIGBUS 135 | SIGBUS 135 |

\* 返回地址偏移由 main 的序言 `str x30, [sp, #-16]!` 与两帧大小推得；13 字节输入即崩溃可以作为印证。

三组数据的差异来自优化器对栈槽的重新分配，而不是代码逻辑的变化。另外，仅交换 `is_admin` 与 `buf` 的声明顺序（`layout_probe.c` → `layout_swap.c`），`is_admin` 相对 `buf` 的位置就从 −4 变成了 +12。**栈内布局是编译器的自由裁量，不能作为安全假设**；同一份代码换个编译选项，可能从"改不动变量"变成"13 个字节就致命"。

### 4.5 与典型布局的差异

参考作业基于 32 位 x86，缓冲区与返回地址之间通常只隔 saved EBP，因此 16 字节左右即可触及返回地址。本机 aarch64 上，被调函数的帧记录可能位于缓冲区下方，向上溢出先穿过填充和相邻变量，再进入**调用者**的帧；`check` 自己的返回地址反而安全。这就是本实验直到 24 字节才失控的结构性原因。

## 五、GDB 单步追踪

### 5.1 用到的命令

| 命令 | 作用 |
|---|---|
| `break layout_swap.c:13` | 在 `strcpy` 所在行下断点 |
| `run <参数>` | 带参数启动程序 |
| `next` | 按**源码行**单步，跨过函数调用 |
| `nexti` | 按**机器指令**单步，跨过函数调用 |
| `advance layout_swap.c:15` | 一直运行到指定行 |
| `x/6gx $sp+0x18` | 从指定地址起，按 8 字节十六进制显示 6 个单元 |
| `info registers x29 x30 sp` | 查看寄存器 |
| `info frame` | 查看当前帧信息与保存的返回地址 |
| `bt` / `up` | 查看调用栈 / 切换到调用者帧 |

`next` 与 `nexti` 的区别在实验中造成过一次失败，详见 5.4。

### 5.2 追踪脚本

```gdb
set pagination off
set confirm off
break layout_swap.c:13
run AAAAAAAAAAAAAAAAAAAAAAAA
x/8i $pc
x/6gx $sp+0x18
next
x/6gx $sp+0x18
info registers x29 x30
advance layout_swap.c:15
x/3i $pc
nexti
nexti
info registers x29 x30 sp
nexti
info registers pc x29
continue
info registers pc x29 x30
```

### 5.3 六个观测点

**表 5　24 字节输入下的单步观测**

| 阶段 | `pc` | `x29` | `x30` | 关键内存 |
|---|---|---|---|---|
| A. `strcpy` 前 | `0x…083c` | `0x…e980` | `0x…083c` | `buf+24` 处为 `0x0000fffff7e02f1c` |
| B. `strcpy` 后 | `0x…0848` | `0x…e980` | `0x…0848` | `buf` 起 24 字节为 `0x41…`，`buf+24` 变为 `0x0000fffff7e02f00` |
| C. 尾声 | `0x…085c` | — | — | 指令为 `nop`、`ldp x29, x30, [sp], #48`、`ret` |
| D. `ldp` 后 | `0x…0864` | `0x…e9b0` | `0x…08b4` | `sp` 恢复到 `0x…e9b0` |
| E. `ret` 后 | `0x…08b4` | `0x…e9b0` | `0x…08b4` | 已回到 main |
| F. 最终 | `0xfffff7e02f00` | `0x4141414141414141` | `0xfffff7e02f00` | 越界地址被当作返回地址使用 |

B 段有一处容易误读：`x30` 显示 `0x…0848`，这不是返回地址，而是 `bl strcpy` 执行后的下一条指令地址。`bl` 会覆盖 `x30`，所以返回地址只能从栈上读。

D、E 两段是本章的核心：`check` 的 `ldp` 从自己的帧底（`x29+0`、`x29+8`）取回 `x29=0x…e9b0`、`x30=0x…08b4`，两者都是正确的，`ret` 干净地回到 main。这说明**被调函数自己的帧记录没有被越界写入触及**——它在缓冲区下方，而 `strcpy` 向高地址写。

到 F 段，main 的尾声把被写成 `0x4141414141414141` 的 `x29` 和 `0xfffff7e02f00` 的 `x30` 装回寄存器，`ret` 一跳就落到 libc 中间。**同一个漏洞，被调函数活着回来，调用者死在返回路上。**

### 5.4 一次失败记录

最初的脚本在 `break layout_swap.c:13` 之后只执行了一次 `nexti`，结果 `strcpy` 根本没有被调用，内存前后完全相同。原因是断点下在**行首**，而第 13 行由三条指令组成：

```
0x…083c  add x0, sp, #0x20
0x…0840  ldr x1, [sp, #24]
0x…0844  bl  strcpy@plt
```

`nexti` 只执行一条，停在 `0x…0840`，`bl` 还没执行。改成 `next`（按行执行）后，整个 `strcpy` 被跨过，内存才出现变化。这次失败记录保留在 `evidence/logs/05_gdb_trace.txt`，修正版在 `06_gdb_trace_fixed.txt`。

### 5.5 小结

越界**写入**发生的时刻，和这块内存**被使用**的时刻，可以相隔很远。`check` 的帧记录在写入范围之外，所以它能正常返回；main 的返回地址在写入范围内，但只有当 main 执行尾声时才会被使用。崩溃发生在"使用"那一刻，而不是"写入"那一刻。

## 六、防护机制

### 6.1 总表

**表 6　五种机制对照**

| 机制 | 防的是什么 | 怎么起作用 | 本机实测证据 | 局限 |
|---|---|---|---|---|
| Stack Canary | 栈上控制信息被篡改 | 随机哨兵置于缓冲区与帧记录之间，返回前比对 | 9 个 A 触发 `*** stack smashing detected ***`，SIGABRT 134 | 只检测不阻止；可泄露后重写；只保护经过尾声的路径 |
| ASLR | 地址可预测 | 随机化栈、库、堆的基址 | 5 次运行跨度约 694 MB；`setarch -R` 后三次完全相同 | 熵有限；信息泄露可绕过；不修复漏洞 |
| NX / DEP | 执行栈上注入的代码 | 页权限设为可读写不可执行 | `GNU_STACK RW`；运行时 `[stack] rw-p` | 不阻止改写返回地址；ROP 可绕过 |
| AddressSanitizer | 越界、UAF 等内存错误 | 影子内存 + 红区 + 编译插桩 | 8 个 A 报 `WRITE of size 9`，退出码 1 | 开销大；改变布局；只覆盖插桩代码；非生产防护 |
| PAC / BTI / GCS | 返回地址与控制流被篡改 | 签名、落地垫、影子栈 | `paciasp/autiasp` 实测；篡改后 SIGILL 132，`x30` 中毒 | 依赖硬件；只保护控制流，不保护数据 |

### 6.2 Stack Canary

开启 `-fstack-protector-all` 后，`check` 的帧从 48 字节变为 64 字节，布局变为：`sp+32` 起是 `buf`，`sp+40` 起是 canary，`sp+48`、`sp+56` 是 saved x29 与 x30。canary 紧贴缓冲区上方。

实测中最有说服力的是一个字节的差别：8 个 A（写入 9 字节）安全退出，9 个 A（写入 10 字节）立即被终止。原因是 glibc 的 canary **最低字节固定为 `0x00`**：

```
strcpy 前：0x…e978: 0x9dcd77f985da0100
strcpy 后：0x…e978: 0x9dcd77f985da0041
```

8 个 A 的结尾 `\0` 落在最低字节，值本来就是 `0`，校验通过；9 个 A 的 `'A'` 落在同一位置，校验失败。这个设计是针对字符串函数的：`strcpy` 这类以 `\0` 结尾的写法无法改变最低字节，攻击者必须写入非零字节。

检查发生在函数尾声、`ldp` **之前**：

```
940: ldr  x2, [sp, #40]        ; 从栈上读回 canary
944: ldr  x1, [x0]             ; 读全局 __stack_chk_guard
948: subs x2, x2, x1
950: b.eq 958
954: bl   __stack_chk_fail
958: ldp  x29, x30, [sp, #48]  ; 检查通过后才恢复帧记录
```

调用栈（`bt`）从下往上是 `main → check → __stack_chk_fail → __fortify_fail → __libc_message_impl → abort → raise → pthread_kill`，退出码 134（128+6，SIGABRT）。

canary 的来源不是 TLS，而是经 GOT 读取全局变量 `__stack_chk_guard`：

```
8b8: adrp x0, 1f000
8bc: ldr  x0, [x0, #4048]
8c0: ldr  x1, [x0]
```

`readelf -s` 中可以看到 `__stack_chk_fail` 与 `__stack_chk_guard` 两个未定义符号；不带 canary 的构建里没有这两个符号。

**局限**：canary 是检测而非阻止，写入已经发生；它只保护经过函数尾声的路径，同帧内的函数指针被改它管不着；它还会改变布局（本实验中 `is_admin` 被挤到 `buf` 下方）；如果攻击者能先泄露 canary 的值，再原样写回，检查就会通过。

### 6.3 ASLR

`randomize_va_space = 2`。连续 5 次运行，`&buf` 分别为：

```
0xffffc5716170  0xffffd0e278a0  0xffffc2a79370
0xffffe96cd200  0xfffff0c3e340
```

跨度约 `0x2B5281D0`，即 694 MB 左右。这只是 5 个样本出现的范围，**不能当作随机化熵的上界**，要估计熵需要大量样本做分布统计，本文没有做。

用 `setarch $(uname -m) -R` 关闭 ASLR 后，连续 3 次运行 `&buf` 均为 `0xffffffffea50`。这个值与此前 GDB 中看到的 `0x…e950` 不同，因为 `setarch` 传入的环境变量会占据初始栈空间，把栈整体推移；**即使关闭 ASLR，地址仍受参数和环境长度影响**。

**局限**：ASLR 是概率性的，熵有限；一次地址泄露就能算回基址；它完全不修复越界漏洞，只是让"改到哪里"难以预测。

### 6.4 NX / DEP

`readelf -lW` 中 GNU_STACK 段为 `RW`，运行时 `[stack]` 的页权限为 `rw-p`，均无执行位。NX 拦住的是"把机器码写进栈、再跳过去执行"这条路。

但它**不拦返回地址改写**。本实验 24 个 A 让程序跳到 `0xfffff7e02f00`，那是 libc 中**已有的代码**，不是栈上的数据，NX 对此无能为力。这也是 ROP 存在的原因：不注入新代码，只拼接已有代码片段。

按照实验范围，本文没有编写或执行 shellcode，NX 的作用通过页权限与 ELF 标记说明，未做注入实验。

### 6.5 AddressSanitizer

ASan 维护一张影子内存：每 8 个真实字节对应 1 个影子字节，记录这 8 字节中有多少可以访问。影子值 `0x00` 表示 8 字节全可访问，`0x04` 表示只有前 4 字节可访问，`0xf1`、`0xf2`、`0xf3` 分别表示左侧红区、对象间红区、右侧红区。

本实验报告中的一行：

```
=>0x…0000: f1 f1 f1 f1 f1 f1 04 f2 00[f3] f3 f3 f3 f3 f3 f3
```

逐段对应：六个 `f1` 是 `is_admin` 前的红区；`04` 是 `is_admin` 本身；`f2` 是对象间红区；`00` 是 `buf`；`[f3]` 是 `buf` 右侧红区，越界地址正落在这一格。

`WRITE of size 9` 中的 9 来自"8 个字符 + 结尾 `\0`"，由拦截器在写入前算出。ASan 在**写入发生的那一刻**报告并中止（退出码 1），不需要等到函数返回。这使它的检测点比 canary 更早：canary 要等尾声，ASan 在越界的第一条指令处就停。

**局限**：ASan 是开发与测试工具，不是运行时防护。它带来显著的运行时与内存开销（常见数据约为 2 倍运行时、2–3 倍内存，本文未单独测量）；它会重排栈帧并插入红区，本实验中 `is_admin` 因此跑到了 `buf` 前方，所以不能用 ASan 版的地址研究真实布局；它只能发现经过插桩的代码路径。

### 6.6 PAC、BTI 与 GCS

系统库 `/lib/aarch64-linux-gnu/libc.so.6` 的属性为 `AArch64 feature: BTI, PAC, GCS`，而本实验程序默认没有属性位。加上 `-mbranch-protection=standard` 后，属性变为 `BTI, PAC, GCS`，`check` 的序言与尾声出现：

```
序言：paciasp
      stp x29, x30, [sp, #-48]!
尾声：ldp x29, x30, [sp], #48
      autiasp
      ret
```

`paciasp` 用 SP 作为修饰符给 `x30` 签名，签名存放在地址高位；`autiasp` 用同一个 SP 验签，因此必须放在 `ldp` 恢复 SP 之后、`ret` 之前。

实测 24 个 A 的输入：`is_admin` 仍被写成 `0x41414141`，随后进程以 **SIGILL 132** 终止，`x30` 的值为 `0x55fffff7e02f00` 一类非规范地址（最高字节非零）。这说明签名被执行、验签失败，返回地址被替换为中毒值，`ret` 无法正常跳转。

为确认 SIGILL 是否来自 BTI，又编译了 `-mbranch-protection=pac-ret`（属性只有 `PAC`，无 BTI），结果**仍然 SIGILL 132**。因此 SIGILL 与 BTI 无关，是 PAC 验签失败的直接后果；两次读数中信号落点略有差异（`main` 尾声的 `autiasp`/`ret` 附近），具体指令级归因未进一步隔离。

13 个 A 的输入下，PAC 版仍打印 `is_admin = 65` 并以退出码 0 结束——**PAC 只保护控制流，不保护普通数据**。

需要记录一个方法论问题：环境勘察时 `/proc/cpuinfo` 的 Features 中没有 `paca/pacg`，据此曾判断"不支持 PAC"，而上述实验推翻了这一判断。CPU 标识为 `0x000`，虚拟化层很可能屏蔽了特性位。**凡涉及硬件能力的结论，应以行为实验为准。**

GCS（Guarded Control Stack）在 libc 属性中出现，但本机 CPU 特性未列出 `gcs`，本文未做隔离实验，不展开其效果。

### 6.7 纵深防御

五种机制覆盖的攻击面并不相同：Canary 盯栈上控制信息的完整性，ASLR 盯地址的可预测性，NX 盯代码注入，ASan 盯开发期的越界访问，PAC/BTI/GCS 盯控制流的合法性。没有一种机制能单独解决问题——Canary 可被泄露绕过，ASLR 可被信息泄露绕过，NX 挡不住 ROP。现代系统同时部署多道防线，攻击者必须**同时**绕过它们，成本才被抬高到可接受的程度。

## 七、结论：八个问题

**1. 栈缓冲区溢出是什么？**
程序向栈上的缓冲区写入超过其容量的数据，越界部分不会被丢弃，而是继续写入相邻的栈内存。它属于内存破坏类漏洞，与"栈空间耗尽"不同：后者是资源用尽，前者是对边界外内存的写入。

**2. 为什么 `strcpy()` 可能导致栈缓冲区溢出？**
`strcpy` 的接口不包含目标容量，复制的字节数完全由源字符串的 `\0` 决定（长度为源串长度加一）。C 语言没有任何机制把"声明的大小"和"实际写入量"关联起来，"不检查长度"只是这一点的表现。

**3. 为什么 C 语言数组不会自动阻止越界访问？**
数组长度是编译期的类型信息，不是运行期的内存属性。编译后 `buf[8]` 只剩下一个地址，下标运算变成"地址加偏移"，没有任何边界检查；越界访问在 C 标准中属于未定义行为，编译器没有义务报错。

**4. 函数调用时栈帧承担什么作用？**
它保存返回地址与调用者的帧指针，使函数能够正确返回；存放局部变量和溢出到栈的参数；并提供一个稳定的寻址基准（`x29`，可被优化省略）。寄存器是所有函数共用的一套，栈帧是每次调用独有的一份。

**5. 为什么越界写入可能影响程序的控制信息？**
返回地址就是栈上的 8 个字节，与缓冲区处于同一段连续内存。本实验中 `buf` 在 `x29+0x20`，main 保存的 `x30` 在 `buf+24`；`strcpy` 向高地址写，只要输入够长就会写到它。控制信息之所以可被改写，是因为它和普通数据一样存放在可写内存里。

**6. 为什么程序发生越界不一定立即崩溃？**
因为"写入"和"使用"是两个时刻。8 个 A 时越界字节落在填充区，没人读；16 到 23 个 A 时 main 的 saved x29 被改写，但 main 的寄存器此刻仍正确，尾声装回后立即 `ret`，不再用它寻址；直到 24 个 A 改写了返回地址，`ret` 直接使用它，进程才崩溃。

**7. Stack Canary、ASLR、NX 分别发挥什么作用？**
Canary 在返回地址前放置随机哨兵，函数返回前比对，发现篡改就终止进程（本实验 9 个 A 触发，SIGABRT）。ASLR 随机化栈、库、堆的基址，让攻击者无法预先算准目标地址（本实验 5 次运行跨度约 694 MB，关闭后地址固定）。NX 让栈不可执行，阻止执行注入的机器码（本实验 `GNU_STACK` 为 `RW`），但不阻止返回地址改写，也挡不住 ROP。

**8. AddressSanitizer 如何帮助我们发现内存错误？**
它用 1/8 大小的影子内存记录每个字节是否可访问，并在对象两侧插入红区；每次访存前检查目标区间，越界、UAF 等问题被统一归约为"目标是否可寻址"。`WRITE of size 9` 来自 8 个字符加结尾 `\0`；它在写入发生的那一刻报告，因此比 canary 更早。代价是开销大、改变布局、只覆盖插桩代码，所以只用于开发与测试。

## 八、学习过程与验证记录

### 8.1 AI 辅助的方式

本次实验中，AI 用于提供命令、解释输出、生成内存布局图初稿；所有涉及"实际发生了什么"的结论，都以本机终端与 GDB 的输出为准。AI 给出的推断被明确标注，并在后续实验中逐条验证或推翻。

### 8.2 三个被实验推翻的判断

**其一，依据 `/proc/cpuinfo` 判断"不支持 PAC"。** 环境勘察时 Features 中没有 `paca/pacg`，据此认为返回地址不会签名。后续用 `-mbranch-protection=standard` 编译对照程序，越界改坏返回地址后出现 `x30` 中毒值与 SIGILL，证明 PAC 实际生效。元数据不可靠，行为实验才是依据。

**其二，用 `sed` 截取 `<check>:` 导致误判"没有 BTI"。** 截取从符号行开始，把符号前 8 字节的 `bti c` 切掉了；完整反汇编显示程序确实生成了 BTI 落地垫。截取输出会制造假证据，引用反汇编时应保留足够上下文。

**其三，认为"帧记录固定在帧底"。** `-O0` 无保护构建使用 `stp x29, x30, [sp, #-48]!`，帧记录在帧底；加入 Canary 后变成 `stp x29, x30, [sp, #48]`，帧记录移到帧顶。帧记录的位置由编译器决定，不是架构规定。

此外，第一次单步追踪因误用 `nexti`（按指令而不是按行）导致 `strcpy` 未被调用，内存前后无变化；该失败记录保留在日志中。

### 8.3 已实测、推断与未完成

已实测：长度对照表、ASan 报告、帧指针链、单步追踪、Canary 触发、ASLR 开关对照、NX 页权限、PAC 验签失败。

推断：两段栈空洞的成因；`-O2 -fomit` 下返回地址位于 `buf+8`（由 main 序言与帧大小推得，13 字节崩溃可作印证）；ASan 更长输入的拦截位置。

未完成：终端截图；GCS 是否生效的隔离实验；ASan 在 16、24 字节下的完整报告摘录。

## 九、附录

### 9.1 复现命令

```bash
# 模块一：普通构建
gcc -g -O0 -fno-stack-protector -o layout_swap layout_swap.c
./layout_swap AAAAAAAAAAAAA

# 模块一：ASan 构建
gcc -g -O0 -fno-stack-protector -fsanitize=address -o layout_swap_asan layout_swap.c

# 模块四：Canary 构建
gcc -g -O0 -fstack-protector-all -o layout_swap_canary layout_swap.c

# 模块四：PAC 构建
gcc -g -O0 -fno-stack-protector -mbranch-protection=standard -o layout_swap_pac layout_swap.c

# 模块四：关闭 ASLR 运行
setarch $(uname -m) -R ./layout_swap AAAA

# 模块三：GDB 单步
gdb -q -x gdb_trace2.cmd ./layout_swap
```

### 9.2 文件清单

| 路径 | 内容 |
|---|---|
| `experiment/01_basic_overflow/` | `vuln.c`、`layout_probe.c`、`layout_swap.c`、GDB 脚本 |
| `experiment/02_memory_layout/` | `callchain.c`、GDB 脚本 |
| `evidence/logs/` | 01–07 实测日志 |
| `diagrams/` | 三张 SVG 布局图 |
| `report/` | 报告正文与大纲 |

### 9.3 术语表

| 术语 | 含义 |
|---|---|
| 栈帧 | 一次函数调用在栈上占用的区域 |
| 帧指针（`x29`/`rbp`） | 指向帧记录的寄存器，用于稳定寻址 |
| 返回地址 | 函数结束后应跳回的地址，保存在栈或链接寄存器中 |
| Canary | 置于控制信息前的随机哨兵值 |
| ASLR | 地址空间布局随机化 |
| NX / DEP | 数据页不可执行 |
| ASan | AddressSanitizer，基于影子内存的越界检测工具 |
| PAC | 指针认证，对返回地址签名 |
| BTI | 分支目标识别，限制间接跳转的落点 |
| GCS | 保护性控制栈（影子栈） |
| 红区 | ASan 在对象周围插入的不可访问区域 |

### 9.4 实验证据截图

以下截图均在本机 Kali 虚拟机中实际运行产生，命令与输出同时保留。

![Canary 触发：9 个 A 导致 stack smashing detected，退出码 134](../evidence/screenshots/01_canary.png)

图 4　Canary 检测到哨兵被改写，进程收到 SIGABRT（134）。

![ASLR 开关对照：开启时地址随机，setarch -R 后固定](../evidence/screenshots/02_aslr.png)

图 5　ASLR 开启与关闭时的栈地址对照。

![GDB 单步：strcpy 前后内存与 ldp 之后的寄存器](../evidence/screenshots/03_gdb_ret.png)

图 6　`strcpy` 写入前后，`buf+24` 处的返回地址由 `0x…2f1c` 变为 `0x…2f00`；`ldp` 之后 check 仍能正确返回。

![NX：GNU_STACK 为 RW，运行时栈为 rw-p](../evidence/screenshots/04_nx.png)

图 7　栈页不可执行。

![PAC：24 个 A 导致 SIGILL，退出码 132](../evidence/screenshots/05_pac.png)

图 8　PAC 验签失败，返回地址变为中毒值。
