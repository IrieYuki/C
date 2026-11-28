set pagination off
set confirm off
break layout_swap.c:13
run AAAAAAAAA
echo \n=== before strcpy ===\n
print &buf
print &is_admin
x/8gx $sp
next
echo \n=== after strcpy (9 A's) ===\n
x/8gx $sp
continue
echo \n=== after abort ===\n
bt
quit
