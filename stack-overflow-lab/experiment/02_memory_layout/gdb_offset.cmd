set pagination off
set confirm off
break level3
run
echo \n=== level3 ===\n
print &local3
info registers x29
echo \n=== level2 ===\n
up
print &local2
info registers x29
echo \n=== level1 ===\n
up
print &local1
info registers x29
echo \n=== main ===\n
up
print &local0
info registers x29
quit
