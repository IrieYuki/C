# stack-overflow-lab

C 语言栈缓冲区溢出实验（课程作业）。所有实验均在本地 Kali 虚拟机中的教学程序上完成：不包含 shellcode，不进行实际的控制流劫持，不测试任何第三方系统。

## 环境

| 项目 | 值 |
|---|---|
| 发行版 | Kali GNU/Linux Rolling 2026.2 |
| 内核 | 6.19.14+kali-arm64 |
| 架构 | aarch64（ELF 64-bit LSB PIE） |
| 编译器 | gcc (Debian 16.2.0-4) 16.2.0 |
| C 库 | glibc 2.43 |
| 调试器 | GNU gdb (Debian 18.1-3) 18.1 |
| 其他工具 | objdump、readelf（无 checksec / strace / ltrace） |
| ASLR | `randomize_va_space = 2` |

## 目录

```
stack-overflow-lab/
├── experiment/      各模块源码
├── evidence/
│   ├── logs/        实测日志
│   └── screenshots/ 终端截图
├── diagrams/        自绘内存布局图（SVG）
├── report/          报告正文与大纲
└── README.md
```

## 复现（模块一）

```bash
cd experiment/01_basic_overflow
gcc -g -O0 -fno-stack-protector -o layout_swap layout_swap.c
./layout_swap AAAAAAAAAAAAAAAAAAAAAAAA
```

## 证据索引

| 文件 | 内容 |
|---|---|
| `evidence/logs/01_overflow_behavior.md` | 长度对照表、ASan 数据、现象解释 |
| `evidence/logs/02_gdb_return_addr.txt` | 返回地址定位（24 字节输入） |
| `evidence/logs/03_stack_chain.txt` | 四层调用的帧指针链 |
| `evidence/logs/04_frame_offsets.txt` | 局部变量相对 x29 的偏移 |
| `evidence/logs/05_gdb_trace.txt` | 单步追踪（失败版，保留以记录问题） |
| `evidence/logs/06_gdb_trace_fixed.txt` | 单步追踪（修正版） |
| `evidence/logs/07_canary_layout.txt` | canary 字节翻转与检查调用栈 |
| `evidence/screenshots/` | 五张终端截图（Canary、ASLR、GDB、NX、PAC） |

## 进度

- [x] 模块一：复现与长度对照
- [x] 模块二：栈帧与内存布局
- [x] 模块三：GDB 调试
- [x] 模块四：防护机制
- [x] 模块五：报告整理（正文初稿见 `report/report.md`）
- [x] 截图补齐（`evidence/screenshots/`）
