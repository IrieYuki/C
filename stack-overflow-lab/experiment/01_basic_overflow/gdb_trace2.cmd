set pagination off
set confirm off
break layout_swap.c:13
run AAAAAAAAAAAAAAAAAAAAAAAA
echo \n=== A. BEFORE strcpy ===\n
x/8i $pc
x/6gx $sp+0x18
next
echo \n=== B. AFTER strcpy ===\n
x/6gx $sp+0x18
info registers x29 x30
echo \n=== C. AT check EPILOGUE ===\n
advance layout_swap.c:15
x/3i $pc
nexti
nexti
echo \n=== D. AFTER ldp (check) ===\n
info registers x29 x30 sp
nexti
echo \n=== E. AFTER ret (check) ===\n
info registers pc x29 x30
echo \n=== F. FAULT ===\n
continue
info registers pc x29 x30
quit
