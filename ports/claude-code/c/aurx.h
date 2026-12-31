#ifndef AURX_H
#define AURX_H
#include <limits.h>
#include <sys/types.h>
#include <features.h>

struct address;
hidden void __aurx_init(void);
hidden const char *__aurx_path(const char *path, char *buffer);
hidden ssize_t __aurx_readlink(const char *path, char *buf, size_t size);
hidden int __aurx_execve(const char *path, char *const argv[], char *const envp[]);
hidden int __aurx_lookup(struct address *buf, const char *name, int family);

/* SIGSYS nunca se bloquea ni cambia de función: es el aviso de una llamada que Android prohíbe. */
#define AURX_SIGSYS (1UL<<(SIGSYS-1))
#endif
