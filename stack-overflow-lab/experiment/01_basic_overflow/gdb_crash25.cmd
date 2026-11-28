set pagination off
set confirm off
break layout_swap.c:13
run AAAAAAAAAAAAAAAAAAAAAAAAA
echo \n=== BEFORE strcpy ===\n
x/8gx $sp
x/2gx $x29
info frame
continue
echo \n=== AFTER FAULT ===\n
info registers pc sp x29 x30
x/2i $pc
bt
quit
