set pagination off
set confirm off
break level3
run
echo \n=== at level3 (after prologue) ===\n
bt
info registers sp x29
echo \n=== level3 frame record: [saved x29][saved lr] ===\n
x/2gx $x29
echo \n=== walk up the call chain ===\n
up
info registers sp x29
up
info registers sp x29
up
info registers sp x29
quit
