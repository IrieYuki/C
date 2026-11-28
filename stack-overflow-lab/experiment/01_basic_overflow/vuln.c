#include <stdio.h>
#include <string.h>

int check(char *input);

int main(int argc, char *argv[])
{
    if (argc < 2)
    {
        printf ("how to use: %s <string>\n", argv[0]);
        return 1;
    }

    printf("is_admin: %d\n", check(argv[1]));
    return 0;
}

int check(char *input)
{
    char buf[8];
    int is_admin = 0;

    strcpy(buf, input);

    return is_admin;
}