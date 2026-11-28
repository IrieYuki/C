#include <stdio.h>
#include <string.h>

void check(char *input)
{
    int is_admin = 0;   /* notice: is_admin is declared before buf */
    char buf[8];

    printf("&buf      = %p\n", (void *)buf);
    printf("&is_admin = %p\n", (void *)&is_admin);
    printf("distance  = %ld bytes\n", (long)((char *)&is_admin - buf));

    strcpy(buf, input);
    printf("after strcpy is_admin = %d\n", is_admin);
}

int main(int argc, char *argv[])
{
    if (argc < 2)
    {
        printf("how to use: %s <string>\n", argv[0]);
        return 1;
    }
    check(argv[1]);
    return 0;
}