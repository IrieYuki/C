# 栈缓冲区溢出实验报告 · 大纲

> 目标篇幅：10 页左右（8–12 页区间）。每节都挂真实数据，不堆理论。
> 所有"素材"均指 `evidence/logs/`、`diagrams/` 或终端实测输出。

## 一、术语与问题界定（约 1 页）

- stack overflow（栈耗尽，无限递归）与 stack buffer overflow（栈缓冲区越界写）的区别。
- 本文研究对象是后者；范围限定在本机教学程序，不涉及 shellcode 和真实控制流劫持。
- 写作要点：先定义，再说明为什么中文"堆栈溢出"容易混淆。

## 二、实验环境与架构差异（约 1 页）

- 环境表：Kali Rolling 2026.2 / 内核 6.19.14+kali-arm64 / aarch64 / GCC 16.2.0 / glibc 2.43 / GDB 18.1 / ASLR=2。
- 架构差异表：x86-64 的 RIP/RSP/RBP 与 aarch64 的 PC/SP/X29/X30 对照。
- 说明参考作业基于 32 位 x86，本实验必须重新设计，不能照搬 EIP/EBP/ESP。
- 素材：环境勘察输出（第 1–8 节）。

## 三、复现与长度对照（约 1.5 页）

- 代码清单 `layout_swap.c`；编译参数 `-g -O0 -fno-stack-protector`。
- 表 1：普通构建 7–32 字节的行为（is_admin、退出码、信号）。
- 表 2：ASan 构建在 7/8/9/16/24 字节下的报告。
- 关键结论：第一次越界在 8 字节，第一次失控在 24 字节，两者相差 16 字节。
- 素材：`01_overflow_behavior.md`、`/tmp/asan_*.txt`。

## 四、内存布局（约 2 页）

- `callchain` 实测：四层调用、每帧 48 字节、x29 链完整。
- 单帧解剖：+0 saved x29、+8 saved x30、+16~27 空洞、+28 参数、+32~43 空洞、+44 局部变量。
- 图 1（教科书典型 x86-64）、图 2（aarch64 帧解剖与帧链）、图 3（layout_swap 越界地图）。
- 编译选项改变布局：`-O0` / `-O2` / `-O2 -fomit-frame-pointer` 三组对照表。
- 写作要点：帧记录在帧底还是帧顶由构建决定，不能写成绝对规律。
- 素材：`03_stack_chain.txt`、`04_frame_offsets.txt`、`diagrams/*.svg`。

## 五、GDB 单步追踪（约 1.5 页）

- 用到的命令：`break`、`next`、`nexti`、`advance`、`x/`、`info registers`、`info frame`、`bt`。
- 关键过程：`strcpy` 前后内存对比；check 的 `ldp` 恢复出正确 x30，干净返回 main；main 的 `ldp` 恢复出被改写的 x30，`ret` 后失控。
- 实测数字：`buf+24` 的返回地址从 `0x…2f1c` 变为 `0x…2f00`。
- 写作要点：区分"按源码行单步"和"按指令单步"；记录一次因 `nexti` 只走一条指令导致实验失败的教训。
- 素材：`05_gdb_trace.txt`（失败版）、`06_gdb_trace_fixed.txt`。

## 六、防护机制（约 2 页）

- 总表：Canary / ASLR / NX / ASan / PAC·BTI·GCS 五行，列为"防什么、怎么防、本机证据、局限"。
- Canary：9 字节触发；最低字节为 `0x00` 的设计；检查位于 `ldp` 之前；只检测不阻止。
- ASLR：5 次运行跨度约 694 MB；`setarch -R` 后三次相同；地址仍受环境变量影响；信息泄露可绕过。
- NX：`GNU_STACK RW`、`[stack] rw-p`；不阻止返回地址改写，ROP 可绕过。
- ASan：影子内存 1/8 映射；红区编码 `f1/f2/f3`；`WRITE of size 9` 的来源；为什么不能上生产。
- PAC/BTI/GCS：`paciasp/autiasp` 实测；篡改后 SIGILL、x30 中毒；`pac-ret` 与 `standard` 对照说明 SIGILL 与 BTI 无关；`/proc/cpuinfo` 不可信。
- 收尾：纵深防御——每个机制挡一种手法，没有单一机制足够。
- 素材：`07_canary_layout.txt`、`04_protection.md`、readelf/objdump 输出。

## 七、结论：八个问题（约 1 页）

逐题 2–3 句，用自己的话。八题：

1. 栈缓冲区溢出是什么？
2. 为什么 strcpy 可能导致栈缓冲区溢出？
3. 为什么 C 数组不会自动阻止越界访问？
4. 函数调用时栈帧承担什么作用？
5. 为什么越界写入可能影响控制信息？
6. 为什么越界不一定立即崩溃？
7. Canary、ASLR、NX 各自的作用？
8. ASan 如何帮助发现内存错误？

- 素材：模块五问答记录（已纠偏）。

## 八、学习过程与验证记录（约 1 页）

- 哪些结论来自 AI 提示，哪些经过实验验证。
- 三个被实验推翻的判断：
  1. 依据 `/proc/cpuinfo` 判定"无 PAC"，被 `-mbranch-protection` 实验推翻；
  2. 用 `sed` 截取 `<check>:` 导致误判"没有 BTI"；
  3. 认为"帧记录固定在帧底"，被 canary 版反汇编推翻。
- 明确区分：已实测 / 理论推断 / 尚未完成。
- 素材：本对话中的纠错记录 + 各日志。

## 九、附录（约 0.5 页）

- 复现命令清单；文件结构；术语表。

---

## 证据缺口（写正文前需要补）

1. **截图**：目前证据几乎全是文本。作业要求真实截图，建议补 4 张：
   - canary 触发 `*** stack smashing detected ***` 的终端；
   - ASLR 开/关两组地址对照；
   - GDB 单步到 `ret` 前后的寄存器；
   - `readelf -lW` 的 GNU_STACK 行或 `objdump` 的 `paciasp/autiasp`。
2. **25 字节 SIGBUS 的原始输出**：验证跑过，但输出没有留档，写正文前补贴一次。
3. **个人理解**：按当前决定暂缓；最终提交前建议补 3–5 句，这是唯一无法从别处复制的内容。
4. **模块二/三/四的日志**：`02`–`07` 已有，但还没有汇总成中文说明；写正文时逐节引用即可。

## 建议的仓库结构（IrieYuki/C 下新建子目录，不动现有笔记）

```
C/
└── stack-overflow-lab/
    ├── README.md                # 实验总览、环境、如何复现
    ├── experiment/
    │   ├── 01_basic_overflow/   # layout_swap.c, layout_probe.c, layout_swap.c
    │   ├── 02_memory_layout/    # callchain.c
    │   ├── 03_gdb_analysis/     # gdb_*.cmd
    │   └── 04_protection/       # canary/pac 构建说明
    ├── evidence/
    │   ├── logs/                # 01–07 日志
    │   └── screenshots/         # 待补
    ├── diagrams/                # 三张 SVG（可导出 PNG）
    └── report/
        ├── report_outline.md
        └── report.md            # 正文
```

- 每个模块一个 commit，commit message 用"模块一：长度对照与 ASan"这类粒度。
- 报告中引用图片用相对路径 `../diagrams/fig2_....svg`（或导出的 PNG）。
