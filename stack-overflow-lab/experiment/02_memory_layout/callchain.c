#include <stdio.h>

void level3(int depth)
{
    int local3 = 3;
    printf("level3 depth=%d &local3=%p\n", depth, (void *)&local3);
}

void level2(int depth)
{
    int local2 = 2;
    printf("level2 depth=%d &local2=%p\n", depth, (void *)&local2);
    level3(depth + 1);
}

void level1(int depth)
{
    int local1 = 1;
    printf("level1 depth=%d &local1=%p\n", depth, (void *)&local1);
    level2(depth + 1);
}

int main(void)
{
    int local0 = 0;
    printf("main   depth=0 &local0=%p\n", (void *)&local0);
    level1(1);
    return 0;
}