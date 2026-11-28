set pagination off
break layout_swap.c:13
run AAAAAAAAAAAAAAAAAAAAAAAA
info registers sp x29 x30 pc
print &buf
print &is_admin
x/8gx $sp
info frame
bt
quit
