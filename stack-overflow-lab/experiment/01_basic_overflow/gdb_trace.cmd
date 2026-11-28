set pagination off
set confirm off
break layout_swap.c:13
run AAAAAAAAAAAAAAAAAAAAAAAA
echo \n=== 1. BEFORE strcpy ===\n
x/6gx $sp+0x18
info registers x29 x30
nexti
echo \n=== 2. AFTER strcpy ===\n
x/6gx $sp+0x18
info registers x29 x30
echo \n=== 3. AT check EPILOGUE ===\n
advance layout_swap.c:15
x/2i $pc
nexti
echo \n=== 4. AFTER ldp (check) ===\n
info registers x29 x30 sp
nexti
echo \n=== 5. AFTER ret (check) ===\n
info registers pc x29
echo \n=== 6. CONTINUE TO FAULT ===\n
continue
info registers pc x29 x30
bt
quit
