/* Lo que musl necesita para vivir dentro de una app de Android. Se compila con ella, como src/aurx/aurx.c.
 *
 * - Android no deja ejecutar archivos de la carpeta personal: se abren con linker64 o con nuestro cargador.
 * - /proc/self/exe es linker64, no el programa.
 * - No hay /etc/resolv.conf: los nombres los resuelve netd, el servicio de Android, con su VPN y su DNS privado.
 * - Las llamadas al sistema que Android prohíbe no fallan: envían SIGSYS. Aquí fallan con ENOSYS, que es lo que un
 *   programa espera de un kernel que no las tiene. */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <netdb.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/auxv.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <netinet/in.h>
#include <ucontext.h>
#include <unistd.h>
#include "aurx.h"
#include "ksigaction.h"
#include "libc.h"
#include "../network/lookup.h"
#include "syscall.h"

#ifndef AURX_NETD
#define AURX_NETD "/dev/socket/dnsproxyd"
#endif
#define aurx_sys __syscall
#include "ejecutar.h"

static char loader[PATH_MAX], etc[PATH_MAX - 32], program[PATH_MAX];

static void forbidden(int sig, siginfo_t *info, void *context)
{
	ucontext_t *uc = context;
	if (info->si_code == 1 /* SYS_SECCOMP */)
		uc->uc_mcontext.regs[0] = -ENOSYS;
}

static void copy(char *to, const char *from, size_t size)
{
	if (from && strlen(from) < size) strcpy(to, from);
}

void __aurx_init(void)
{
	copy(loader, getenv("AURX_CARGADOR"), sizeof loader);
	copy(etc, getenv("AURX_ETC"), sizeof etc);
	copy(program, (const char *)getauxval(AT_EXECFN), sizeof program);
	struct k_sigaction action = {
		.handler = (void (*)(int))forbidden,
		.flags = SA_SIGINFO|SA_RESTART|SA_NODEFER|SA_ONSTACK,
	};
#ifdef SA_RESTORER
	action.flags |= SA_RESTORER;
	action.restorer = __restore_rt;
#endif
	unsigned long mask = 1UL<<(SIGSYS-1);
	__syscall(SYS_rt_sigaction, SIGSYS, &action, 0, _NSIG/8);
	__syscall(SYS_rt_sigprocmask, SIG_UNBLOCK, &mask, 0, _NSIG/8);
}

/* La ruta de verdad de un archivo que en Android está en otro sitio. */
const char *__aurx_path(const char *path, char *buffer)
{
	if (!path || path[0] != '/') return path;
	if (program[0] && !strcmp(path, "/proc/self/exe")) return program;
	if (etc[0] && (!strcmp(path, "/etc/resolv.conf") || !strcmp(path, "/etc/passwd") || !strcmp(path, "/etc/group"))) {
		strcpy(buffer, etc);
		strcat(buffer, path+4);
		return buffer;
	}
	return path;
}

/* Como readlink, si es el enlace al programa; si no, -1. */
ssize_t __aurx_readlink(const char *path, char *buf, size_t size)
{
	if (!program[0] || !path || strcmp(path, "/proc/self/exe")) return -1;
	size_t length = strlen(program);
	if (length > size) length = size;
	memcpy(buf, program, length);
	return length;
}

int __aurx_execve(const char *path, char *const argv[], char *const envp[])
{
	char other[PATH_MAX];
	return run(__aurx_path(path, other), argv, envp, loader, 0);
}

static int get(int fd, void *data, size_t size)
{
	char *p = data;
	while (size) {
		long n = __syscall(SYS_read, fd, p, size);
		if (n == -EINTR) continue;
		if (n <= 0) return 0;
		p += n;
		size -= n;
	}
	return 1;
}

static int get_int(int fd, int *value)
{
	unsigned char b[4];
	if (!get(fd, b, 4)) return 0;
	*value = (int)((unsigned)b[0]<<24 | b[1]<<16 | b[2]<<8 | b[3]);
	return 1;
}

static char *put_int(char *to, int value)
{
	char digits[12];
	int n = 0;
	unsigned u = value<0 ? -(unsigned)value : value;
	*to++ = ' ';
	if (value < 0) *to++ = '-';
	do digits[n++] = '0'+u%10; while (u /= 10);
	while (n) *to++ = digits[--n];
	return to;
}

/* Pregunta a netd, como hace la libc de Android. Devuelve cuántas direcciones hay, EAI_NONAME si el nombre no
 * existe, o 0 si no se pudo preguntar. El protocolo está en libc/dns/net/getaddrinfo.c, de bionic. */
int __aurx_lookup(struct address buf[static MAXADDRS], const char *name, int family)
{
	if (strpbrk(name, " \n\r\t^'\"")) return EAI_NONAME;
	struct sockaddr_un netd = { .sun_family = AF_UNIX, .sun_path = AURX_NETD };
	int fd = socket(AF_UNIX, SOCK_STREAM|SOCK_CLOEXEC, 0);
	if (fd < 0) return 0;
	int count = 0;
	if (connect(fd, (void *)&netd, sizeof netd)) goto done;

	char request[512] = "getaddrinfo ";
	strcat(request, name); /* 254 como mucho */
	char *end = request+strlen(request);
	strcpy(end, " ^");
	end = put_int(end+2, 0);
	end = put_int(end, family);
	end = put_int(end, SOCK_STREAM);
	end = put_int(end, 0);
	end = put_int(end, 0); /* la red predeterminada */
	*end++ = 0;
	if (send(fd, request, end-request, MSG_NOSIGNAL) != end-request) goto done;

	char code[4];
	if (!get(fd, code, 4)) goto done;
	if (memcmp(code, "222", 3)) {
		count = EAI_NONAME;
		goto done;
	}
	for (;;) {
		int more, ignored, kind, length;
		unsigned char data[128];
		if (!get_int(fd, &more) || !more) break;
		if (!get_int(fd, &ignored) || !get_int(fd, &kind) || !get_int(fd, &ignored) || !get_int(fd, &ignored)
		    || !get_int(fd, &length) || length < 0 || length > (int)sizeof data || !get(fd, data, length)) break;
		if (count < MAXADDRS) {
			struct address *a = &buf[count];
			memset(a, 0, sizeof *a);
			if (kind == AF_INET && length >= (int)sizeof(struct sockaddr_in)) {
				a->family = AF_INET;
				memcpy(a->addr, &((struct sockaddr_in *)data)->sin_addr, 4);
				count++;
			} else if (kind == AF_INET6 && length >= (int)sizeof(struct sockaddr_in6)) {
				a->family = AF_INET6;
				a->scopeid = ((struct sockaddr_in6 *)data)->sin6_scope_id;
				memcpy(a->addr, &((struct sockaddr_in6 *)data)->sin6_addr, 16);
				count++;
			}
		}
		if (!get_int(fd, &length) || length < 0) break;
		for (; length > 0; length -= sizeof data)
			if (!get(fd, data, length < (int)sizeof data ? length : sizeof data)) goto done;
	}
done:
	__syscall(SYS_close, fd);
	return count;
}
