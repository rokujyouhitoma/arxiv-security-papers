/* ULisp C99 Built-in <ctype.h> (ISO C99 §7.4) */
#ifndef _ULISP_CTYPE_H
#define _ULISP_CTYPE_H

int isalnum(int c);
int isalpha(int c);
int isblank(int c);
int iscntrl(int c);
int isdigit(int c);
int isgraph(int c);
int islower(int c);
int isprint(int c);
int ispunct(int c);
int isspace(int c);
int isupper(int c);
int isxdigit(int c);
int tolower(int c);
int toupper(int c);

static inline int __ulisp_isxdigit(int c) {
    unsigned u = (unsigned)c;
    return (u - '0' < 10u) || ((u | 32u) - 'a' < 6u);
}

#define isdigit(c) ((unsigned)((c) - '0') < 10u)
#define isxdigit(c) __ulisp_isxdigit(c)

#endif /* _ULISP_CTYPE_H */
